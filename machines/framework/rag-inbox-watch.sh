# shellcheck shell=bash
# Docling inbox watcher (runs on the laptop; systemd user timer in rag-inbox.nix).
# nas keeps storage: /mnt/rag (NFS) inbox/ -> rag-markdown/ + archive/. Conversion runs on
# a local CPU docling-serve container (figure captions come from Qwen on markv). rag-mcp on nas indexes rag-markdown/.

RAG_ROOT="${RAG_ROOT:-/mnt/rag}"
NAS_HOST="${NAS_HOST:-192.168.1.10}"
DOCLING_URL="${DOCLING_URL:-http://127.0.0.1:5001}"
DOCLING_IMAGE="${DOCLING_IMAGE:-ghcr.io/docling-project/docling-serve-cpu:v1.41.0}"
DOCLING_CONTAINER="rag-docling"
DOCLING_CPUS="${DOCLING_CPUS:-8}"
DOCLING_MEM="${DOCLING_MEM:-12g}"
# ssh host (from ~/.ssh/config) whose ninfer server captions figures; ninfer's local port
MARKV_SSH="${MARKV_SSH:-markv}"
QWEN_PORT="${QWEN_PORT:-11438}"
QWEN_MODEL="${QWEN_MODEL:-qwen4-35b-a3b-ud-iq4xs}"
# Documents with figures are converted at once without captions and listed here; captions are
# added on a later run when Qwen can load (the GPU on markv is shared with other jobs).
CAPTION_DIR="${RAG_ROOT}/.captions-pending"
PROBE_STAMP="${XDG_RUNTIME_DIR:-/tmp}/rag-qwen-probe"
PROBE_EVERY_MIN=10
LOG_DIR="${RAG_ROOT}/.logs"
LOG_FILE="${LOG_DIR}/watch.log"
LOCK_FILE="${XDG_RUNTIME_DIR:-/tmp}/rag-inbox-watch.lock"
MIN_AGE_SEC=30
POLL_INTERVAL_SEC=3
MAX_WAIT_SEC=14400
# Consecutive failed polls (server down/restarted, task lost) before giving up on a file
MAX_POLL_FAILS=40
CATEGORIES=("papers" "work")

# Conversion is CPU-heavy: wait for AC. Checked here rather than with ConditionACPower,
# because a skipped unit may not re-arm the timer's OnUnitInactiveSec.
if ! systemd-ac-power; then
  exit 0
fi

# Away from home the NFS automount would hang; only touch /mnt/rag if nas answers on NFS.
if ! timeout 3 bash -c "</dev/tcp/${NAS_HOST}/2049" 2>/dev/null; then
  exit 0
fi

# Single-instance lock so overlapping runs skip cleanly
exec 9>"$LOCK_FILE"
if ! flock -n 9; then
  exit 0
fi

mkdir -p "$LOG_DIR" \
  "${RAG_ROOT}/archive/papers" "${RAG_ROOT}/archive/work" \
  "${RAG_ROOT}/inbox/papers" "${RAG_ROOT}/inbox/work" \
  "${RAG_ROOT}/rag-markdown/papers" "${RAG_ROOT}/rag-markdown/work" \
  "${RAG_ROOT}/.failed"

# Simple log rotation (> 5 MiB)
if [ -f "$LOG_FILE" ] && [ "$(stat -c %s "$LOG_FILE" 2>/dev/null || echo 0)" -gt 5242880 ]; then
  mv -f "$LOG_FILE" "${LOG_FILE}.1"
fi

log() {
  printf "%s %s\n" "$(date -Iseconds)" "$*" >> "$LOG_FILE"
}

# True when an inbox file is ready to convert (same skip rules as process_file).
has_pending_inbox() {
  local now category f b mtime
  now="$(date +%s)"
  for category in "${CATEGORIES[@]}"; do
    while IFS= read -r -d "" f; do
      b="${f##*/}"
      case "$b" in
        .*|*~|*.tmp|*.part|*.crdownload|~\$*) continue ;;
      esac
      [ -s "$f" ] || continue
      mtime="$(stat -c %Y "$f" 2>/dev/null || echo "$now")"
      [ $((now - mtime)) -ge "$MIN_AGE_SEC" ] && return 0
    done < <(find "${RAG_ROOT}/inbox/${category}" -maxdepth 1 -type f -print0)
  done
  return 1
}

has_pending_captions() {
  [ -n "$(find "$CAPTION_DIR" -type f -print -quit 2>/dev/null)" ]
}

inbox_work=false
has_pending_inbox && inbox_work=true
caption_work=false
has_pending_captions && caption_work=true
# Nothing to do: do not start the container or the tunnel.
if [ "$inbox_work" = false ] && [ "$caption_work" = false ]; then
  exit 0
fi

disambiguate_stem() {
  local base_stem="$1"
  local ext="$2"
  local archive_dir="$3"
  local md_dir="$4"
  local candidate="$base_stem"
  if [ -e "${archive_dir}/${candidate}.${ext}" ] || [ -e "${md_dir}/${candidate}.md" ] || [ -e "${md_dir}/${candidate}.json" ]; then
    candidate="${base_stem}-$(date +%Y%m%d%H%M%S)"
    local n=1
    while [ -e "${archive_dir}/${candidate}.${ext}" ] || [ -e "${md_dir}/${candidate}.md" ] || [ -e "${md_dir}/${candidate}.json" ]; do
      candidate="${base_stem}-$(date +%Y%m%d%H%M%S)-${n}"
      n=$((n + 1))
    done
  fi
  printf "%s" "$candidate"
}

fail_file() {
  local src="$1"
  local base="$2"
  local reason="$3"
  local failed_dir="${RAG_ROOT}/.failed"
  local dest="${failed_dir}/${base}"
  if [ -e "$dest" ]; then
    dest="${failed_dir}/$(date +%Y%m%d%H%M%S)-${base}"
  fi
  mv -f "$src" "$dest"
  printf "%s\nfile: %s\nreason: %s\n" "$(date -Iseconds)" "$base" "$reason" > "${dest}.err"
  log "FAIL ${base} -> ${dest##*/} (${reason})"
}

# Wait for docling-serve to answer /health again (it restarts itself after a crash).
wait_healthy() {

  for _ in $(seq 1 60); do
    curl -fsS --max-time 5 "${DOCLING_URL}/health" >/dev/null 2>&1 && return 0
    sleep 5
  done
  return 1
}

# Qwen caption request docling sends per figure (OpenAI-style chat API behind the tunnel).
PIC_API="$(jq -nc --arg url "http://127.0.0.1:${QWEN_PORT}/v1/chat/completions" --arg model "$QWEN_MODEL" \
  '{url:$url, params:{model:$model, max_tokens:250}, timeout:900,
    prompt:"Describe this figure from a technical document in two or three sentences: the figure type, axes or labels, and the key values or trends. No preamble."}')"

# One conversion attempt: convert_once <file> <do_ocr true|false> [do_picture_description true|false].
# Uses the caller's tmp_submit/tmp_poll/tmp_result. On success returns 0 with the result in
# $tmp_result (status success or partial_success); otherwise returns 1 with CONVERT_ERR set.
convert_once() {
  local file="$1" do_ocr="$2" do_pic="${3:-false}" http_code body
  CONVERT_ERR=""

  http_code="$(curl -sS -o "$tmp_submit" -w "%{http_code}" --max-time 60 \
    -F "files=@${file}" \
    --form-string "do_ocr=${do_ocr}" \
    --form-string "to_formats=md" \
    --form-string "to_formats=json" \
    --form-string "do_pdf_heading_hierarchy=true" \
    --form-string "md_page_break_placeholder=<!-- page-break -->" \
    --form-string "image_export_mode=placeholder" \
    --form-string "do_picture_description=${do_pic}" \
    --form-string "picture_description_api=${PIC_API}" \
    "${DOCLING_URL}/v1/convert/file/async" 2>>"$LOG_FILE" || true)"
  if [ "$http_code" -lt 200 ] || [ "$http_code" -ge 300 ]; then
    body="$(head -c 500 "$tmp_submit" 2>/dev/null || true)"
    CONVERT_ERR="submit HTTP ${http_code}: ${body}"
    return 1
  fi

  local task_id
  task_id="$(jq -r ".task_id // empty" "$tmp_submit" 2>/dev/null || true)"
  if [ -z "$task_id" ]; then
    CONVERT_ERR="missing task_id: $(head -c 500 "$tmp_submit" 2>/dev/null || true)"
    return 1
  fi

  local elapsed=0 task_status="" poll_fails=0
  while [ "$elapsed" -lt "$MAX_WAIT_SEC" ]; do
    sleep "$POLL_INTERVAL_SEC"
    elapsed=$((elapsed + POLL_INTERVAL_SEC))

    http_code="$(curl -sS -o "$tmp_poll" -w "%{http_code}" --max-time 15 \
      "${DOCLING_URL}/v1/status/poll/${task_id}" 2>>"$LOG_FILE" || true)"
    if [ "$http_code" -lt 200 ] || [ "$http_code" -ge 300 ]; then
      poll_fails=$((poll_fails + 1))
      # Server crashed/restarted mid-task (task lost): give up on this attempt.
      if [ "$poll_fails" -ge "$MAX_POLL_FAILS" ]; then
        task_status="server_lost(http=${http_code})"
        break
      fi
      continue
    fi
    poll_fails=0

    task_status="$(jq -r ".task_status // empty" "$tmp_poll" 2>/dev/null || true)"
    if [ "$task_status" = "success" ] || [ "$task_status" = "failure" ]; then
      break
    fi
  done

  if [ "$task_status" != "success" ]; then
    body="$(head -c 300 "$tmp_poll" 2>/dev/null || true)"
    CONVERT_ERR="task ${task_id} status=${task_status:-timeout} after ${elapsed}s: ${body}"
    return 1
  fi

  http_code="$(curl -sS -o "$tmp_result" -w "%{http_code}" --max-time 120 \
    "${DOCLING_URL}/v1/result/${task_id}" 2>>"$LOG_FILE" || true)"
  if [ "$http_code" -lt 200 ] || [ "$http_code" -ge 300 ]; then
    CONVERT_ERR="result HTTP ${http_code}: $(head -c 300 "$tmp_result" 2>/dev/null || true)"
    return 1
  fi

  local doc_status
  doc_status="$(jq -r ".status // empty" "$tmp_result" 2>/dev/null || true)"
  if [ "$doc_status" != "success" ] && [ "$doc_status" != "partial_success" ]; then
    CONVERT_ERR="conversion status=${doc_status}: $(jq -c ".errors // []" "$tmp_result" 2>/dev/null | head -c 300)"
    return 1
  fi
  return 0
}

process_file() {
  local file="$1"
  local category="$2"
  local archive_dir="${RAG_ROOT}/archive/${category}"
  local md_dir="${RAG_ROOT}/rag-markdown/${category}"

  local base="${file##*/}"
  # Skip hidden files, temp/partial transfers, and Office lock files
  case "$base" in
    .*|*~|*.tmp|*.part|*.crdownload|~\$*)
      return 0
      ;;
  esac

  # Skip empty files
  if [ ! -s "$file" ]; then
    return 0
  fi

  # Skip files modified recently (mid-transfer SMB safety check)
  local now mtime age
  now="$(date +%s)"
  mtime="$(stat -c %Y "$file" 2>/dev/null || echo "$now")"
  age=$((now - mtime))
  if [ "$age" -lt "$MIN_AGE_SEC" ]; then
    return 0
  fi

  local stem ext
  if [[ "$base" == *.* ]]; then
    stem="${base%.*}"
    ext="${base##*.}"
  else
    stem="$base"
    ext="bin"
  fi

  local out_stem
  out_stem="$(disambiguate_stem "$stem" "$ext" "$archive_dir" "$md_dir")"
  local arch_name
  if [[ "$base" == *.* ]]; then
    arch_name="${out_stem}.${ext}"
  else
    arch_name="${out_stem}"
  fi

  local tmp_submit tmp_poll tmp_result tmp_md tmp_json
  tmp_submit="$(mktemp /tmp/docling-submit.XXXXXX)"
  tmp_poll="$(mktemp /tmp/docling-poll.XXXXXX)"
  tmp_result="$(mktemp /tmp/docling-result.XXXXXX)"
  tmp_md="${md_dir}/.${out_stem}.md.tmp"
  tmp_json="${md_dir}/.${out_stem}.json.tmp"

  cleanup_tmp() {
    rm -f "$tmp_submit" "$tmp_poll" "$tmp_result" "$tmp_md" "$tmp_json"
  }

  # OCR on for everything; if that run fails or crashes docling-serve (the 2026-12-09
  # segfault was in the OCR stage), wait for the server and retry once without OCR.
  local ocr_note="" captioned="$QWEN_OK"
  if ! convert_once "$file" true "$QWEN_OK"; then
    local first_err="$CONVERT_ERR"
    CONVERT_ERR=""
    log "WARN ${base}: conversion with OCR failed (${first_err}); retrying without OCR or captions"
    if ! wait_healthy || ! convert_once "$file" false; then
      cleanup_tmp
      fail_file "$file" "$base" "with OCR: ${first_err}; without OCR: ${CONVERT_ERR:-server not healthy}"
      return 0
    fi
    ocr_note=", ocr=off(fallback)"
    captioned=false
  fi
  local doc_status
  doc_status="$(jq -r ".status // empty" "$tmp_result" 2>/dev/null || true)"

  # Extract md_content and verify non-empty
  if ! jq -e -r ".document.md_content // empty" "$tmp_result" > "$tmp_md" 2>/dev/null || [ ! -s "$tmp_md" ]; then
    cleanup_tmp
    fail_file "$file" "$base" "empty md_content in result"
    return 0
  fi

  # Extract json_content if present
  local wrote_json=0
  if jq -e ".document.json_content | select(. != null)" "$tmp_result" > "$tmp_json" 2>/dev/null && [ -s "$tmp_json" ]; then
    wrote_json=1
  else
    rm -f "$tmp_json"
  fi

  # Atomic publish to rag-markdown/ and archive original
  mv -f "$tmp_md" "${md_dir}/${out_stem}.md"

  if [ "$wrote_json" -eq 1 ]; then
    mv -f "$tmp_json" "${md_dir}/${out_stem}.json"
  fi

  mv -f "$file" "${archive_dir}/${arch_name}"

  # Figures without captions yet: remember the archived PDF so a later run can caption it.
  if [ "$captioned" != true ] && grep -q '<!-- image -->' "${md_dir}/${out_stem}.md"; then
    mkdir -p "${CAPTION_DIR}/${category}"
    printf "%s" "$arch_name" > "${CAPTION_DIR}/${category}/${out_stem}"
  fi

  local proc_time
  proc_time="$(jq -r ".processing_time // 0" "$tmp_result" 2>/dev/null || echo "?")"
  cleanup_tmp
  log "OK [${category}] ${base} -> ${out_stem}.md (json=${wrote_json}, doc_status=${doc_status}, time=${proc_time}s${ocr_note})"
}

# Docling runs here on the CPU (markv's GPU stays with the ninfer Qwen server). Figures are
# captioned by Qwen on markv, reached through an SSH tunnel because ninfer only listens on
# 127.0.0.1. The container shares the host network so it can reach the tunnel, and docling
# binds 127.0.0.1 only because it has no auth.
TUNNEL_PID=""
cleanup_services() {
  docker rm -f "$DOCLING_CONTAINER" >/dev/null 2>&1 || true
  [ -n "$TUNNEL_PID" ] && kill "$TUNNEL_PID" 2>/dev/null || true
}
trap cleanup_services EXIT

# True when Qwen answers a one-token request. This also loads the model, which is what the
# captions need next. Rate-limited after a failure, so a busy GPU is not retried every run.
qwen_available() {
  if [ -n "$(find "$PROBE_STAMP" -mmin "-${PROBE_EVERY_MIN}" 2>/dev/null)" ]; then
    return 1
  fi
  ssh -N -o BatchMode=yes -o ConnectTimeout=10 -o ExitOnForwardFailure=yes \
    -L "${QWEN_PORT}:127.0.0.1:${QWEN_PORT}" "$MARKV_SSH" 2>>"$LOG_FILE" &
  TUNNEL_PID=$!
  sleep 2
  local reply
  reply="$(curl -sS --max-time 600 "http://127.0.0.1:${QWEN_PORT}/v1/chat/completions" \
    -H 'Content-Type: application/json' \
    -d "$(jq -nc --arg m "$QWEN_MODEL" '{model:$m, max_tokens:1, messages:[{role:"user",content:"hi"}]}')" 2>&1)"
  if jq -e '.choices[0]' >/dev/null 2>&1 <<<"$reply"; then
    return 0
  fi
  touch "$PROBE_STAMP"
  log "INFO Qwen not available, captions wait: $(jq -r '.error.message // empty' <<<"$reply" 2>/dev/null | head -c 160)"
  kill "$TUNNEL_PID" 2>/dev/null || true
  TUNNEL_PID=""
  return 1
}

# Re-convert an archived PDF with figure captions and replace its markdown.
caption_one() {
  local marker="$1" category stem arch src md_dir
  category="$(basename "$(dirname "$marker")")"
  stem="${marker##*/}"
  arch="$(cat "$marker")"
  src="${RAG_ROOT}/archive/${category}/${arch}"
  md_dir="${RAG_ROOT}/rag-markdown/${category}"
  if [ ! -f "$src" ] || [ ! -f "${md_dir}/${stem}.md" ]; then
    log "WARN captions: ${stem} source or markdown is gone; dropping it from the list"
    rm -f "$marker"
    return 0
  fi
  tmp_submit="$(mktemp /tmp/docling-submit.XXXXXX)"
  tmp_poll="$(mktemp /tmp/docling-poll.XXXXXX)"
  tmp_result="$(mktemp /tmp/docling-result.XXXXXX)"
  local tmp_md="${md_dir}/.${stem}.md.tmp" tmp_json="${md_dir}/.${stem}.json.tmp"
  if convert_once "$src" true true \
    && jq -e -r ".document.md_content // empty" "$tmp_result" > "$tmp_md" 2>/dev/null && [ -s "$tmp_md" ]; then
    if jq -e ".document.json_content | select(. != null)" "$tmp_result" > "$tmp_json" 2>/dev/null && [ -s "$tmp_json" ]; then
      mv -f "$tmp_json" "${md_dir}/${stem}.json"
    fi
    mv -f "$tmp_md" "${md_dir}/${stem}.md"
    rm -f "$marker"
    log "OK [${category}] captions added to ${stem}.md"
  else
    log "WARN captions failed for ${stem}, will retry later: ${CONVERT_ERR:-empty result}"
  fi
  rm -f "$tmp_submit" "$tmp_poll" "$tmp_result" "$tmp_md" "$tmp_json"
}

QWEN_OK=false
if [ "$caption_work" = true ] && qwen_available; then
  QWEN_OK=true
fi
if [ "$inbox_work" = false ] && [ "$QWEN_OK" = false ]; then
  exit 0
fi

log "INFO starting local docling (inbox=${inbox_work}, captions=${QWEN_OK})"
docker rm -f "$DOCLING_CONTAINER" >/dev/null 2>&1 || true
if ! docker run -d --name "$DOCLING_CONTAINER" --network host \
  --cpus "$DOCLING_CPUS" --memory "$DOCLING_MEM" \
  -e DOCLING_SERVE_ENABLE_REMOTE_SERVICES=true -e OMP_NUM_THREADS="$DOCLING_CPUS" \
  "$DOCLING_IMAGE" docling-serve run --host 127.0.0.1 --port 5001 >/dev/null 2>>"$LOG_FILE"; then
  log "WARN could not start local docling; skipping run"
  exit 0
fi
wait_healthy || { log "WARN local docling did not become healthy; skipping run"; exit 0; }

for category in "${CATEGORIES[@]}"; do
  inbox_dir="${RAG_ROOT}/inbox/${category}"
  while IFS= read -r -d "" file; do
    process_file "$file" "$category"
  done < <(find "$inbox_dir" -maxdepth 1 -type f -print0 | sort -z)
done

if [ "$QWEN_OK" = true ]; then
  while IFS= read -r -d "" marker; do
    caption_one "$marker"
  done < <(find "$CAPTION_DIR" -type f -print0 2>/dev/null | sort -z)
fi

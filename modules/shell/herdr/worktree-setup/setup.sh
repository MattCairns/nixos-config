#!/usr/bin/env bash
# Git-ignored files are not part of a new checkout, so bring them over from the
# main one. Existing files are never overwritten.
set -euo pipefail

worktree=${1:-$(jq -r 'first(.. | objects | .worktree? | objects | .path? // empty)' <<<"$HERDR_PLUGIN_EVENT_JSON")}
[[ -d $worktree ]] || { echo "no worktree path in event" >&2; exit 1; }

common=$(git -C "$worktree" rev-parse --path-format=absolute --git-common-dir)
[[ $(basename "$common") == .git ]] || exit 0
main=$(dirname "$common")
[[ $main -ef $worktree ]] && exit 0

untracked() { [[ -z $(git -C "$1" ls-files -- "$2") ]]; }
missing() { [[ ! -e $worktree/$1 && ! -L $worktree/$1 ]]; }

for f in AGENTS.md CLAUDE.md; do
  if [[ -f $main/$f ]] && missing "$f" && untracked "$main" "$f" && untracked "$worktree" "$f"; then
    ln -s "$main/$f" "$worktree/$f"
  fi
done

if [[ -f $main/.envrc ]] && untracked "$main" .envrc && untracked "$worktree" .envrc; then
  missing .envrc && cp "$main/.envrc" "$worktree/.envrc"
  # Only approve the copy of a file already in use in the main checkout.
  if cmp -s "$main/.envrc" "$worktree/.envrc"; then
    direnv allow "$worktree/.envrc"
  fi
fi

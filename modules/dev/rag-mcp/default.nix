{
  config,
  lib,
  pkgs,
  ...
}: let
  # rag-mcp on the Unraid box: hybrid search over Docling-processed docs (/mnt/user/rag),
  # behind Tailscale Serve at /rag. Source: /mnt/cache_nvme/appdata/rag/src on nas.
  endpoint = "https://nas.alligator-beaver.ts.net/rag/mcp";
  description = "Search Matthew's document library: work documents and research papers";
  instructions = ''
    # Document library (rag MCP)

    The `rag` MCP server searches Matthew's personal document library, split into
    `work` (manuals, datasheets, specs and other work documents) and `papers`
    (research papers). When a question could be answered by a document he has
    collected, call `search_docs` before answering from memory; `list_docs` shows
    what is indexed. Cite the doc and pages from the results. The full markdown is
    at `/mnt/rag/<markdown>` on the laptop when more context is needed.
  '';
  piServer = builtins.toJSON {
    url = endpoint;
    inherit description;
  };
in {
  programs = {
    claude-code = {
      mcpServers.rag = {
        type = "http";
        url = endpoint;
      };
      rules.rag = instructions;
    };

    opencode.settings.mcp.rag = {
      type = "remote";
      url = endpoint;
    };

    pi-coding-agent.context = instructions;
  };

  # pi edits mcp.json itself (/mcp toggles, `pi mcp add`), so merge the entry instead of owning the file.
  home.activation.ragPiMcp = lib.hm.dag.entryAfter ["writeBoundary"] ''
    export PATH="${
      lib.makeBinPath [
        pkgs.coreutils
        pkgs.jq
      ]
    }:$PATH"
    config_path="${config.programs.pi-coding-agent.configDir}/mcp.json"
    mkdir -p "$(dirname "$config_path")"
    tmp_out=$(mktemp)

    if [ -f "$config_path" ] && jq -e . "$config_path" >/dev/null 2>&1; then
      jq --argjson server ${lib.escapeShellArg piServer} \
        '.mcpServers.rag = $server' "$config_path" >"$tmp_out"
    else
      jq -n --argjson server ${lib.escapeShellArg piServer} \
        '{mcpServers: {rag: $server}}' >"$tmp_out"
    fi

    install -m 600 "$tmp_out" "$config_path"
    rm -f "$tmp_out"
  '';
}

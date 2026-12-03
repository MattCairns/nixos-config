{
  config,
  inputs,
  lib,
  pkgs,
  ...
}: let
  # Tailscale Serve on the Unraid box (shared from its tailnet); Let's Encrypt cert.
  endpoint = "https://nas.alligator-beaver.ts.net/mcp";
  devtoolsEndpoint = "${endpoint}?connection=fc40e3c7-2e1c-412d-bd3b-9e1833b741c5";
  codex = inputs.codex.packages.${pkgs.stdenv.hostPlatform.system}.default;
  remoteArgs = [
    "-y"
    "mcp-remote@0.16.0"
  ];
  desktopServer = builtins.toJSON {
    command = "${pkgs.nodejs}/bin/npx";
    args = remoteArgs ++ [endpoint];
  };
  discoveryInstructions = ''
    # Executor tools

    For GitLab requests, start with the Executor MCP server's `search` tool.
    Call it with `query: "gitlab"`, adding terms such as "merge request" or
    "pipeline" to narrow the results. If the primary `executor` connection
    has no match, search the `devtools` Executor
    connection as well. In Claude Code, use ToolSearch if these tools are deferred.

    Executor exposes app tools through `search`, `describe`, and `call`. Use
    the exact path returned by search, inspect its input with describe, and
    pass that path and input to call on the same connection. If a connection
    needs sign-in or neither connection exposes the requested tool, say what
    blocked discovery.
  '';
in {
  programs.claude-code = {
    rules.executor = discoveryInstructions;
    mcpServers = {
      executor = {
        type = "http";
        url = endpoint;
      };
      devtools = {
        type = "http";
        url = devtoolsEndpoint;
      };
    };
  };

  programs.opencode.settings.mcp.executor = {
    type = "remote";
    url = endpoint;
  };

  home = {
    file.".codex/AGENTS.md".text = discoveryInstructions;

    # Codex rejects this server's OAuth issuer metadata; mcp-remote signs in over stdio.
    # Codex keeps a mutable config, so merge this entry through its CLI.
    activation.executorCodex = lib.hm.dag.entryAfter ["writeBoundary"] ''
      run ${codex}/bin/codex mcp add executor -- ${pkgs.nodejs}/bin/npx ${lib.escapeShellArgs (remoteArgs ++ [endpoint])}
      run ${codex}/bin/codex mcp add devtools -- ${pkgs.nodejs}/bin/npx ${lib.escapeShellArgs (remoteArgs ++ [devtoolsEndpoint])}
    '';

    # Keep Claude Desktop's mutable preferences when adding its MCP server.
    activation.executorClaudeDesktop = lib.hm.dag.entryAfter ["writeBoundary"] ''
      export PATH="${lib.makeBinPath [pkgs.coreutils pkgs.jq]}:$PATH"
      config_path="${config.xdg.configHome}/Claude/claude_desktop_config.json"
      mkdir -p "$(dirname "$config_path")"
      tmp_out=$(mktemp)

      if [ -f "$config_path" ] && jq -e . "$config_path" >/dev/null 2>&1; then
        jq --argjson server ${lib.escapeShellArg desktopServer} \
          '.mcpServers.executor = $server' "$config_path" >"$tmp_out"
      else
        jq -n --argjson server ${lib.escapeShellArg desktopServer} \
          '{mcpServers: {executor: $server}}' >"$tmp_out"
      fi

      install -m 600 "$tmp_out" "$config_path"
      rm -f "$tmp_out"
    '';
  };
}

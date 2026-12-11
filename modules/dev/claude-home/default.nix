# The claude-home personal Claude profile (~/.claude-home), launched by the
# claude-home wrapper script. Work claude (~/.claude) excludes home-based MCP
# servers: modules add those to `my.claudeHome.mcpServers` instead, and the
# activation below gives this profile the full set (work + home-based).
{
  config,
  lib,
  pkgs,
  ...
}: let
  # claude mcp add writes an explicit type; do the same for stdio servers.
  withTypes = lib.mapAttrs (_: server:
    if server ? command
    then {type = "stdio";} // server
    else server);
  mcpConfig = pkgs.writeText "claude-home-mcp.json" (
    builtins.toJSON {
      mcpServers = withTypes (config.programs.claude-code.mcpServers // config.my.claudeHome.mcpServers);
    }
  );
in {
  options.my.claudeHome.mcpServers = lib.mkOption {
    type = lib.types.attrsOf lib.types.raw;
    default = {};
    description = "MCP servers only for the claude-home profile (home-based services work claude should not see).";
  };

  config = {
    home.activation.claudeHomeMcp = lib.hm.dag.entryAfter ["writeBoundary"] ''
      export PATH="${
        lib.makeBinPath [
          pkgs.coreutils
          pkgs.jq
        ]
      }:$PATH"

      cfg_dir="$HOME/.claude-home"
      cfg="$cfg_dir/.claude.json"

      mkdir -p "$cfg_dir"
      [ -f "$cfg" ] || echo "{}" >"$cfg"

      tmp=$(mktemp)
      # Static config wins on managed keys; login state and user-added servers
      # survive the merge.
      jq -s '.[0] * .[1]' "$cfg" ${mcpConfig} >"$tmp"
      install -m 600 "$tmp" "$cfg"
      rm -f "$tmp"
    '';
  };
}

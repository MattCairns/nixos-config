# Work Claude Code (~/.claude) plus claude-home, a second, independently
# logged-in profile (~/.claude-home). Home-based MCP servers go in
# `my.claudeHome.mcpServers`, so only claude-home sees them.
{
  config,
  inputs,
  lib,
  pkgs,
  ...
}: let
  # Pinned ahead of llm-agents until numtide/llm-agents.nix#14042 merges;
  # then drop the override and run `nix flake update llm-agents`. x86_64-linux only.
  claude = inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.claude-code.overrideAttrs (_: rec {
    version = "2.1.354";
    src = pkgs.fetchurl {
      url = "https://storage.googleapis.com/claude-code-dist-86c565f3-f756-42ad-8dfa-d59b1c096819/claude-code-releases/${version}/linux-x64/claude";
      hash = "sha256-kN5PMn45t1DZWS9cUlSzmPQ7XbxvqpHcaItwBpZu1+U=";
    };
  });
  home = config.home.homeDirectory;
  # No Co-Authored-By trailer or PR footer from either profile.
  attribution = {
    commit = "";
    pr = "";
  };
  # claude mcp add writes an explicit type; do the same for stdio servers.
  withTypes = lib.mapAttrs (_: server:
    if server ? command
    then {type = "stdio";} // server
    else server);
in {
  options.my.claudeHome.mcpServers = lib.mkOption {
    type = lib.types.attrsOf lib.types.raw;
    default = {};
    description = "MCP servers only for the claude-home profile (home-based services work claude should not see).";
  };

  config = {
    programs.claude-code = {
      enable = true;
      package = claude;
      skills = import ./skills/sources.nix {inherit pkgs;};
    };

    home.packages = [
      (pkgs.writeShellScriptBin "claude-home" ''
        export CLAUDE_CONFIG_DIR="$HOME/.claude-home"
        mkdir -p "$CLAUDE_CONFIG_DIR"
        exec ${lib.getExe claude} "$@"
      '')
    ];

    # Space is a hold-tap layer key on the keyboard, so push-to-talk can't hold it.
    home.file.".claude/keybindings.json".text = builtins.toJSON {
      "$schema" = "https://www.schemastore.org/claude-code-keybindings.json";
      "$docs" = "https://code.claude.com/docs/en/keybindings";
      bindings = [
        {
          context = "Chat";
          bindings = {
            space = null;
            "meta+v" = "voice:pushToTalk";
          };
        }
      ];
    };

    # Claude writes both files itself; managed keys win, login state and
    # user-added servers survive.
    my.mutableJson = {
      "${home}/.claude/settings.json" = {
        "$schema" = "https://json.schemastore.org/claude-code-settings.json";
        editorMode = "vim";
        env = {
          CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS = "1";
          DISABLE_TELEMETRY = "1";
          DISABLE_ERROR_REPORTING = "1";
        };
        inherit attribution;
        permissions = {
          defaultMode = "plan";
          blockReadsOutsideWorkingDirectories = false;
          additionalDirectories = ["/tmp"];
        };
        modelSettings."claude-opus-5-5".effortLevel = "medium";
        extraKnownMarketplaces.unifi-plugins.source = {
          source = "github";
          repo = "sirkirby/unifi-mcp";
          ref = "network/v0.44.0";
        };
        enabledPlugins."unifi-network@unifi-plugins" = true;
      };
      "${home}/.claude-home/settings.json" = {inherit attribution;};
      "${home}/.claude-home/.claude.json".mcpServers =
        withTypes (config.programs.claude-code.mcpServers // config.my.claudeHome.mcpServers);
    };
  };
}

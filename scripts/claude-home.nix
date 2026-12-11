{pkgs}: let
  inherit (pkgs) lib;
  claude = lib.getExe pkgs.claude-code;
in
  pkgs.writeShellScriptBin "claude-home" ''
    set -euo pipefail

    # Second, independently logged-in Claude Code profile. Credentials and state
    # live in ~/.claude-home, separate from the work profile in ~/.claude.
    export CLAUDE_CONFIG_DIR="$HOME/.claude-home"
    mkdir -p "$CLAUDE_CONFIG_DIR"

    exec ${claude} "$@"
  ''

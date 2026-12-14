{
  config,
  inputs,
  lib,
  pkgs,
  ...
}: let
  codex = inputs.codex.packages.${pkgs.stdenv.hostPlatform.system}.default;
in {
  options.my.codexMcp = lib.mkOption {
    type = lib.types.attrsOf (lib.types.listOf lib.types.str);
    default = {};
    description = "Codex MCP servers: name -> arguments for `codex mcp add <name>`.";
  };

  config = {
    home.packages = [codex];

    # Codex keeps a mutable config, so merge entries through its CLI. Re-add
    # every time so each entry follows the current store path.
    home.activation.codexMcp = lib.hm.dag.entryAfter ["writeBoundary"] (
      lib.concatStrings (lib.mapAttrsToList (name: args: ''
          run ${codex}/bin/codex mcp remove ${name} >/dev/null 2>&1 || true
          run ${codex}/bin/codex mcp add ${name} ${lib.escapeShellArgs args}
        '')
        config.my.codexMcp)
    );
  };
}

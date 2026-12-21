{
  lib,
  pkgs,
  ...
}: {
  xdg.configFile =
    {
      "opencode/command/grill-with-docs.md".text = ''
        ---
        description: Grill a design and write docs as terms and decisions resolve.
        ---

        Use the `grill-with-docs` skill on $ARGUMENTS.
      '';
    }
    // lib.mapAttrs' (name: dir: lib.nameValuePair "opencode/skills/${name}" {source = dir;})
    (import ./skills/sources.nix {inherit pkgs;});

  programs.opencode = {
    enable = true;
    package = pkgs.opencode;
    settings = {
      agents.build.steps = 12;
      # markv only (defined in the framework config): hides built-in cloud providers.
      enabled_providers = ["markv"];
      autoupdate = false;
      permission = {
        "*" = "allow";
        bash = {
          "*" = "allow";
          "git push *" = "deny";
        };
      };
      watcher.ignore = ["/nix/store/**"];
    };
  };
}

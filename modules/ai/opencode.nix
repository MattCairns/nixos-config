{
  lib,
  pkgs,
  ...
}: let
  # Every model takes tools and allows 8K of output.
  model = name: context: extra:
    {
      inherit name;
      capabilities.tools = true;
      limit = {
        inherit context;
        output = 8192;
      };
    }
    // extra;
  noThinking = {body.reasoning_effort = "none";};
in {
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
      model = lib.mkDefault "ollama/qwen3.5-opencode:9b"; # machine configs may override
      agents.build.steps = 12;
      # Ollama only: hides built-in cloud providers (anthropic, openai, google, ...).
      # Machine configs may add more Ollama hosts (e.g. markv on framework).
      enabled_providers = ["ollama" "markv" "inkling-markv"];
      providers.ollama = {
        name = "Ollama (desktop)";
        settings.baseURL = "http://127.0.0.1:11436/v1";
        models = {
          "qwen3-vl:4b-instruct" = model "Qwen 3 VL 4B Instruct (desktop)" 32768 {};
          "lfm2.5:8b" = model "LFM 2.5 8B (desktop)" 16384 {};
          "qwen2.5-coder:7b-instruct" = model "Qwen 2.5 Coder 7B Instruct (unreliable on this runtime)" 32768 {};
          "qwen2.5:7b-instruct-q4_K_M" = model "Qwen 2.5 7B Instruct Q4_K_M (desktop)" 16384 {};
          "qwen3:8b" = model "Qwen 3 8B (desktop)" 32768 noThinking;
          "qwen3.5:9b" = model "Qwen 3.5 9B (desktop, 64K default context)" 32768 noThinking;
          "qwen3.5-opencode:9b" = model "Qwen 3.5 9B OpenCode (32K, non-thinking)" 32768 noThinking;
        };
      };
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

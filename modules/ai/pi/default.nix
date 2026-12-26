{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (config.my) searxngUrl;
  sunStrataCompaction = {
    reserveTokens = 32768;
    keepRecentTokens = 24576;
  };
in {
  # Pi coding agent (~/.pi/agent). Extensions installed by Orca/Superset and auth.json stay unmanaged.
  programs.pi-coding-agent = {
    enable = true;

    # pi writes settings.json itself (e.g. lastChangelogVersion); merge these keys on activation.
    mutableSettings = true;
    settings = {
      # pi installs missing packages into ~/.pi/agent/npm. This list replaces the one in
      # settings.json on activation, so add packages here rather than with `pi install`.
      packages = [
        "npm:pi-web-access@0.49.0"
        "npm:@juanhuttemann/pi-deep-research@0.22.0"
      ];
      defaultProvider = "markv-ninfer-qwen4";
      defaultModel = "muse-glimmer-1.5";
      defaultThinkingLevel = "medium";
      # Glimmer: "high" asks it for reasoning strength 256 (medium is 32), still concise.
      modelThinkingLevels."markv-ninfer-qwen4/muse-glimmer-1.5" = "high";
      # A cold ~250K-token Glimmer prompt takes over 4 min before the first token (~1k tok/s prefill).
      httpIdleTimeoutMs = 600000;
      compaction = {
        enabled = true;
        modelOverrides = {
          # 256K window: compact at ~200K, where decode has fallen to ~45 tok/s; keep 40K verbatim.
          "markv-ninfer-qwen4/muse-glimmer-1.5" = {
            reserveTokens = 60000;
            keepRecentTokens = 40000;
          };
          "markv-ninfer-qwen4/qwen4-35b-a3b-ud-iq4xs" = {
            reserveTokens = 500000;
            keepRecentTokens = 40000;
          };
          "sun-strata/qwen4-35b-a3b" = sunStrataCompaction;
          "sun-strata/qwen4-35b-a3b-abliterated" = sunStrataCompaction;
        };
      };
    };

    # Local OpenAI-compatible endpoints (markv NInfer tunnels, local Slack model); keys are placeholders.
    models = builtins.fromJSON (builtins.readFile ./models.json);
  };

  home.packages = [(pkgs.callPackage ./drsh.nix {})];

  # Search only through our own SearXNG, and never call a model from the extension. It reads
  # the first path when XDG_CONFIG_HOME is set and the second otherwise; without a config it
  # silently searches with Exa, so write both.
  my.mutableJson =
    lib.genAttrs [
      "${config.xdg.configHome}/pi/web-search.json"
      "${config.programs.pi-coding-agent.configDir}/web-search.json"
    ] (_: {
      searxngBaseUrl = searxngUrl;
      # Its SSRF guard blocks private addresses: nas over Tailscale and on the LAN.
      ssrf.allowRanges = ["100.74.61.112/32" "192.168.1.10/32"];
      webSearch.allowedProviders = ["searxng"];
      retrievalOnly = true;
    });

  # JSON is valid YAML. Models come from pi, so drsh only needs its search.
  xdg.configFile."deep-research/config.yaml".text = builtins.toJSON {
    searxng_url = searxngUrl;
    update_check = false;
  };
}

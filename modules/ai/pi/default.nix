_: {
  # Pi coding agent (~/.pi/agent). The binary comes from `nix profile` (pi 1.8, ahead of this
  # flake's nixpkgs); drop `package = null` once nixpkgs catches up. Extensions installed by
  # Orca/Superset and auth.json stay unmanaged.
  programs.pi-coding-agent = {
    enable = true;
    package = null;

    # pi writes settings.json itself (e.g. lastChangelogVersion); merge these keys on activation.
    mutableSettings = true;
    settings = {
      defaultProvider = "markv-ninfer-qwen4";
      defaultModel = "qwen4-35b-a3b-ud-iq4xs";
      defaultThinkingLevel = "medium";
      # Glimmer: "high" asks it for reasoning strength 256 (medium is 32), still concise.
      modelThinkingLevels."markv-ninfer-qwen4/muse-glimmer-1.5" = "high";
      # A cold ~250K-token Glimmer prompt takes over 4 min before the first token (~1k tok/s prefill).
      httpIdleTimeoutMs = 600000;
      compaction.modelOverrides = {
        # 256K window: compact at ~200K, where decode has fallen to ~45 tok/s; keep 40K verbatim.
        "markv-ninfer-qwen4/muse-glimmer-1.5" = {
          reserveTokens = 60000;
          keepRecentTokens = 40000;
        };
        "markv-ninfer-qwen4/qwen4-35b-a3b-ud-iq4xs" = {
          reserveTokens = 500000;
          keepRecentTokens = 40000;
        };
      };
    };

    # Local OpenAI-compatible endpoints (markv NInfer tunnels, local Slack model); keys are placeholders.
    models = builtins.fromJSON (builtins.readFile ./models.json);
  };
}

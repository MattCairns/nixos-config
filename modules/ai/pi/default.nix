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
      defaultModel = "qwen4-35b-a3b-abliterated";
      defaultThinkingLevel = "medium";
      compaction.modelOverrides = {
        "markv-ninfer-qwen4/qwen4-35b-a3b-abliterated".reserveTokens = 40000;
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

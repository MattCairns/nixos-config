# Local dictation (Super+D). The service and its Vulkan build are in config/workstation.nix.
{
  config,
  pkgs,
  ...
}: {
  xdg.dataFile."pywhispercpp/models/ggml-large-v3-turbo.bin".source = pkgs.fetchurl {
    url = "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo.bin";
    hash = "sha256-H8cPd0046xaZk6w5Huo1fvR8iHV+9y7llDh5t+jivGk=";
  };

  # hyprwhspr keeps its config writable for app and CLI settings.
  my.mutableJson."${config.xdg.configHome}/hyprwhspr/config.json" = {
    model = "large-v3-turbo";
    whisper_prompt_en = "Transcribe with proper capitalization, including sentence beginnings, proper nouns, titles, and standard English capitalization rules. We talked about Horizon, the Verdin and Khadas boards, and OOR.";
    word_overrides = {
      "hyper whisper" = "hyprwhspr"; # upstream default
      caddis = "khadas";
      candace = "khadas";
      o-r = "OOR";
      verdant = "verdin";
      verdon = "verdin";
      virgin = "verdin";
    };
  };
}

# Local dictation (Super+D). The service and its Vulkan build are in config/workstation.nix.
{
  config,
  lib,
  pkgs,
  ...
}: let
  configFile = "${config.xdg.configHome}/hyprwhspr/config.json";
  # Slack only: lowercase sentence-initial capitals ("The" -> "the"; "I", "OOR" untouched).
  casualSlack = pkgs.writeShellScript "hyprwhspr-casual-slack" ''
    class=$(${pkgs.hyprland}/bin/hyprctl activewindow -j | ${pkgs.jq}/bin/jq -r '.class // empty')
    if [ "''${class,,}" = slack ]; then
      ${pkgs.perl}/bin/perl -0pe 's/(^|[.!?]["\x27)\]]*\s+)([A-Z])(?=[a-z])/$1\l$2/g'
    else
      cat
    fi
  '';
in {
  # 8-bit turbo: same output as f16 in tests, ~0.1s faster on the 780M.
  xdg.dataFile."pywhispercpp/models/ggml-large-v3-turbo-q8_0.bin".source = pkgs.fetchurl {
    url = "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo-q8_0.bin";
    hash = "sha256-MX62nBFnPJ3h4fDUWbJTmZgE7HGsTCPBfs9fviTiWaE=";
  };

  # hyprwhspr keeps its config writable for app and CLI settings.
  my.mutableJson.${configFile} = {
    # Super+D in Hyprland drives recording; hyprwhspr doesn't grab keys itself.
    external_bindings = true;
    language = "en";
    model = "large-v3-turbo-q8_0";
    # Beam search (5 beams) cost ~0.1-0.2s per clip for no change in tested output.
    sampling_strategy = "greedy";
    # Silero VAD pads segment ends but not starts, so it clipped the first word.
    # Explicitly false: mutableJson only merges, so dropping the key would leave it on.
    pywhispercpp_use_vad = false;
    filter_filler_words = true;
    # Pause playing media while recording.
    audio_ducking = true;
    audio_ducking_mode = "pause";
    post_transcription_hook = "${casualSlack}";
    # Whisper imitates the prompt's style rather than following instructions,
    # so it's written as sample output that uses the vocabulary.
    whisper_prompt_en = "Notes from today. We talked about Horizon, the Verdin and Khadas boards, and OOR.";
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

  # hyprwhspr reads its config only at startup, and its service is NixOS-level, so
  # Home Manager won't restart it. Restart it when the managed settings change.
  home.activation.hyprwhsprRestart = lib.hm.dag.entryAfter ["mutableJson"] ''
    stamp="${config.xdg.stateHome}/hyprwhspr-managed.sha256"
    new=${builtins.hashString "sha256" (builtins.toJSON config.my.mutableJson.${configFile})}
    if [ "$(cat "$stamp" 2>/dev/null)" != "$new" ]; then
      run ${pkgs.systemd}/bin/systemctl --user try-restart hyprwhspr.service || true
      run mkdir -p "$(dirname "$stamp")"
      run --quiet sh -c 'echo "$1" > "$2"' _ "$new" "$stamp"
    fi
  '';
}

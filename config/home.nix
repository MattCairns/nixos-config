{
  config,
  inputs,
  lib,
  pkgs,
  user,
  ...
}: let
  # Orca's Linux computer-use driver imports gi + Atspi from the python3 on PATH.
  pythonWithAtspi = pkgs.python3.buildEnv.override {
    extraLibs = [pkgs.python3.pkgs.pygobject3];
    makeWrapperArgs = [
      "--prefix"
      "GI_TYPELIB_PATH"
      ":"
      "${pkgs.at-spi2-core}/lib/girepository-1.0:${pkgs.gobject-introspection}/lib/girepository-1.0"
    ];
  };
  codex = inputs.codex.packages.${pkgs.stdenv.hostPlatform.system}.default;
  homeAssistantMcp = pkgs.writeShellScript "home-assistant-mcp" ''
    exec ${pkgs.nodejs}/bin/npx -y mcp-remote@0.16.0 "$(cat ${config.sops.secrets."ha-mcp-url".path})" --allow-http
  '';
  workFirefoxBrowser = pkgs.writeShellScriptBin "firefox-work" ''
    exec ${pkgs.firefox}/bin/firefox -P work --name=firefox-work "$@"
  '';
  wrappedGlab = pkgs.writeShellScriptBin "glab" ''
    exec env BROWSER="${workFirefoxBrowser}/bin/firefox-work" ${pkgs.glab}/bin/glab "$@"
  '';
  slackBrowser = pkgs.writeShellScriptBin "xdg-open" ''
    exec ${workFirefoxBrowser}/bin/firefox-work "$@"
  '';
  slackWithWorkBrowser = pkgs.writeShellScriptBin "slack" ''
    exec env PATH="${slackBrowser}/bin:$PATH" ${pkgs.slack}/bin/slack "$@"
  '';
  hyprwhsprSettings = {
    model = "large-v3-turbo";
    whisper_prompt_en = "Transcribe with proper capitalization, including sentence beginnings, proper nouns, titles, and standard English capitalization rules. We talked about Horizon, the Verdin and Khadas boards, and OOR.";
    word_overrides = {
      caddis = "khadas";
      candace = "khadas";
      o-r = "OOR";
      verdant = "verdin";
      verdon = "verdin";
      virgin = "verdin";
    };
  };
  mergeHyprwhsprSettings = pkgs.writeShellScript "merge-hyprwhspr-settings" ''
    set -euo pipefail
    export PATH=${lib.makeBinPath [pkgs.coreutils pkgs.diffutils pkgs.jq]}

    settings="$1"
    mkdir -p -- "$(dirname -- "$settings")"
    updated=$(mktemp -- "$settings.XXXXXX")
    trap 'rm -f -- "$updated"' EXIT

    if [ -e "$settings" ]; then
      cat -- "$settings"
    else
      printf '{}\n'
    fi | jq -e --argjson managed ${lib.escapeShellArg (builtins.toJSON hyprwhsprSettings)} '
      .word_overrides //= {"hyper whisper": "hyprwhspr"} | . * $managed
    ' > "$updated"

    if ! cmp -s -- "$settings" "$updated"; then
      mv -T -- "$updated" "$settings"
    fi
  '';
in {
  imports = [
    ../modules
  ];

  # Merge into Codex's mutable config; re-add so the entry follows the store path.
  home.activation.playwrightCodex = lib.hm.dag.entryAfter ["writeBoundary"] ''
    run ${codex}/bin/codex mcp remove playwright >/dev/null 2>&1 || true
    run ${codex}/bin/codex mcp add playwright -- ${lib.getExe pkgs.playwright-mcp}
  '';

  home.activation.homeAssistantCodex = lib.hm.dag.entryAfter ["writeBoundary"] ''
    run ${codex}/bin/codex mcp remove homeAssistant >/dev/null 2>&1 || true
    run ${codex}/bin/codex mcp add homeAssistant -- ${homeAssistantMcp}
  '';

  # hyprwhspr keeps its config writable for app and CLI settings.
  home.activation.hyprwhsprSettings = lib.hm.dag.entryAfter ["linkGeneration"] ''
    run ${mergeHyprwhsprSettings} ${lib.escapeShellArg "${config.xdg.configHome}/hyprwhspr/config.json"}
  '';

  sops = {
    age.sshKeyPaths = ["${config.home.homeDirectory}/.ssh/id_ed25519"];
    defaultSopsFile = ../secrets/secrets.yaml;
    secrets = {
      openai-api-key = {};
      toggl-api-key = {};
      context7-token = {};
      ha-mcp-url = {};
      ha-ntfy-topic = {};
      bitwarden-session-key = {};
      gitlab-token = {};
      vessel-configs-vault-pass = {};
      mender-api-key = {};
      mender-tenant-token = {};
      xmg-user-staging = {};
      xmg-pass-staging = {};
      xmg-entry-user-staging = {};
      xmg-entry-pass-staging = {};
      # Fine-grained: Code Download + Package Read on open-ocean-robotics (git + uv/PyPI registries).
      gitlab-netrc-token = {};
    };
    templates.netrc = {
      content = ''
        machine gitlab.com login oauth2 password ${config.sops.placeholder.gitlab-netrc-token}
      '';
      path = "${config.home.homeDirectory}/.netrc";
    };
  };

  programs = {
    nix-index = {
      enable = true;
      enableFishIntegration = true;
    };

    zoxide = {
      enable = true;
      enableFishIntegration = true;
    };

    atuin.enable = true;
  };

  xdg = {
    enable = true;
    cacheHome = "${config.home.homeDirectory}/.local/cache";
    dataFile."pywhispercpp/models/ggml-large-v3-turbo.bin".source = pkgs.fetchurl {
      url = "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo.bin";
      hash = "sha256-H8cPd0046xaZk6w5Huo1fvR8iHV+9y7llDh5t+jivGk=";
    };
    configFile."wallpapers".source = ../assets/wallpapers;
    configFile."bin".source = ../scripts/bin;
    configFile."tuicr/config.toml".text = ''
      diff_watch_interval_ms = 1000
    '';

    desktopEntries.slack = {
      name = "Slack";
      comment = "Slack Desktop";
      genericName = "Slack Client for Linux";
      exec = "${slackWithWorkBrowser}/bin/slack %U";
      icon = "slack";
      type = "Application";
      startupNotify = true;
      categories = [
        "Network"
        "InstantMessaging"
      ];
      mimeType = ["x-scheme-handler/slack"];
    };
  };

  # Also export to the systemd user manager so daemons it starts (e.g.
  # gnome-keyring) see the same paths as login shells.
  systemd.user.sessionVariables = {
    XDG_CONFIG_HOME = config.xdg.configHome;
    XDG_CACHE_HOME = config.xdg.cacheHome;
    XDG_DATA_HOME = config.xdg.dataHome;
    inherit (config.home.sessionVariables) XDG_BIN_HOME;
  };

  home = {
    username = user;
    homeDirectory = "/home/${user}";
    sessionPath = [
      "${config.xdg.configHome}/bin"
      "${config.home.homeDirectory}/.local/bin"
    ];
    sessionVariables.XDG_BIN_HOME = "${config.home.homeDirectory}/.local/bin";

    packages = with pkgs;
      [
        # Terminal
        mosh
        inputs.rex.packages.${pkgs.stdenv.hostPlatform.system}.default
        tailcat
        btop
        presenterm
        ripgrep
        fd
        wget
        curlWithGnuTls
        ncdu
        eza
        wl-clipboard
        magic-wormhole
        dust
        jq
        inputs.claude-desktop.packages.${pkgs.stdenv.hostPlatform.system}.claude-desktop-fhs

        # Communication
        slackWithWorkBrowser
        discord
        signal-desktop

        # Video/Audio
        vlc

        # File Management
        ranger
        rsync
        unzip

        # Misc Apps
        killall
        veracrypt
        obsidian # electron insecure
        libnotify
        hyprshot
        qgroundcontrol
        bitwarden-cli
        workFirefoxBrowser

        # Dev tools
        pre-commit
        lazygit
        tuicr
        wrappedGlab
        qwen-code
        antigravity-cli
        pythonWithAtspi

        # Formatters
        alejandra
        black

        codex
        bubblewrap
      ]
      ++ map (script: pkgs.callPackage script {}) [
        ../scripts/tmux-sessionizer.nix
        ../scripts/tmux-windowizer.nix
        ../scripts/tmux-switch-session.nix
        ../scripts/tmux-switch-ssh-session.nix
        ../scripts/tmux-ssh.nix
        ../scripts/herdr-sessionizer.nix
        ../scripts/warp.nix
        ../scripts/fs-diff.nix
        ../scripts/oor-bw-pw.nix
        ../scripts/open-git.nix
        ../scripts/claude-home.nix
      ];

    pointerCursor = {
      enable = true;
      name = "phinger-cursors-light";
      package = pkgs.phinger-cursors;
      size = 32;
      gtk.enable = true;
    };

    stateVersion = "22.11";
  };
}

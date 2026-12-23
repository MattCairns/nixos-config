{
  config,
  inputs,
  lib,
  pkgs,
  user,
  ...
}: let
  system = pkgs.stdenv.hostPlatform.system;
in {
  imports = [../modules];

  # Secrets are declared next to the module that uses them.
  sops = {
    age.sshKeyPaths = ["${config.home.homeDirectory}/.ssh/id_ed25519"];
    defaultSopsFile = ../secrets/secrets.yaml;
    # Fine-grained: Code Download + Package Read on open-ocean-robotics (git + uv/PyPI registries).
    secrets.gitlab-netrc-token = {};
    templates.netrc = {
      content = ''
        machine gitlab.com login oauth2 password ${config.sops.placeholder.gitlab-netrc-token}
      '';
      path = "${config.home.homeDirectory}/.netrc";
    };
  };

  xdg = {
    enable = true;
    cacheHome = "${config.home.homeDirectory}/.local/cache";
    configFile = {
      "wallpapers".source = ../assets/wallpapers;
      "bin".source = ../scripts/bin;
      "tuicr/config.toml".text = ''
        diff_watch_interval_ms = 10000
      '';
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
        inputs.rex.packages.${system}.default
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
        inputs.claude-desktop.packages.${system}.claude-desktop-fhs

        # Communication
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

        # Dev tools
        pre-commit
        lazygit
        tuicr
        qwen-code
        antigravity-cli
        inputs.llm-agents.packages.${system}.dsh
        bubblewrap

        # Formatters
        alejandra
        black
      ]
      # Every scripts/*.nix is a `{pkgs}: writeShellScriptBin ...` package.
      ++ lib.mapAttrsToList (name: _: pkgs.callPackage ../scripts/${name} {})
      (lib.filterAttrs (name: _: lib.hasSuffix ".nix" name) (builtins.readDir ../scripts));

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

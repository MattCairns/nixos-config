{
  pkgs,
  options,
  user,
  ...
}: let
  rnnoise_config = {
    "context.modules" = [
      {
        "name" = "libpipewire-module-filter-chain";
        "args" = {
          "node.description" = "Noise Canceling source";
          "media.name" = "Noise Canceling source";
          "filter.graph" = {
            "nodes" = [
              {
                "type" = "ladspa";
                "name" = "rnnoise";
                "plugin" = "librnnoise_ladspa";
                "label" = "noise_suppressor_stereo";
                "control" = {
                  "VAD Threshold (%)" = 85.0;
                };
              }
            ];
          };
          "audio.position" = [
            "FL"
            "FR"
          ];
          "capture.props" = {
            "node.name" = "effect_input.rnnoise";
            "node.passive" = true;
            "node.target" = "alsa_input.usb-Focusrite_Scarlett_2i2_USB-00.HiFi__Mic1__source";
          };
          "playback.props" = {
            "node.name" = "effect_output.rnnoise";
            "media.class" = "Audio/Source";
          };
        };
      }
    ];
  };

  # Login screen themed to match hyprlock (Tokyo Night Moon over cliffs.jpg).
  sddmTheme = pkgs.sddm-astronaut.override {
    embeddedTheme = "astronaut";
    themeConfig = {
      Background = "${../assets/wallpapers/cliffs.jpg}";
      CropBackground = "true";
      PartialBlur = "true";
      Font = "JetBrainsMono Nerd Font";
      HourFormat = "HH:mm";
      DateFormat = "dddd, d MMMM";
      TimeTextColor = "#c8d3f5";
      DateTextColor = "#82aaff";
      HeaderTextColor = "#82aaff";
      FormBackgroundColor = "#1e2030";
      LoginFieldBackgroundColor = "#222436";
      PasswordFieldBackgroundColor = "#222436";
      LoginFieldTextColor = "#c8d3f5";
      PasswordFieldTextColor = "#c8d3f5";
      UserIconColor = "#82aaff";
      PasswordIconColor = "#82aaff";
      PlaceholderTextColor = "#828bb8";
      WarningColor = "#ff757f";
      LoginButtonBackgroundColor = "#82aaff";
      LoginButtonTextColor = "#1e2030";
      SystemButtonsIconsColor = "#c8d3f5";
      SessionButtonTextColor = "#c8d3f5";
      VirtualKeyboardButtonTextColor = "#c8d3f5";
      DropdownTextColor = "#c8d3f5";
      DropdownBackgroundColor = "#1e2030";
      DropdownSelectedBackgroundColor = "#2f334d";
      HighlightTextColor = "#1e2030";
      HighlightBackgroundColor = "#82aaff";
      HighlightBorderColor = "#82aaff";
      HoverUserIconColor = "#c099ff";
      HoverPasswordIconColor = "#c099ff";
      HoverSystemButtonsIconsColor = "#c099ff";
      HoverSessionButtonTextColor = "#c099ff";
      HoverVirtualKeyboardButtonTextColor = "#c099ff";
    };
  };
in {
  nixpkgs.config.allowUnfree = true;

  boot = {
    kernelPackages = pkgs.linuxPackages_latest;

    # Bootloader.
    loader = {
      timeout = 1;
      efi.canTouchEfiVariables = true;
      systemd-boot.enable = true;
    };
    binfmt.emulatedSystems = ["aarch64-linux"];

    # Root is only visible after LUKS unlock; don't drop to emergency mode
    # if the password takes longer than the default 90s device timeout.
    initrd.systemd.settings.Manager.DefaultDeviceTimeoutSec = "infinity";
  };

  nix = {
    package = pkgs.nixVersions.stable;
    settings = {
      experimental-features = [
        "nix-command"
        "flakes"
      ];
      # Faster substitution: defaults are 25 connections / 16 jobs / 64 MiB buffer.
      http-connections = 128;
      max-substitution-jobs = 64;
      download-buffer-size = 524288000;
      trusted-users = [
        "root"
        user
      ];
      substituters = [
        "https://cache.nixos.org"
        "https://mattcairns-cachix.cachix.org"
        "https://noctalia.cachix.org"
      ];
      trusted-public-keys = [
        "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
        "mattcairns-cachix.cachix.org-1:bl0XYmyFCxApUSk4Eo9xAqjI7HeWBym1arunM4hLvHQ="
        "noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4="
      ];
    };
  };

  # Enable networking
  networking = {
    networkmanager.enable = true;
    # Unraid box shared from the personal tailnet; MagicDNS is off in the work tailnet.
    hosts."100.74.61.112" = ["nas.alligator-beaver.ts.net"];
    firewall = {
      enable = true;
      checkReversePath = "loose";
      allowedUDPPorts = [
        14559
        14557
        5000
        51820
      ];
      allowedTCPPorts = [
        4096
        6768 # Orca runtime server (Orca Mobile over LAN)
        14557
      ];
    };
  };

  # Set your time zone and locale
  time.timeZone = "America/Vancouver";
  i18n.defaultLocale = "en_CA.UTF-8";

  programs = {
    nh = {
      enable = true;
      flake = "/home/${user}/nixos-config";
      clean = {
        enable = true;
        dates = "weekly";
        extraArgs = "--keep-since 30d";
      };
    };

    ssh.startAgent = true;
    ssh.extraConfig = ''
      Match localuser ${user}
        IdentityFile ~/.ssh/${user}_openoceanrobotics_com
    '';
    # adb.enable = true;

    hyprland = {
      enable = true;
      xwayland.enable = true;
    };
    hyprlock.enable = true;

    # File manager and the services XFCE used to provide for it.
    thunar.enable = true;
    xfconf.enable = true;
    dconf.enable = true;

    gnupg.agent.enable = true;

    # Set up shell
    fish.enable = true;
  };

  services = {
    # udev rules
    udev = {
      packages = [pkgs.qmk-udev-rules];
      extraRules = ''
        SUBSYSTEM=="tty", ATTRS{product}=="CubeOrange", SYMLINK="ttyPIXHAWK"
      '';
    };

    # Local speech-to-text dictation (Super+D, bound in Hyprland).
    hyprwhspr = {
      enable = true;
      users = [user];
      # Upstream builds whisper.cpp CPU-only with no SIMD flags (SSE only).
      # Enable AVX2/FMA/F16C and Vulkan GPU offload: 3s clip 5.1s -> 0.1s on the 780M.
      package = options.services.hyprwhspr.package.default.override {
        callPackage = fn: args:
        # Upstream's pinned Click wheel reaches torch via fsspec's test deps, so torch
        # misses the cache and builds from source. Stock fsspec restores the cached torch.
          if baseNameOf fn == "cohere-python.nix"
          then let
            inherit (args) python313;
          in
            pkgs.callPackage fn (
              args
              // {
                python313 =
                  python313
                  // {
                    override = a:
                      python313.override (
                        a
                        // {
                          packageOverrides = pkgs.lib.composeExtensions a.packageOverrides (
                            _: _: {
                              inherit (python313.pkgs) fsspec;
                            }
                          );
                        }
                      );
                  };
              }
            )
          else if baseNameOf fn == "pywhispercpp.nix"
          then
            (pkgs.callPackage fn args).overridePythonAttrs (old: {
              nativeBuildInputs = old.nativeBuildInputs ++ [pkgs.shaderc];
              buildInputs =
                (old.buildInputs or [])
                ++ (with pkgs; [
                  vulkan-headers
                  vulkan-loader
                  spirv-headers
                ]);
              env =
                old.env
                // {
                  CMAKE_ARGS = "${old.env.CMAKE_ARGS} -DGGML_AVX=ON -DGGML_AVX2=ON -DGGML_FMA=ON -DGGML_F16C=ON -DGGML_VULKAN=ON";
                };
            })
          else pkgs.callPackage fn args;
      };
    };

    openssh.enable = true;
    tailscale.enable = true;

    xserver.enable = true;

    # Provides org.a11y.Bus so AT-SPI clients (Orca computer use) can connect.
    gnome.at-spi2-core.enable = true;

    # File manager services (see programs.thunar).
    gvfs.enable = true;
    tumbler.enable = true;
    udisks2.enable = true;

    displayManager.sddm = {
      enable = true;
      wayland.enable = true;
      package = pkgs.kdePackages.sddm;
      theme = "sddm-astronaut-theme";
      extraPackages =
        [
          sddmTheme
        ]
        ++ (with pkgs.kdePackages; [
          qtmultimedia
          qtsvg
          qtvirtualkeyboard
        ]);
    };
    displayManager.defaultSession = "hyprland";

    # Enable CUPS to print documents.
    printing = {
      enable = true;
      drivers = [pkgs.hplip];
    };

    # Unlocks the login keyring with your SDDM password (SDDM's PAM stack
    # substacks "login", so this applies there too) so apps like Slack that
    # use libsecret/Secret Service don't prompt for it after every reboot.
    gnome.gnome-keyring.enable = true;

    gnome.gcr-ssh-agent.enable = false;

    # Prevent UPower from tracking Cantor keyboard battery via BlueZ
    dbus.packages = [
      pkgs.gcr_4
      (pkgs.writeTextDir "share/dbus-1/system.d/block-cantor-battery.conf" ''
        <!DOCTYPE busconfig PUBLIC
         "-//freedesktop//DTD D-BUS Bus Configuration 1.0//EN"
         "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
        <busconfig>
          <policy user="root">
            <deny send_destination="org.bluez"
                  send_path="/org/bluez/hci0/dev_C8_7B_89_9F_45_98"
                  send_interface="org.freedesktop.DBus.Properties"
                  send_member="GetAll"/>
          </policy>
        </busconfig>
      '')
    ];

    # Enable sound with pipewire.
    pulseaudio.enable = false;
    pipewire = {
      enable = true;
      alsa.enable = true;
      alsa.support32Bit = true;
      pulse.enable = true;
      extraLadspaPackages = [pkgs.rnnoise-plugin];
      extraConfig.pipewire."99-input-denoising" = rnnoise_config;
    };

    # Enable syncthing
    syncthing = {
      enable = true;
      openDefaultPorts = true;
      configDir = "/home/${user}/.config/syncthing";
      dataDir = "/home/${user}/.config/syncthing";
      user = "${user}";
    };
  };

  xdg.portal = {
    enable = true;
    extraPortals = [
      pkgs.xdg-desktop-portal-gtk
      pkgs.xdg-desktop-portal-gnome
    ];
    config.common.default = "*";
    config.hyprland = {
      default = [
        "hyprland"
        "gnome"
        "gtk"
      ];
      "org.freedesktop.impl.portal.FileChooser" = ["gtk"];
    };
  };

  fonts.packages = with pkgs; [
    font-awesome
    # Comprehensive Nerd Fonts collection to ensure all icons are available
    nerd-fonts.iosevka
    nerd-fonts.fira-code
    nerd-fonts.jetbrains-mono
    nerd-fonts.sauce-code-pro
    # Additional fonts that may contain missing icons
    nerd-fonts.hack
    nerd-fonts.dejavu-sans-mono
    nerd-fonts.roboto-mono
    # Symbol and icon fonts
    noto-fonts
    noto-fonts-color-emoji
    siji
    liberation_ttf
  ];

  security = {
    polkit.enable = true;

    sudo = {
      enable = true;
      extraRules = [
        {
          commands = [
            {
              command = "/run/current-system/sw/bin/nixos-rebuild";
              options = ["NOPASSWD"];
            }
          ];
          users = ["${user}"];
        }
        {
          commands = [
            {
              command = "${pkgs.tailscale}/bin/tailscale";
              options = ["NOPASSWD"];
            }
          ];
          groups = ["wheel"];
        }
      ];
    };

    # Realtime scheduling for pipewire.
    rtkit.enable = true;

    # eMudhra intermediate key compromise (https://emudhra.we-have-a-problem.com/).
    # Remove once nixpkgs cacert drops/blocks these roots.
    pki.caCertificateBlacklist = [
      "Comodo AAA Services root"
    ];
  };

  users = {
    extraGroups.audio.members = ["${user}"];
    extraGroups.docker.members = ["${user}"];

    # Set up shell
    defaultUserShell = pkgs.fish;
  };

  # HOME-relative variables (XDG_*_HOME, ~/.local/bin) live in
  # config/home.nix: pam_env expands ${HOME} before it is set, which
  # produced paths like /.local/share for early session daemons.
  environment.sessionVariables = {
    EDITOR = "nvim";
    XCURSOR_SIZE = "32";
  };

  # Globally available packages
  environment.systemPackages = [
    sddmTheme
    pkgs.docker-compose
    pkgs.google-chrome
    pkgs.xkeyboard_config
    pkgs.nodejs
    pkgs.pavucontrol
    pkgs.git-lfs
    pkgs.moonlight-qt
    pkgs.sccache
    # Audio tools
    pkgs.wireplumber
    pkgs.comma
    # pkgs.vagrant
  ];

  hardware.enableRedistributableFirmware = true;

  virtualisation.docker.enable = true;
}

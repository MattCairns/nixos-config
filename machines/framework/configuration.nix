{
  lib,
  pkgs,
  user,
  ...
}: let
  # Toggle the PA278CV (by serial; the PA278QV is left alone) between this
  # laptop and the desktop "sun" (HDMI-1, VCP 60 = x11) over DDC/CI. The
  # laptop's own input code is remembered when leaving so it can be restored.
  monitorToggle = pkgs.writeShellScript "monitor-toggle" ''
    serial=LCLMQS261918
    dir="''${XDG_RUNTIME_DIR:-/tmp}"
    state="$dir/monitor-toggle-laptop-input"
    busfile="$dir/monitor-toggle-bus"
    # --sn makes every call probe all I2C buses (seconds). Find the bus once,
    # cache it, and address it directly; the fast flags skip read-back and
    # shorten ddcutil's conservative sleeps.
    ddcutil() { ${pkgs.ddcutil}/bin/ddcutil --noverify --skip-ddc-checks --sleep-multiplier 0.1 "$@"; }
    find_bus() {
      ${pkgs.ddcutil}/bin/ddcutil detect --terse 2>/dev/null \
        | ${pkgs.gawk}/bin/awk -v s="$serial" '/I2C bus:/ {b=$NF} index($0, s) {sub(".*i2c-", "", b); print b; exit}' \
        > "$busfile"
    }
    ddc() { ddcutil --bus "$(cat "$busfile")" "$@"; }
    [ -s "$busfile" ] || find_bus
    cur=$(ddc getvcp 60 --terse 2>/dev/null | ${pkgs.gawk}/bin/awk '{print $4}')
    if [ -z "$cur" ]; then # cached bus went stale (re-enumerated); redo once
      find_bus
      cur=$(ddc getvcp 60 --terse 2>/dev/null | ${pkgs.gawk}/bin/awk '{print $4}')
    fi
    if [ -n "$cur" ] && [ "$cur" != x11 ]; then
      echo "$cur" > "$state"
      # sun's hypridle blanks its HDMI output when idle; wake it in parallel
      # with the switch rather than ahead of it.
      ${pkgs.openssh}/bin/ssh -o BatchMode=yes -o ConnectTimeout=3 sun bash -s <<'EOF' &
    export XDG_RUNTIME_DIR=/run/user/1000
    export HYPRLAND_INSTANCE_SIGNATURE=$(ls /run/user/1000/hypr | head -1)
    hyprctl dispatch 'hl.dsp.dpms({ action = "on" })'
    EOF
      ddc setvcp 60 x11
      wait
    else
      ddc setvcp 60 "$(cat "$state" 2>/dev/null || echo x0f)"
    fi
  '';

  # SSH port forwards between this laptop and the desktop "sun" for Pi.
  # Managed here (not hand-written unit files) so an unreachable sun backs off
  # instead of restarting every 10s and flooding the journal: ssh exits at once
  # with "No route to host", before ConnectTimeout applies.
  piSunForward = {
    description,
    port,
    direction ? "-R",
  }: {
    Unit = {
      Description = description;
      Wants = ["network-online.target"];
      After = ["network-online.target"];
      StartLimitIntervalSec = 600;
      StartLimitBurst = 5;
    };
    Service = {
      ExecStart = "${pkgs.openssh}/bin/ssh -NT -o BatchMode=yes -o IdentityAgent=none -o ExitOnForwardFailure=yes -o ConnectTimeout=10 -o ServerAliveInterval=30 -o ServerAliveCountMax=3 ${direction} localhost:${toString port}:localhost:${toString port} sun";
      Restart = "on-failure";
      RestartSec = 60;
    };
    Install.WantedBy = ["default.target"];
  };
in {
  imports = [./hardware-configuration.nix ./rag-inbox.nix ./plane.nix];

  users.groups.i2c.members = [user]; # ddcutil, see hardware.i2c below
  users.users.${user}.openssh.authorizedKeys.keys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIC1qMj3QQYsUCzTaEzOembl/EC9uk4s9e5wWaiRUklau ha@cairns.pro"
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMtxf6vcdvDoSx1IUtboLcK+EACy5H2E90apGqdHAyDe mattrcairns@gmail.com"
  ];

  home-manager.users.${user} = {
    systemd.user.services = {
      pi-ninfer-sun = piSunForward {
        description = "Forward framework NInfer Qwen4 to Pi on sun over SSH";
        port = 11439;
      };
      pi-ollama-sun = piSunForward {
        description = "Forward markv NInfer to Pi on sun over SSH";
        port = 11435;
      };
      pi-strata-sun = piSunForward {
        description = "Forward RustingStrata on sun to Pi on framework over SSH";
        port = 11440;
        direction = "-L";
      };

      # Start-limit-hit forwards stay failed until the failure count is
      # reset; revive only the failed ones so healthy forwards are untouched.
      pi-sun-retry = {
        Unit = {
          Description = "Retry failed pi-*-sun SSH forwards";
          Wants = ["network-online.target"];
          After = ["network-online.target"];
        };
        Service = {
          Type = "oneshot";
          script = ''
            for unit in pi-ninfer-sun.service pi-ollama-sun.service pi-strata-sun.service; do
              if ${pkgs.systemd}/bin/systemctl --user is-failed --quiet "$unit"; then
                ${pkgs.systemd}/bin/systemctl --user reset-failed "$unit"
                ${pkgs.systemd}/bin/systemctl --user start --no-block "$unit" || true
              fi
            done
          '';
        };
      };
    };

    systemd.user.timers.pi-sun-retry = {
      Unit.Description = "Retry failed pi-*-sun SSH forwards";
      Timer = {
        OnBootSec = "10min";
        OnUnitActiveSec = "10min";
        Persistent = true;
      };
      Install.WantedBy = ["timers.target"];
    };

    # Keyboard backlight off after a minute idle (added to the shared listeners).
    services.hypridle.settings.listener = let
      kbdBacklight = "${pkgs.brightnessctl}/bin/brightnessctl -d framework_laptop::kbd_backlight";
    in [
      {
        timeout = 60;
        on-timeout = "${kbdBacklight} -s set 0";
        on-resume = "${kbdBacklight} -r";
      }
    ];

    wayland.windowManager.hyprland.settings.bind = [
      {_args = ["SUPER + M" (lib.generators.mkLuaInline ''hl.dsp.exec_cmd("${monitorToggle}")'')];}
    ];

    programs.opencode.settings = {
      model = "markv/qwen3.8:27b-abliterated-64k";

      providers.markv = {
        name = "NInfer (markv)";
        package = "@opencode/ai/providers/openai-compatible";
        settings.baseURL = "http://127.0.0.1:11435/v1";
        models."qwen3.8:27b-abliterated-64k" = {
          name = "Qwen 3.8 27B Abliterated 64K (markv)";
          capabilities.tools = true;
          limit = {
            context = 65536;
            output = 8192;
          };
        };
      };
    };
  };

  boot.kernelModules = lib.mkForce ["kvm-amd"];

  # Kernel parameters for better AMD graphics suspend/resume
  boot.kernelParams = [
    "amdgpu.dc=1" # Enable Display Core for better display handling
    "amdgpu.gpu_recovery=1" # Enable GPU recovery on hang
  ];

  networking = {
    hostName = "framework";
    networkmanager.wifi.powersave = true;
    # Only nas may reach the forwarded markv port (Ollama has no auth of its own).
    # Match nas's MAC too: on other networks 192.168.1.10 can be anyone.
    firewall.extraCommands = ''
      iptables -A nixos-fw -p tcp -s 192.168.1.10 -m mac --mac-source 70:85:c2:6c:b0:b0 --dport 11435 -j ACCEPT
    '';
  };

  hardware = {
    graphics.enable = true;
    # Bluetooth UI is provided by Noctalia.
    bluetooth.enable = true;
    xpadneo.enable = true;
  };

  services = {
    # Configure keymap in X11
    xserver.xkb.layout = "us";

    ollama = {
      enable = true;
      package = pkgs.ollama;
      environmentVariables.OLLAMA_CONTEXT_LENGTH = "65536";
      loadModels = ["qwen3:8b"];
    };

    # Enable touchpad support
    libinput.enable = true;
    # Firmware updates
    fwupd = {
      enable = true;
      extraRemotes = ["lvfs-testing"];
    };

    ## Power Management ##
    upower.enable = true;
    power-profiles-daemon.enable = true;
    udev.extraRules = ''
      SUBSYSTEM=="power_supply", KERNEL=="ACAD", ACTION=="change", RUN+="${pkgs.systemd}/bin/systemctl --no-block restart ppd-auto.service"
    '';

    logind.settings.Login = {
      HandlePowerKey = "ignore";
      HandleLidSwitch = "suspend";
      # Docked: Hyprland turns the laptop panel off instead (see lid bindl).
      HandleLidSwitchDocked = "ignore";
      HandleLidSwitchExternalPower = "suspend";
    };
  };

  environment.systemPackages = [
    pkgs.fw-ectool
    pkgs.brightnessctl
    pkgs.ddcutil
    pkgs.deploy-rs
  ];

  # DDC/CI control of the external monitor (ASUS PA278CV), e.g. switching its
  # input between this laptop (DisplayPort via dock) and the desktop (HDMI).
  hardware.i2c.enable = true;

  # Shares on nas (Unraid). rag is the Docling RAG tree (inbox/ archive/
  # rag-markdown/); the share must have NFS export enabled on nas.
  fileSystems = lib.genAttrs' ["appdata" "Media" "Photos" "rag" "backup"] (share:
    lib.nameValuePair "/mnt/${share}" {
      device = "192.168.1.10:/mnt/user/${share}";
      fsType = "nfs";
      options = ["rw" "x-systemd.automount" "noauto"];
    });

  # power-saver on battery, balanced on AC. Acts only when the AC state changed,
  # so a manually chosen profile lasts until the next plug or unplug.
  systemd.services.ppd-auto = {
    description = "Select power profile from AC state";
    after = ["power-profiles-daemon.service"];
    wants = ["power-profiles-daemon.service"];
    wantedBy = ["graphical.target"]; # PPD itself starts after multi-user.target
    startLimitIntervalSec = 0; # AC events can arrive in bursts
    serviceConfig = {
      Type = "oneshot";
      RuntimeDirectory = "ppd-auto";
      RuntimeDirectoryPreserve = true;
    };
    script = ''
      state=/run/ppd-auto/online
      online=$(cat /sys/class/power_supply/ACAD/online)
      [ "$online" = "$(cat "$state" 2>/dev/null || true)" ] && exit 0
      if [ "$online" = 1 ]; then profile=balanced; else profile=power-saver; fi
      ${pkgs.power-profiles-daemon}/bin/powerprofilesctl set "$profile"
      echo "$online" > "$state"
    '';
  };

  # Clean the store only on AC. Daily, because a run skipped on battery is not
  # retried until the next scheduled one.
  systemd.services.nh-clean.unitConfig.ConditionACPower = true;
  programs.nh.clean.dates = lib.mkForce "daily";

  # Relay markv's NInfer (reachable here over Tailscale) to the LAN so
  # paperless-ngx on nas (192.168.1.10) can use it as an AI backend.
  # Port 11435 (not 11434) because this laptop's own local Ollama already
  # owns 11434.
  systemd.services.ollama-forward-markv = {
    description = "Forward markv's NInfer to LAN for paperless-ngx";
    after = ["network-online.target" "tailscaled.service"];
    wants = ["network-online.target"];
    wantedBy = ["multi-user.target"];
    serviceConfig = {
      ExecStart = ''
        ${pkgs.openssh}/bin/ssh -N \
          -o ExitOnForwardFailure=yes \
          -o ServerAliveInterval=30 -o ServerAliveCountMax=3 \
          -o StrictHostKeyChecking=accept-new \
          -i /home/${user}/.ssh/matthew_openoceanrobotics_com \
          -L 0.0.0.0:11435:localhost:11434 matthew@100.77.5.87
      '';
      User = user;
      Restart = "always";
      RestartSec = 5;
    };
  };

  powerManagement.resumeCommands = ''
    ${pkgs.util-linux}/bin/rfkill unblock wlan
  '';

  virtualisation.libvirtd.enable = true;
  virtualisation.waydroid.enable = true;

  system.stateVersion = "22.11";
}

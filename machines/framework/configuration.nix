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

  # The desktop "sun" is only reachable over the dock ethernet link, so while
  # the laptop is undocked ssh fails instantly and Restart=always fail-loops,
  # flooding the journal (~10k failures/day). Wait for the desktop to answer
  # before opening the tunnel instead.
  strataTunnel = pkgs.writeShellScript "strata-tunnel" ''
    target=10.42.0.232
    until ${pkgs.iputils}/bin/ping -c 1 -W 2 "$target" >/dev/null 2>&1; do
      sleep 30
    done
    exec ${pkgs.openssh}/bin/ssh -N \
      -o ExitOnForwardFailure=yes \
      -o ServerAliveInterval=30 -o ServerAliveCountMax=3 \
      -o IdentitiesOnly=yes -i /home/${user}/.ssh/id_ed25519 \
      -L 127.0.0.1:18080:127.0.0.1:8080 ${user}@"$target"
  '';
in {
  imports = [./hardware-configuration.nix ./rag-inbox.nix ./plane.nix];

  users.groups.i2c.members = [user]; # ddcutil, see hardware.i2c below
  users.users.${user}.openssh.authorizedKeys.keys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIC1qMj3QQYsUCzTaEzOembl/EC9uk4s9e5wWaiRUklau ha@cairns.pro"
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMtxf6vcdvDoSx1IUtboLcK+EACy5H2E90apGqdHAyDe mattrcairns@gmail.com"
  ];

  home-manager.users.${user} = {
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

    home.packages = [
      (pkgs.writeShellScriptBin "claude-strata" ''
        exec env \
          ANTHROPIC_BASE_URL="http://127.0.0.1:18080" \
          ANTHROPIC_AUTH_TOKEN="strata-local" \
          ANTHROPIC_MODEL="claude-sonnet-4-5" \
          ANTHROPIC_DEFAULT_OPUS_MODEL="claude-sonnet-4-5" \
          ANTHROPIC_DEFAULT_SONNET_MODEL="claude-sonnet-4-5" \
          ANTHROPIC_DEFAULT_HAIKU_MODEL="claude-sonnet-4-5" \
          CLAUDE_CODE_EFFORT_LEVEL="low" \
          claude "$@"
      '')
    ];

    systemd.user.services.strata-tunnel = {
      Unit = {
        Description = "SSH tunnel to Strata on the desktop";
        After = ["network-online.target"];
        Wants = ["network-online.target"];
      };
      Service = {
        ExecStart = "${strataTunnel}";
        Restart = "always";
        RestartSec = 5;
      };
      Install.WantedBy = ["default.target"];
    };
  };

  # Kernel parameters for better AMD graphics suspend/resume
  boot.kernelParams = [
    "amdgpu.dc=1" # Enable Display Core for better display handling
    "amdgpu.gpu_recovery=1" # Enable GPU recovery on hang
  ];

  networking = {
    hostName = "framework";
    # Only nas may reach the forwarded Ollama port (Ollama has no auth of its own).
    # Match nas's MAC too: on other networks 192.168.1.10 can be anyone.
    firewall.extraCommands = ''
      iptables -A nixos-fw -p tcp -s 192.168.1.10 -m mac --mac-source 70:85:c2:6c:b0:b0 --dport 11435 -j ACCEPT
      iptables -A nixos-fw -p tcp -s 192.168.1.10 -m mac --mac-source 70:85:c2:6c:b0:b0 --dport 11436 -j ACCEPT
    '';
    networkmanager = {
      wifi.powersave = false;
      # Management link to the desktop on the dock ethernet, so `ssh sun`
      # (10.42.0.232) and the Strata tunnel work. No forwarding: the headless
      # "laptop" host is the desktop's internet gateway.
      ensureProfiles.profiles.dock-desktop = {
        connection = {
          id = "dock-desktop";
          type = "ethernet";
          interface-name = "enp195s0f3u1u1";
        };
        ipv4 = {
          method = "manual";
          address1 = "10.42.0.1/24";
          never-default = "true";
        };
        ipv6.method = "ignore";
      };
    };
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

  # Relay the desktop's Ollama (GPU box on the dock link, 10.42.0.0/24, which only
  # exists on this laptop) to the LAN so Frigate/Home Assistant on nas can use it.
  # 10.42.0.232 is the address pinned by the dnsmasq reservation above.
  # Port 11436: 11434 is this laptop's own Ollama, 11435 is the markv relay.
  systemd.sockets.ollama-forward-desktop = {
    description = "LAN socket for the desktop's Ollama";
    wantedBy = ["sockets.target"];
    listenStreams = ["0.0.0.0:11436"];
  };
  systemd.services.ollama-forward-desktop = {
    description = "Forward the desktop's Ollama to LAN for Frigate/Home Assistant";
    serviceConfig = {
      ExecStart = "${pkgs.systemd}/lib/systemd/systemd-socket-proxyd 10.42.0.232:11434";
      DynamicUser = true;
      PrivateTmp = true;
    };
  };

  powerManagement.resumeCommands = ''
    ${pkgs.util-linux}/bin/rfkill unblock wlan
  '';

  virtualisation.libvirtd.enable = true;
  virtualisation.waydroid.enable = true;

  system.stateVersion = "22.11";
}

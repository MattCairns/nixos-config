{
  lib,
  pkgs,
  config,
  user,
  ...
}: let
  rustingstrata = pkgs.callPackage ./rustingstrata.nix {};
  modelDir = "/home/${user}/models/Qwen4-35B-A3B-UD-Q3_K_XL";
  qwen4Model = "${modelDir}/Qwen4-35B-A3B-UD-Q3_K_XL-00001-of-00002.gguf";
  qwen4AbliteratedLora = "${modelDir}/Qwen4-35B-A3B-abliterated-P3-LoRA-r2-F16.gguf";
  rustingstrataRouter = pkgs.writeText "rustingstrata-router.ini" ''
    gpu = true
    addr = 127.0.0.1:11440
    ctx = 131072
    kv = q4
    chunk = 2048
    mtp = 2
    spec-type = suffix
    pin = true
    cache-ram = 2048
    presence-penalty = 1.5
    dry-multiplier = 0.8
    auto-unload = 600

    [qwen4-35b-a3b]
    model = ${qwen4Model}

    [qwen4-35b-a3b-abliterated]
    model = ${qwen4Model}
    lora = ${qwen4AbliteratedLora}
  '';
in {
  imports = [
    ./initrd-ssh.nix
    (import ../../config/disko.nix {
      inherit lib;
      disk = "/dev/disk/by-id/nvme-KINGSTON_SA2000M81000G_50026B7282469435";
      swapSize = "32G";
    })
  ];

  networking.hostName = "desktop";

  # Static home-LAN address (outside the router's DHCP pool) behind the laptop's
  # dock port. The laptop proxy-ARPs 192.168.1.30 and the gateway on its wifi, so
  # the desktop sits directly on 192.168.1.0/24. 10.42.0.232 stays as a static
  # management address on the laptop's dock link (10.42.0.1/24, no NAT/DHCP).
  networking.networkmanager.ensureProfiles.profiles.dock-lan = {
    connection = {
      id = "dock-lan";
      type = "ethernet";
      interface-name = "enp34s0";
      autoconnect-priority = "100";
    };
    ipv4 = {
      method = "manual";
      address1 = "192.168.1.30/24,192.168.1.1";
      address2 = "10.42.0.232/24";
      dns = "192.168.1.1;";
    };
    ipv6.method = "auto";
  };
  networking.firewall.interfaces.enp34s0 = {
    allowedTCPPorts = [
      8080
      # Sunshine: HTTPS, HTTP, web UI, RTSP
      47984
      47989
      47990
      48010
    ];
    # Sunshine: video, control, audio, mic
    allowedUDPPorts = [47998 47999 48000 48002 48010];
  };

  # Media share on nas (Unraid), as on the laptop (Games is /mnt/Media/Games).
  # Mount the whole export: NFS mounts of an Unraid share subdirectory go stale.
  fileSystems."/mnt/Media" = {
    device = "192.168.1.10:/mnt/user/Media";
    fsType = "nfs";
    options = [
      "rw"
      "x-systemd.automount"
      "noauto"
    ];
  };

  # Sunshine needs a live graphical session to capture, so log in automatically
  # (the disk is LUKS-encrypted) and force a virtual display since none is plugged in.
  services.displayManager.autoLogin = {
    enable = true;
    inherit user;
  };
  boot.kernelParams = [
    "video=HDMI-A-1:1920x1080@60e"
    # Prevent 1st-gen Ryzen 7 1700 C6 idle freezes.
    "processor.max_cstate=1"
    "rcu_nocbs=0-15"
  ];
  services.sunshine = {
    enable = true;
    autoStart = true;
    # wlroots capture avoids the KMS/portal probes that hang on a forced connector,
    # so CAP_SYS_ADMIN isn't needed (and it blocks NVENC's CUDA init).
    capSysAdmin = false;
    settings = {
      capture = "wlr";
      encoder = "nvenc";
      # Web UI is reached over the LAN, which Sunshine otherwise rejects as cross-origin.
      csrf_allowed_origins = "https://10.42.0.232:47990,https://desktop:47990,https://desktop.local:47990";
    };
  };
  # Let Sunshine dlopen libcuda/libnvidia-encode from the NixOS driver path.
  systemd.user.services.sunshine.environment.LD_LIBRARY_PATH = "/run/opengl-driver/lib";

  # Strata source setup on NixOS uses uv-managed Python.
  environment.systemPackages = [
    rustingstrata
    pkgs.uv
    pkgs.wineWow64Packages.full
    pkgs.vkd3d
  ];

  # Local OpenAI-compatible router for Qwen4-35B-A3B (standard + abliterated LoRA).
  # Listens on localhost:11440; framework reaches it via SSH forward (pi-strata-sun).
  systemd.services.rustingstrata = {
    description = "RustingStrata local LLM router (Qwen4-35B-A3B)";
    after = ["network-online.target"];
    wantedBy = ["multi-user.target"];
    environment = {
      HOME = "/home/${user}";
      STRATA_NO_UPDATE_CHECK = "1";
    };
    serviceConfig = {
      User = user;
      ExecStart = "${rustingstrata}/bin/rustingstrata serve --router ${rustingstrataRouter}";
      Restart = "on-failure";
      RestartSec = 5;
    };
  };

  # Fill in after running nixos-generate-config on the hardware, or set manually.
  # Common NVMe modules: ["nvme" "xhci_pci" "ahci" "usb_storage" "sd_mod" "usbhid"]
  boot = {
    initrd.availableKernelModules = [];
    kernelModules = [];
    # Tenda U11 Pro USB Wi-Fi dongle.
    extraModulePackages = [(config.boot.kernelPackages.callPackage ./aic8800d80.nix {})];
  };

  # The dongle starts as a fake driver disk (a69c:5725); ejecting it switches it
  # to Wi-Fi mode (a69c:8d80). eject reports failure even when this works.
  # Disable USB autosuspend for the AIC 8800D80 Wi-Fi dongle (2604:0020).
  services.udev.extraRules = ''
    ACTION=="add", SUBSYSTEM=="block", ENV{DEVTYPE}=="disk", KERNEL=="sd*", ATTRS{idVendor}=="a69c", ATTRS{idProduct}=="5725", RUN+="${pkgs.util-linux}/bin/eject /dev/%k"
    ACTION=="add", SUBSYSTEM=="usb", ATTR{idVendor}=="2604", ATTR{idProduct}=="0020", ATTR{power/control}="on"
  '';

  # Windows lives on its own ESP on the SanDisk SATA SSD (sda1), which systemd-boot
  # can't auto-detect. The EDK2 shell is needed to find that ESP's device handle;
  # once known, add boot.loader.systemd-boot.windows."11".efiDeviceHandle.
  boot.loader.systemd-boot.edk2-uefi-shell.enable = true;

  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";

  # NVIDIA drivers
  hardware.graphics.enable = true;
  hardware.nvidia = {
    modesetting.enable = true;
    open = true;
    nvidiaSettings = true;
    package = config.boot.kernelPackages.nvidiaPackages.stable;
  };
  services.xserver.videoDrivers = ["nvidia"];

  # Prebuilt CUDA packages (Hydra doesn't build unfree CUDA; see wiki.nixos.org/wiki/CUDA).
  nix.settings = {
    extra-substituters = ["https://cache.flox.dev" "https://cache.nixos-cuda.org"];
    extra-trusted-public-keys = [
      "flox-cache-public-1:7F4OyH7ZCnFhcze3fJdfyXYLQw/aV7GEed86nQ7IsOs="
      "cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M="
    ];
  };

  # Ollama (CUDA-accelerated, LAN-accessible)
  services.ollama = {
    enable = true;
    package = pkgs.ollama-cuda;
    environmentVariables = {
      OLLAMA_CONTEXT_LENGTH = "32768";
      OLLAMA_FLASH_ATTENTION = "1";
      OLLAMA_KEEP_ALIVE = "-1";
      OLLAMA_KV_CACHE_TYPE = "q4_0";
      OLLAMA_MAX_LOADED_MODELS = "1";
      OLLAMA_NUM_PARALLEL = "1";
    };
    host = "0.0.0.0";
    openFirewall = true;
    loadModels = [
      # Only fetch the models used by Frigate and Home Assistant.
      "qwen3-vl:4b-instruct"
    ];
  };

  system.stateVersion = "25.05";
}

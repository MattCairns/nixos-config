{
  lib,
  pkgs,
  user,
  ...
}: let
  # "sun", the desktop on the hub link. Its address on the home LAN.
  sun = "192.168.1.30";
  forwardRules = ["-s ${sun}" "-d ${sun}"];
in {
  imports = [./hardware-configuration.nix];

  # Barebones headless ThinkPad whose only job is to be the wifi gateway for
  # "sun" (see the proxy-ARP notes below) and to be reachable over ssh. Persisted
  # state (wifi profiles, ssh host keys, tailscale) comes from
  # config/optin-persistence.nix, wired up in machines/default.nix.

  networking.hostName = "laptop";

  time.timeZone = "America/Vancouver";
  i18n.defaultLocale = "en_CA.UTF-8";

  boot = {
    loader = {
      timeout = 1;
      efi.canTouchEfiVariables = true;
      systemd-boot.enable = true;
    };
    # Root is only visible after LUKS unlock; don't drop to emergency mode
    # if the password takes longer than the default 90s device timeout.
    initrd.systemd.settings.Manager.DefaultDeviceTimeoutSec = "infinity";
  };

  # iwlwifi firmware.
  hardware.enableRedistributableFirmware = true;

  # The swap partition is enough; "/" is rolled back every boot, so the
  # swapfile from hardware-configuration.nix would be recreated (16 GiB of
  # writes) on every boot.
  swapDevices = lib.mkForce [{device = "/dev/disk/by-uuid/a4f29f40-6386-4755-9958-745dceb2f7af";}];

  # Keep routing with the lid closed, and never suspend a router.
  services.logind.settings.Login = {
    HandleLidSwitch = "ignore";
    HandleLidSwitchExternalPower = "ignore";
    HandleLidSwitchDocked = "ignore";
  };

  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
    };
  };
  # /etc/ssh is bind-mounted from /persist. Without this ordering a live
  # switch can start sshd-keygen before the mount and mint throwaway host keys.
  systemd.services.sshd-keygen.unitConfig.RequiresMountsFor = ["/etc/ssh"];
  services.tailscale.enable = true;

  users.users.${user} = {
    isNormalUser = true;
    description = "Matthew Cairns";
    extraGroups = ["wheel" "networkmanager"];
    hashedPasswordFile = "/persist/passwords/${user}";
    # Same keys as the framework laptop.
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIC1qMj3QQYsUCzTaEzOembl/EC9uk4s9e5wWaiRUklau ha@cairns.pro"
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMtxf6vcdvDoSx1IUtboLcK+EACy5H2E90apGqdHAyDe mattrcairns@gmail.com"
    ];
  };
  users.users.root.hashedPasswordFile = "/persist/passwords/root";

  # Deploy from the framework: `nixos-rebuild --flake .#laptop --target-host
  # laptop --use-remote-sudo`. Same rules as config/base.nix.
  nix.settings = {
    experimental-features = ["nix-command" "flakes"];
    trusted-users = ["root" user];
  };
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 14d";
  };
  security.sudo.extraRules = [
    {
      commands = [
        {
          command = "/run/current-system/sw/bin/nixos-rebuild";
          options = ["NOPASSWD"];
        }
      ];
      users = [user];
    }
  ];

  environment.systemPackages = with pkgs; [git vim tcpdump];

  networking = {
    # NetworkManager owns the interfaces; wifi is managed by NM (the home
    # network profile is persisted in /persist/etc/NetworkManager), and the
    # dock-hub profile below takes the ethernet side.
    useDHCP = lib.mkForce false;
    networkmanager.enable = true;
    networkmanager.wifi.powersave = false;

    # Forward only sun's traffic: the hub may meet untrusted devices, and the
    # FORWARD policy is ACCEPT, so everything else is dropped explicitly.
    # Rules are guarded with -C so reloading the firewall doesn't duplicate them.
    firewall.extraCommands = ''
      ${lib.concatMapStringsSep "\n" (rule: "iptables -C FORWARD ${rule} -j ACCEPT 2>/dev/null || iptables -I FORWARD ${rule} -j ACCEPT") forwardRules}
      iptables -C FORWARD -j DROP 2>/dev/null || iptables -A FORWARD -j DROP
    '';
    firewall.extraStopCommands = ''
      ${lib.concatMapStringsSep "\n" (rule: "iptables -D FORWARD ${rule} -j ACCEPT 2>/dev/null || true") forwardRules}
      iptables -D FORWARD -j DROP 2>/dev/null || true
    '';

    networkmanager.ensureProfiles.profiles."dock-hub" = {
      connection = {
        id = "dock-hub";
        type = "ethernet";
        # No interface-name: matches whichever ethernet adapter is plugged
        # into the hub.
      };
      ipv4 = {
        method = "manual";
        address1 = "10.42.0.1/24";
        route1 = "${sun}/32";
        never-default = "true";
      };
      ipv6.method = "ignore";
    };
  };

  # Hub-link gateway role, mirroring machines/framework: when this laptop is
  # plugged into the hub with the desktop ("sun"), it provides the desktop
  # internet by proxy-ARP instead of NAT. The desktop keeps its static
  # ${sun}/24 with gateway 192.168.1.1; this laptop answers ARP for
  # 192.168.1.1 on the hub link (and for ${sun} on the wifi side) and
  # routes between wifi and the hub. Upstream is this laptop's wifi.
  #
  # Caveat: only ONE laptop should play this role at a time. If framework and
  # this machine are both on wifi proxy-ARPing ${sun} (or both on the
  # hub link with 10.42.0.1), ARP conflicts break the desktop's connectivity.
  boot.kernel.sysctl = {
    "net.ipv4.ip_forward" = 1;
    "net.ipv4.conf.all.proxy_arp" = 1;
    # Never route via an interface with no carrier. A stale persisted NM
    # profile (an old "br-lan" bridge holding 192.168.1.152 with a lower
    # metric than wifi) otherwise captures the default route and kills all
    # traffic, because the kernel still uses "linkdown" routes by default.
    "net.ipv4.conf.all.ignore_routes_with_linkdown" = 1;
  };

  system.stateVersion = "22.11";
}

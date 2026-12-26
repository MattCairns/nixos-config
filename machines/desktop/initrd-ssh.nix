{
  config,
  lib,
  ...
}: {
  # Make the wired link available before the encrypted root is unlocked.
  boot.initrd.availableKernelModules = ["r8169"];
  boot.initrd.network = {
    enable = true;
    ssh = {
      enable = true;
      port = 2222;
      hostKeys = ["/persist/secrets/initrd/ssh_host_ed25519_key"];
      authorizedKeys = [
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMtxf6vcdvDoSx1IUtboLcK+EACy5H2E90apGqdHAyDe mattrcairns@gmail.com"
      ];
    };
  };
  # The systemd initrd ignores the scripted-initrd network options, so
  # configure the wired link with networkd explicitly.
  boot.initrd.systemd.network.networks."10-lan" = {
    matchConfig.Name = "enp34s0";
    # Static: the laptop behind the dock port no longer runs DHCP.
    address = ["192.168.1.30/24" "10.42.0.232/24"];
    gateway = ["192.168.1.1"];
    dns = ["192.168.1.1"];
  };
  # Present systemd's pending LUKS prompt immediately after SSH login.
  boot.initrd.systemd.users.root.shell =
    lib.getExe' config.boot.initrd.systemd.package "systemd-tty-ask-password-agent";
}

# Shared by every host.
{user, ...}: {
  imports = [./optin-persistence.nix];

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

  time.timeZone = "America/Vancouver";
  i18n.defaultLocale = "en_CA.UTF-8";

  nix.settings = {
    experimental-features = ["nix-command" "flakes"];
    trusted-users = ["root" user];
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

  hardware.enableRedistributableFirmware = true;

  users.users = {
    ${user} = {
      isNormalUser = true;
      description = "Matthew Cairns";
      extraGroups = ["wheel" "networkmanager"];
      hashedPasswordFile = "/persist/passwords/${user}";
    };
    root.hashedPasswordFile = "/persist/passwords/root";
  };
}

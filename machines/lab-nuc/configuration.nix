{
  lib,
  user,
  ...
}: {
  imports = [
    ../../config/headless.nix
    (import ../../config/disko.nix {
      inherit lib;
      disk = "/dev/disk/by-id/nvme-Samsung_SSD_970_EVO_1TB_S467NX0MA15224H";
      swapSize = "16G";
      luks = false;
    })
    ./hardware-configuration.nix
  ];

  # Headless Intel NUC (NUC8i7HNK, was Ubuntu "milton") for the labgrid
  # computers. Self-contained so it can move to its own flake later: keep the
  # same disko layout, /persist and stateVersion, and it switches over in place.
  # Deploy: `nixos-rebuild switch --flake .#lab-nuc --target-host lab-nuc --sudo --ask-sudo-password`.

  networking.hostName = "lab-nuc";

  # Work key, on top of the keys from config/headless.nix.
  users.users.${user}.openssh.authorizedKeys.keys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIEGuT3FVq5PaHmAzeJ7k1s+oO56/NMAhYz7y6yaJBK83 matthew@openoceanrobotics.com"
  ];

  # Shared account for the engineers using the lab. Log in by key; sudo asks
  # for the eng password (hash in /persist/passwords/eng, like matthew's).
  users.users.eng = {
    isNormalUser = true;
    description = "Shared lab engineer account";
    extraGroups = ["wheel" "dialout"]; # dialout: USB serial consoles
    hashedPasswordFile = "/persist/passwords/eng";
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIEGuT3FVq5PaHmAzeJ7k1s+oO56/NMAhYz7y6yaJBK83 matthew@openoceanrobotics.com"
    ];
  };

  system.stateVersion = "26.11";
}

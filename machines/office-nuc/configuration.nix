{
  lib,
  pkgs,
  inputs,
  user,
  ...
}: {
  imports = [
    inputs.disko.nixosModules.disko
    (import ../../config/disko.nix {
      inherit lib;
      disk = "/dev/disk/by-id/nvme-Samsung_SSD_970_EVO_1TB_S5H9NC0M910873R";
      swapSize = "16G";
      # Headless: boot without a passphrase.
      luks = false;
    })
    ./hardware-configuration.nix
  ];

  # Headless Intel NUC (NUC8i7HNK) in the office, installed with nixos-anywhere.
  # Boot, users, nix and persisted state come from config/core.nix.

  networking.hostName = "office-nuc";
  my.persistence.rootDevice = "/dev/disk/by-partlabel/disk-main-root";

  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
    };
  };
  services.tailscale.enable = true;

  # No root password: lock the account and use sudo as ${user} instead.
  # core.nix sets root.hashedPasswordFile, which outranks hashedPassword.
  users.users.root = {
    hashedPasswordFile = lib.mkForce null;
    hashedPassword = "!";
  };

  # Same keys as the framework laptop.
  users.users.${user}.openssh.authorizedKeys.keys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIC1qMj3QQYsUCzTaEzOembl/EC9uk4s9e5wWaiRUklau ha@cairns.pro"
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMtxf6vcdvDoSx1IUtboLcK+EACy5H2E90apGqdHAyDe mattrcairns@gmail.com"
  ];

  # Deploy from the framework: `nixos-rebuild switch --flake .#office-nuc
  # --target-host office-nuc --sudo`.
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 14d";
  };
  environment.systemPackages = with pkgs; [git vim];

  system.stateVersion = "26.11";
}

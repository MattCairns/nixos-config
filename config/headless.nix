# Shared by headless hosts installed with nixos-anywhere (office-nuc, lab-nuc):
# unencrypted disko layout, key-only sshd, tailscale, no root password.
# Import alongside config/disko.nix with `luks = false`.
{
  lib,
  pkgs,
  inputs,
  user,
  ...
}: {
  imports = [inputs.disko.nixosModules.disko];

  # Partition label from config/disko.nix with luks = false.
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

  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 14d";
  };
  environment.systemPackages = with pkgs; [git vim];
}

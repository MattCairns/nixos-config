{
  lib,
  pkgs,
  ...
}: {
  imports = [
    ../../config/headless.nix
    (import ../../config/disko.nix {
      inherit lib;
      disk = "/dev/disk/by-id/nvme-Samsung_SSD_970_EVO_1TB_S5H9NC0M910873R";
      swapSize = "16G";
      luks = false;
    })
    ./hardware-configuration.nix
  ];

  # Headless Intel NUC (NUC8i7HNK) in the office, installed with nixos-anywhere.
  # Deploy: `nixos-rebuild switch --flake .#office-nuc --target-host nuc --sudo --ask-sudo-password`.

  networking.hostName = "office-nuc";

  environment.systemPackages = [pkgs.android-tools];

  # Let adb open the Samsung phone over SSH. uaccess applies to seat logins only.
  services.udev.extraRules = ''
    SUBSYSTEM=="usb", ATTR{idVendor}=="04e8", MODE="0660", GROUP="users"
  '';

  system.stateVersion = "26.11";
}

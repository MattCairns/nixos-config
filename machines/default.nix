{
  inputs,
  user,
}: let
  # Every host gets config/core.nix; workstations add config/workstation.nix
  # (desktop stack, sops, Home Manager).
  mkHost = modules:
    inputs.nixpkgs.lib.nixosSystem {
      specialArgs = {inherit inputs user;};
      modules = [../config/core.nix] ++ modules;
    };
in {
  framework = mkHost [
    ../config/workstation.nix
    ./framework/configuration.nix
    inputs.nixos-hardware.nixosModules.framework-13-7040-amd
  ];
  desktop = mkHost [../config/workstation.nix ./desktop/configuration.nix];
  # Barebones headless router (ThinkPad): core only, no desktop or Home Manager.
  laptop = mkHost [./laptop/configuration.nix];
  # Headless office NUC: core only, unencrypted disk, installed with nixos-anywhere.
  office-nuc = mkHost [./office-nuc/configuration.nix];
  # Headless NUC for the labgrid computers; same setup as office-nuc.
  lab-nuc = mkHost [./lab-nuc/configuration.nix];
}

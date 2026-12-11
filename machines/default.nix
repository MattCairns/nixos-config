{
  inputs,
  nixpkgs,
  home-manager,
  user,
  ...
}: let
  commonModules = [
    ../config/base.nix
    ../config/users.nix
    ../config/optin-persistence.nix
    inputs.disko.nixosModules.disko
    inputs.sops-nix.nixosModules.sops
    inputs.hyprwhspr.nixosModules.default
    home-manager.nixosModules.home-manager
    {
      home-manager = {
        useGlobalPkgs = true;
        useUserPackages = true;
        backupFileExtension = "backup";
        overwriteBackup = true;
        extraSpecialArgs = {inherit inputs user;};
        sharedModules = [
          inputs.nixvim.homeModules.nixvim
          inputs.sops-nix.homeManagerModules.sops
          inputs.noctalia.homeModules.default
          inputs.cargo-warp.homeManagerModules.default
        ];
        users.${user}.imports = [../config/home.nix];
      };
    }
  ];

  mkHost = modules:
    nixpkgs.lib.nixosSystem {
      specialArgs = {inherit inputs user;};
      modules = commonModules ++ modules;
    };
in {
  framework = mkHost [
    ./framework/configuration.nix
    inputs.nixos-hardware.nixosModules.framework-13-7040-amd
  ];
  desktop = mkHost [./desktop/configuration.nix];
  # Barebones router host (ThinkPad): no desktop stack, no Home Manager. It
  # keeps the opt-in persistence layout it was installed with, so wifi
  # profiles, ssh host keys and tailscale state survive the root rollback.
  laptop = nixpkgs.lib.nixosSystem {
    specialArgs = {inherit inputs user;};
    modules = [
      ../config/optin-persistence.nix
      ./laptop/configuration.nix
    ];
  };
}

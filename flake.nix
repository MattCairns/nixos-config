{
  description = "Matthews System Flake";

  inputs = {
    nixpkgs.url = "nixpkgs/nixos-unstable";
    home-manager = {
      url = "github:nix-community/home-manager/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    impermanence.url = "github:nix-community/impermanence";
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nixos-hardware.url = "github:NixOS/nixos-hardware/master";
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nixvim = {
      url = "github:nix-community/nixvim";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    noctalia = {
      url = "github:noctalia-dev/noctalia-shell";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    cargo-warp = {
      url = "github:MattCairns/cargo-warp";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    codex = {
      url = "github:sadjow/codex-cli-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    rex = {
      url = "https://pkgs.superlogical.com/rex/nix/stable.tar.gz";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    claude-desktop = {
      url = "github:aaddrick/claude-desktop-debian";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Not following our nixpkgs, so its packages hit cache.numtide.com.
    llm-agents.url = "github:numtide/llm-agents.nix";
    # Not following our nixpkgs: its Python overrides (pinned wheels) target its own nixos-26.05.
    hyprwhspr.url = "github:goodroot/hyprwhspr";
  };

  outputs = inputs @ {nixpkgs, ...}: let
    pkgs = nixpkgs.legacyPackages.x86_64-linux;
  in {
    # `nix run .#install-desktop` (or plain `nix run`) runs the desktop installer.
    packages.x86_64-linux = rec {
      install-desktop = pkgs.callPackage ./machines/desktop/install.nix {};
      hypruse = pkgs.callPackage ./modules/ai/hypruse.nix {};
      default = install-desktop;
    };

    nixosConfigurations = import ./machines {
      inherit inputs;
      user = "matthew";
    };

    formatter.x86_64-linux = pkgs.alejandra;
  };
}

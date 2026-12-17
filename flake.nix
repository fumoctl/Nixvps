{
  description = "FumoNix VPS - Minimal, secure, and declarative server configuration";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    disko.url = "github:nix-community/disko";
    sops-nix.url = "github:Mic92/sops-nix";
    quadlet-nix.url = "github:mirkolenz/quadlet-nix/v1";
    bash-autosuggest = {
      url = "github:fumoctl/bash-autosuggest";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { self, nixpkgs, nixpkgs-unstable, disko, sops-nix, quadlet-nix, bash-autosuggest, ... }: {
    nixosConfigurations.vps = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        ({ config, ... }: {
          nixpkgs.overlays = [
            (final: prev: {
              unstable = import nixpkgs-unstable {
                inherit (prev.stdenv.hostPlatform) system;
                config = config.nixpkgs.config;
              };
              inherit (final.unstable) antigravity-cli;
            })
          ];
        })
        disko.nixosModules.disko
        sops-nix.nixosModules.sops
        quadlet-nix.nixosModules.default
        bash-autosuggest.nixosModules.default
        ./disk-config.nix
        ./backups.nix
        ./containers.nix
        ./configuration.nix
      ];
    };
  };
}

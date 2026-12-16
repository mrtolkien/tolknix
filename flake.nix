{
  description = "Tolki's cross-platform Nix configuration (macOS + Linux)";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    darwin.url = "github:lnl7/nix-darwin";
    darwin.inputs.nixpkgs.follows = "nixpkgs";
    home-manager.url = "github:nix-community/home-manager";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";
    # Installs Homebrew itself, which nix-darwin's homebrew module then drives
    nix-homebrew.url = "github:zhaofengli/nix-homebrew";
  };

  outputs =
    {
      self,
      nixpkgs,
      home-manager,
      darwin,
      nix-homebrew,
      ...
    }:
    let
      forAllSystems =
        f:
        nixpkgs.lib.genAttrs [ "x86_64-linux" "aarch64-darwin" ] (
          system: f nixpkgs.legacyPackages.${system}
        );

      # A macOS machine: nix-darwin with home-manager for its one user
      mkDarwin =
        {
          username,
          extraModules ? [ ],
        }:
        darwin.lib.darwinSystem {
          system = "aarch64-darwin";
          specialArgs = { inherit username; };

          modules = [
            ./darwin/configuration.nix
            home-manager.darwinModules.home-manager
            {
              home-manager = {
                useGlobalPkgs = true;
                useUserPackages = true;
                extraSpecialArgs = { inherit username; };
                users.${username} = import ./darwin/home.nix;
                backupFileExtension = ".bak";
              };
            }
          ]
          ++ extraModules;
        };
    in
    {
      # `nix fmt` formats every Nix file with the official formatter
      formatter = forAllSystems (pkgs: pkgs.nixfmt-tree);

      # `nix flake check` verifies formatting, lints, and builds the
      # configurations of this platform without applying them
      checks = forAllSystems (
        pkgs:
        {
          format = pkgs.runCommand "check-format" { nativeBuildInputs = [ pkgs.nixfmt ]; } ''
            find ${self} -name '*.nix' -exec nixfmt --check {} +
            touch $out
          '';

          lint =
            pkgs.runCommand "check-lint"
              {
                nativeBuildInputs = [
                  pkgs.statix
                  pkgs.deadnix
                ];
              }
              ''
                statix check ${self}
                deadnix --fail ${self}
                touch $out
              '';
        }
        // nixpkgs.lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
          home = self.homeConfigurations."tolki@cachyos".activationPackage;
        }
        // nixpkgs.lib.optionalAttrs pkgs.stdenv.hostPlatform.isDarwin {
          studio = self.darwinConfigurations.studio.system;
        }
      );

      # macOS configurations via nix-darwin + home-manager
      darwinConfigurations = {
        # Mac Studio, the workstation
        studio = mkDarwin {
          username = "tolki";
          extraModules = [
            nix-homebrew.darwinModules.nix-homebrew
            ./darwin/apps.nix
          ];
        };
      };

      # Linux configuration via standalone home-manager
      homeConfigurations = {
        "tolki@cachyos" = home-manager.lib.homeManagerConfiguration {
          pkgs = import nixpkgs {
            system = "x86_64-linux";
            config.allowUnfree = true;
          };
          modules = [ ./linux/home.nix ];
        };
      };
    };
}

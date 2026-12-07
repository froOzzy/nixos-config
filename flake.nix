{
  description = "NixOS Configuration";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";

    luciole.url = "github:noctalia-dev/luciole";

    home-manager = {
      url = "github:nix-community/home-manager/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    codex-isolated = {
      url = "git+https://git.medrocket.ru/public_packages/codex-isolated.git?ref=master";
      flake = false;
    };
  };

  outputs = { self, nixpkgs, home-manager, codex-isolated, luciole, ... }: {
    nixosConfigurations."dobrovolskiy" = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";

      modules = [
        ./configuration.nix

        luciole.nixosModules.default

        home-manager.nixosModules.home-manager

        {
          home-manager.useGlobalPkgs = true;
          home-manager.useUserPackages = true;

          home-manager.users.vladislav.programs.codex-isolated.source =
            toString codex-isolated;
        }
      ];
    };
  };
}

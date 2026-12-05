{
 description = "NixOS Configuration";

 inputs = {
   nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
   luciole.url = "github:noctalia-dev/luciole";
   home-manager = {
     url = "github:nix-community/home-manager/master";
     inputs.nixpkgs.follows = "nixpkgs";
   };
 };

 outputs = { self, nixpkgs, home-manager, luciole, ... }: {
   nixosConfigurations."nixos" = nixpkgs.lib.nixosSystem {
     system = "x86_64-linux";

     modules = [
       ./configuration.nix
       luciole.nixosModules.default

       home-manager.nixosModules.home-manager {
         home-manager.useGlobalPkgs = true;
         home-manager.useUserPackages = true;
       }
     ];
   };
 };
}

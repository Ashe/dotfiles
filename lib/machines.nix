# The configurations of every machine and home in this flake, for modules to read from each other
{ self, nixpkgs, ... }:
let
  configs = nixpkgs.lib.mapAttrs (_: configuration: configuration.config);
in
{
  hosts = configs self.nixosConfigurations;
  homes = configs self.homeConfigurations;
}

inputs:
let
  pkgs = inputs.nixpkgs.legacyPackages;
in
{
  "x86_64-linux" = {
    firebot = pkgs."x86_64-linux".callPackage ./firebot { };
    caddy-ca = pkgs."x86_64-linux".callPackage ./caddy-ca {
      agenix = inputs.agenix.packages."x86_64-linux".default;
    };
  };
}

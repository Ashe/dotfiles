inputs:
let
  pkgs = inputs.nixpkgs.legacyPackages;
in
{
  "x86_64-linux" = {
    firebot = pkgs."x86_64-linux".callPackage ./firebot { };
    caddy-ca = pkgs."x86_64-linux".callPackage ./caddy-ca { };
    ladybird = pkgs."x86_64-linux".callPackage ./ladybird { src = inputs.ladybird; };
    mira = pkgs."x86_64-linux".callPackage ./mira { src = inputs.mira-t3; };
    strata = pkgs."x86_64-linux".callPackage ./strata { };
    fluxer-canary = pkgs."x86_64-linux".callPackage ./fluxer-canary {
      manifest = inputs.fluxer-canary;
    };
  };
}

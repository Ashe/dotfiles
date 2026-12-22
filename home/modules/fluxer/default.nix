{
  config,
  lib,
  inputs,
  pkgs,
  ...
}:

{
  options.fluxer.enable = lib.mkEnableOption "Fluxer canary";

  config = lib.mkIf config.fluxer.enable {

    # Install Fluxer canary - a self-hostable chat app, from upstream's latest AppImage
    home.packages = [ inputs.self.packages.${pkgs.stdenv.hostPlatform.system}.fluxer-canary ];
  };
}

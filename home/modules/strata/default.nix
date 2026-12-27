{
  config,
  lib,
  inputs,
  pkgs,
  ...
}:

{
  options.strata = {
    enable = lib.mkEnableOption "Strata";
    port = lib.mkOption {
      type = lib.types.port;
      default = 47831;
      description = "Port of Strata's API, which its Serving page shows. This only tells other programs where to look, since the app's own settings choose the port";
    };
    apiKeyFile = lib.mkOption {
      type = lib.types.str;
      default = "${config.xdg.configHome}/strata-api-key";
      description = "File holding the API key set on Strata's Serving page, which programs that use its API read at runtime";
    };
  };

  config = lib.mkIf config.strata.enable {

    # Install Strata - runs large language models locally
    home.packages = [ inputs.self.packages.${pkgs.stdenv.hostPlatform.system}.strata ];
  };
}

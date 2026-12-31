{
  config,
  lib,
  ...
}:

let
  cfg = config.cook-cli;
  url = "https://${cfg.subdomain}.${config.server.domain}";
in
{
  options.cook-cli = {
    enable = lib.mkEnableOption "CookCLI, a web server for Cooklang recipes that anyone who can reach it can edit";

    subdomain = lib.mkOption {
      type = lib.types.str;
      default = "recipes";
      description = "Subdomain to access CookCLI at.";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = config.server.defaultPorts.cookCli;
      description = "Port for the CookCLI web UI.";
    };
  };

  config = lib.mkIf cfg.enable {
    services.cook-cli = {
      enable = true;
      port = cfg.port;
    };

    # CookCLI refuses requests for host names it wasn't told about
    systemd.services.cook-cli.environment.COOK_CORS_ORIGIN = url;

    # The pantry page can only add to a file that already exists, and f never overwrites one
    systemd.tmpfiles.rules =
      let
        configDir = "${config.services.cook-cli.basePath}/config";
      in
      [
        "d ${configDir} 0770 cook-cli cook-cli -"
        "f ${configDir}/pantry.conf 0660 cook-cli cook-cli -"
      ];

    # Back up the whole folder, which also holds the shopping list, pantry and aisles
    backups.services.cook-cli.paths = [ config.services.cook-cli.basePath ];

    # Expose CookCLI via Caddy
    caddy.services.${cfg.subdomain}.port = cfg.port;

    # Monitor CookCLI via uptime-kuma
    uptime-kuma.monitors.cook-cli.port = cfg.port;

    # Create CookCLI entry for homepage
    homepage.services.CookCLI = {
      icon = "mdi-chef-hat";
      description = "Recipes";
      href = url;
      ping = "http://127.0.0.1:${toString cfg.port}";
    };
  };
}

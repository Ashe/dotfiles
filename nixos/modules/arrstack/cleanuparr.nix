{
  config,
  lib,
  ...
}:

let
  cfg = config.arrstack.cleanuparr;
  arrOption = import ./arr-option.nix { inherit lib; };
in
{
  options.arrstack.cleanuparr =
    arrOption "Cleanuparr" config.server.defaultPorts.arrstack.cleanuparr
      "cleanuparr";

  config = lib.mkIf (config.arrstack.enable && cfg.enable) {

    systemd.tmpfiles.rules = [
      "Z /var/lib/arrstack/cleanuparr 0750 arrstack arrstack -"
    ];

    services.cleanuparr = {
      enable = true;
      user = "arrstack";
      group = "arrstack";
      settings = {
        CLEANUPARR_CONFIG_PATH = "/var/lib/arrstack/cleanuparr";
        BIND_ADDRESS = "127.0.0.1";
        PORT = cfg.port;
      };
    };

    # Let it remove leftover downloads, since the unit mounts everything else read-only
    systemd.services.cleanuparr.serviceConfig.ReadWritePaths = [
      "/data/media"
      "/data/torrents"
    ];

    # Expose cleanuparr via caddy
    caddy.services.${cfg.subdomain}.port = cfg.port;

    # Monitor cleanuparr via uptime-kuma
    uptime-kuma.monitors.cleanuparr.port = cfg.port;

    # Create cleanuparr entry for homepage
    homepage.services.Cleanuparr = {
      icon = "cleanuparr.png";
      href = "https://${cfg.subdomain}.${config.server.domain}";
      description = "Torrent manager";
      ping = "http://127.0.0.1:${toString cfg.port}";
    };
  };
}

{
  config,
  lib,
  ...
}:

let
  cfg = config.arrstack.prowlarr;
  arrOption = import ./arr-option.nix { inherit lib; };

  # Run inside the WireGuard namespace when there is one, so indexers never see the home IP
  vpn = config.wireguard.enable;
  host = if vpn then config.wireguard.namespaceIP else "127.0.0.1";
in
{
  options.arrstack.prowlarr =
    arrOption "Prowlarr" config.server.defaultPorts.arrstack.prowlarr
      "prowlarr";

  config = lib.mkIf (config.arrstack.enable && cfg.enable) {

    services.prowlarr = {
      enable = true;
      settings.server = {
        port = cfg.port;
        # Keep the web UI off the tunnel's own address
        bindaddress = lib.mkIf vpn host;
      };
    };

    # Register prowlarr with the wireguard module so it runs inside the namespace
    wireguard.services = lib.mkIf vpn [ "prowlarr" ];

    # Let prowlarr sync indexers to sonarr and radarr on the host from inside the namespace
    networking.firewall.interfaces.veth-vpn.allowedTCPPorts = lib.mkIf vpn (
      lib.optional config.arrstack.sonarr.enable config.arrstack.sonarr.port
      ++ lib.optional config.arrstack.radarr.enable config.arrstack.radarr.port
    );

    # Expose prowlarr via caddy
    caddy.services.${cfg.subdomain} = {
      inherit host;
      port = cfg.port;
    };

    # Monitor prowlarr via uptime-kuma
    uptime-kuma.monitors.prowlarr = {
      inherit host;
      port = cfg.port;
    };

    # Create prowlarr entry for homepage
    homepage.services.Prowlarr = {
      icon = "prowlarr.png";
      href = "https://${cfg.subdomain}.${config.server.domain}";
      description = "Indexer management${lib.optionalString vpn " (VPN)"}";
      ping = "http://${host}:${toString cfg.port}";
      widget = {
        type = "prowlarr";
        url = "http://${host}:${toString cfg.port}";
        key = "{{HOMEPAGE_VAR_PROWLARR_KEY}}";
      };
    };
    homepage.logins.Prowlarr.HOMEPAGE_VAR_PROWLARR_KEY = "prowlarr-api-key";
  };
}

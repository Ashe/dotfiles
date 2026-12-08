{
  config,
  lib,
  ...
}:

let
  cfg = config.arrstack.shelfmark;
  arrOption = import ./arr-option.nix { inherit lib; };

  # Run inside the WireGuard namespace when there is one, like qBittorrent
  vpn = config.wireguard.enable;
  host = if vpn then config.wireguard.namespaceIP else "127.0.0.1";
in
{
  options.arrstack.shelfmark =
    arrOption "Shelfmark" config.server.defaultPorts.arrstack.shelfmark
      "shelfmark";

  config = lib.mkIf (config.arrstack.enable && cfg.enable) {

    systemd.tmpfiles.rules = [
      "d /data/media/books 0755 arrstack arrstack -"
      "d /data/media/audiobooks 0755 arrstack arrstack -"
      "d /var/lib/arrstack/shelfmark 0750 arrstack arrstack -"
    ];

    services.shelfmark = {
      enable = true;
      environment = {
        FLASK_HOST = host;
        FLASK_PORT = cfg.port;
        CONFIG_DIR = "/var/lib/arrstack/shelfmark";
        # arrstack's home is read-only in the sandbox, so gunicorn needs a writable HOME
        HOME = "/var/lib/arrstack/shelfmark";

        # Standalone books sit in their author's folder and books in a
        # series get a subfolder, numbered so they sort in order.
        # An empty {Series/} adds no folder level.
        INGEST_DIR = "/data/media/books";
        FILE_ORGANIZATION = "organize";
        TEMPLATE_ORGANIZE = "{Author}/{Series/}{SeriesPosition - }{Title}";
        DESTINATION_AUDIOBOOK = "/data/media/audiobooks";
        FILE_ORGANIZATION_AUDIOBOOK = "organize";

        # ReadWritePaths are separate bind mounts, so hardlinks out of /data/torrents fail with EXDEV
        HARDLINK_TORRENTS = "false";
        HARDLINK_TORRENTS_AUDIOBOOK = "false";
      }
      # The nixpkgs package always uses an external bypasser, so point it at byparr,
      # using the instance inside the VPN when Shelfmark runs there
      // lib.optionalAttrs config.arrstack.byparr.enable {
        EXT_BYPASSER_URL =
          if vpn then "http://127.0.0.1:8191" else "http://127.0.0.1:${toString config.arrstack.byparr.port}";
      }
      # Prowlarr runs on the host, which the namespace reaches over the veth link
      // lib.optionalAttrs config.arrstack.prowlarr.enable {
        PROWLARR_URL = "http://${
          if vpn then config.wireguard.hostIP else "127.0.0.1"
        }:${toString config.arrstack.prowlarr.port}";
      }
      // lib.optionalAttrs config.qbittorrent.enable {
        QBITTORRENT_URL = "http://${config.wireguard.namespaceIP}:${toString config.qbittorrent.port}";
        QBITTORRENT_CATEGORY = "books";
      };
    };

    # Run as arrstack rather than a DynamicUser so it can read completed torrents
    # and write into the media library, keeping the rest of the upstream hardening
    systemd.services.shelfmark.serviceConfig = {
      DynamicUser = lib.mkForce false;
      User = "arrstack";
      Group = "arrstack";
      StateDirectory = lib.mkForce "";
      UMask = lib.mkForce "0022";
      ReadWritePaths = [
        "/var/lib/arrstack/shelfmark"
        "/data/media/books"
        "/data/media/audiobooks"
      ];

      # API keys and passwords, e.g. PROWLARR_API_KEY, QBITTORRENT_PASSWORD, HARDCOVER_API_KEY
      EnvironmentFile = lib.mkIf (
        config.secrets.available ? shelfmark-secrets
      ) config.sops.secrets.shelfmark-secrets.path;
    };

    # Register shelfmark with the wireguard module so it runs inside the namespace
    wireguard.services = lib.mkIf vpn [ "shelfmark" ];

    # Let shelfmark reach prowlarr on the host from inside the namespace
    networking.firewall.interfaces.veth-vpn.allowedTCPPorts = lib.mkIf (
      vpn && config.arrstack.prowlarr.enable
    ) [ config.arrstack.prowlarr.port ];

    # Expose shelfmark via caddy
    caddy.services.${cfg.subdomain} = {
      inherit host;
      port = cfg.port;
    };

    # Monitor shelfmark via uptime-kuma
    uptime-kuma.monitors.shelfmark = {
      inherit host;
      port = cfg.port;
    };

    # Create shelfmark entry for homepage
    homepage.services.Shelfmark = {
      icon = "shelfmark.png";
      href = "https://${cfg.subdomain}.${config.server.domain}";
      description = "Book search and downloads${lib.optionalString vpn " (VPN)"}";
      ping = "http://${host}:${toString cfg.port}";
    };
  };
}

{
  config,
  lib,
  pkgs,
  ...
}:

{
  options.qbittorrent = {
    enable = lib.mkEnableOption "qBittorrent torrent client";
    port = lib.mkOption {
      type = lib.types.port;
      default = config.server.defaultPorts.qbittorrent;
      description = "Port for the qBittorrent web UI inside the WireGuard namespace.";
    };
    subdomain = lib.mkOption {
      type = lib.types.str;
      default = "qbittorrent";
      description = "Subdomain for the qBittorrent web UI.";
    };
  };

  config = lib.mkIf config.qbittorrent.enable {

    # Configure qbittorrent torrent client
    services.qbittorrent = {
      enable = true;
      webuiPort = config.qbittorrent.port;
      openFirewall = false;
      serverConfig = {
        BitTorrent = {
          "Session\\DefaultSavePath" = "/data/torrents/complete";
          "Session\\TempPath" = "/data/torrents/incomplete";
          "Session\\TempPathEnabled" = true;
          "Session\\DisableAutoTMMByDefault" = false;
          "Session\\QueueingSystemEnabled" = true;
          "Session\\MaxActiveDownloads" = 5;
          "Session\\MaxActiveUploads" = -1;
          "Session\\MaxActiveTorrents" = -1;
        };
        Preferences = {
          "WebUI\\Address" = "0.0.0.0";
          "WebUI\\Port" = config.qbittorrent.port;
        };
      };
    };

    # Ensure download directories exist with correct ownership
    systemd.tmpfiles.rules = [
      "d /data/torrents 0750 qbittorrent qbittorrent -"
      "d /data/torrents/complete 0750 qbittorrent qbittorrent -"
      "d /data/torrents/complete/tv-sonarr 0770 qbittorrent qbittorrent -"
      "d /data/torrents/complete/radarr 0770 qbittorrent qbittorrent -"
      "d /data/torrents/complete/books 0770 qbittorrent qbittorrent -"
      "d /data/torrents/incomplete 0750 qbittorrent qbittorrent -"
      "d /data/torrents/incomplete/tv-sonarr 0770 qbittorrent qbittorrent -"
      "d /data/torrents/incomplete/radarr 0770 qbittorrent qbittorrent -"
      "d /data/torrents/incomplete/books 0770 qbittorrent qbittorrent -"
    ];

    # Register the secret for qbittorrent credentials
    sops.templates.qbittorrent-credentials =
      lib.mkIf
        (lib.all (k: config.secrets.available ? ${k}) [
          "qbittorrent-password"
          "qbittorrent-username"
        ])
        {
          owner = "qbittorrent";
          mode = "0400";
          content = lib.concatMapStrings (line: line + "\n") [
            config.sops.placeholder.qbittorrent-username
            config.sops.placeholder.qbittorrent-password
          ];
        };
    sops.secrets = lib.mkIf (config.secrets.available ? qbittorrent-credentials) {
      qbittorrent-credentials = {
        mode = "0400";
        owner = "qbittorrent";
      };
    };

    systemd.services.qbittorrent.serviceConfig = {

      # Ensure downloaded files are owned by torrents group and writeable
      UMask = "0002";

      # Allow graceful shutdown, then force-kill qBittorrent if it hangs.
      TimeoutStopSec = lib.mkForce "1min";

      # Inject credentials after the NixOS module writes its store config, but before qbittorrent starts
      ExecStartPre = [
        (pkgs.writeShellScript "qbittorrent-inject-credentials" ''
          set -euo pipefail

          CREDENTIALS_FILE="${config.sops.templates.qbittorrent-credentials.path}"
          CONFIG_FILE="/var/lib/qBittorrent/qBittorrent/config/qBittorrent.conf"

          # Credentials file format: first line = username, second line = password
          USERNAME=$(sed -n '1p' "$CREDENTIALS_FILE")
          export QB_PASSWORD=$(sed -n '2p' "$CREDENTIALS_FILE")

          # Hash the password using PBKDF2-SHA512 (qBittorrent's format)
          # Produces: @ByteArray(<base64-salt>:<base64-hash>)
          HASHED=$(${pkgs.python3}/bin/python3 << 'EOF'
          import hashlib, os, base64

          password = os.environ["QB_PASSWORD"].encode("utf-8")
          salt = os.urandom(16)
          dk = hashlib.pbkdf2_hmac("sha512", password, salt, 100000)
          salt_b64 = base64.b64encode(salt).decode()
          hash_b64 = base64.b64encode(dk).decode()
          print(f"@ByteArray({salt_b64}:{hash_b64})")
          EOF
          )

          # Inject username and hashed password, replacing if present
          ${pkgs.gnused}/bin/sed -i \
            -e "s|^WebUI\\\\Username=.*|WebUI\\\\Username=$USERNAME|" \
            -e "s|^WebUI\\\\Password_PBKDF2=.*|WebUI\\\\Password_PBKDF2=\"$HASHED\"|" \
            "$CONFIG_FILE"

          # Append keys if they didn't exist
          grep -q "^WebUI\\\\Username=" "$CONFIG_FILE" \
            || ${pkgs.gnused}/bin/sed -i "/^\[Preferences\]/a WebUI\\\\Username=$USERNAME" "$CONFIG_FILE"
          grep -q "^WebUI\\\\Password_PBKDF2=" "$CONFIG_FILE" \
            || ${pkgs.gnused}/bin/sed -i "/^\[Preferences\]/a WebUI\\\\Password_PBKDF2=\"$HASHED\"" "$CONFIG_FILE"
        '')
      ];
    };

    # Register qBittorrent with the wireguard module so it runs inside namespace
    wireguard.services = [ "qbittorrent" ];

    # Expose qbittorrent web-ui via caddy
    caddy.services.${config.qbittorrent.subdomain} = {
      host = config.wireguard.namespaceIP;
      port = config.qbittorrent.port;
    };

    # Monitor qbittorrent with uptime-kuma
    uptime-kuma.monitors.qbittorrent = {
      host = config.wireguard.namespaceIP;
      port = config.qbittorrent.port;
    };

    # Create qbittorrent entry for homepage
    homepage.services.qBittorrent = {
      icon = "qbittorrent.png";
      href = "https://${config.qbittorrent.subdomain}.${config.server.domain}";
      description = "Torrent client (VPN)";
      ping = "http://${config.wireguard.namespaceIP}:${toString config.qbittorrent.port}";
      widget = {
        type = "qbittorrent";
        url = "http://${config.wireguard.namespaceIP}:${toString config.qbittorrent.port}";
        username = "{{HOMEPAGE_VAR_QBITTORRENT_USER}}";
        password = "{{HOMEPAGE_VAR_QBITTORRENT_PASS}}";
      };
    };

    # Ensure that wireguard is enabled for this module to function
    assertions = [
      {
        assertion = config.wireguard.enable;
        message = "qbittorrent: requires wireguard.enable = true — qBittorrent must run inside the VPN namespace";
      }
    ];
  };
}

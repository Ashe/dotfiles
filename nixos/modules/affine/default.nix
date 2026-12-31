{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.affine;
  domain = if cfg.enable == "public" then config.server.publicDomain else config.server.domain;
  url = "https://${cfg.subdomain}.${domain}";
  dataDir = "/var/lib/affine";

  # Anyone who can reach the server could register otherwise
  settings = (pkgs.formats.json { }).generate "affine-config.json" {
    auth.allowSignup = false;
  };
in
{
  options.affine = {
    enable = lib.mkOption {
      type = lib.types.nullOr (
        lib.types.enum [
          "local"
          "public"
        ]
      );
      default = null;
      description = "How AFFiNE is exposed. null disables it, local restricts to tailnet/LAN, public additionally exposes via the server's public domain.";
    };

    subdomain = lib.mkOption {
      type = lib.types.str;
      default = "affine";
      description = "Subdomain to access AFFiNE at.";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = config.server.defaultPorts.affine.web;
      description = "Port for the AFFiNE web UI and sync API.";
    };

    redisPort = lib.mkOption {
      type = lib.types.port;
      default = config.server.defaultPorts.affine.redis;
      description = "Port for AFFiNE's Redis server.";
    };
  };

  config = lib.mkIf (cfg.enable != null) {

    services.postgresql = {
      enable = true;
      extensions = ps: [ ps.pgvector ];
      ensureDatabases = [ "affine" ];
      ensureUsers = [
        {
          name = "affine";
          ensureDBOwnership = true;
        }
      ];
      # The container runs as root, so let root sign in as affine over the socket without a password
      identMap = "affine root affine";
      authentication = "local affine affine peer map=affine";
    };

    # Only a superuser can create pgvector, so AFFiNE's own migrations can't
    systemd.services.postgresql-setup.postStart = ''
      psql -d affine -c 'CREATE EXTENSION IF NOT EXISTS vector'
    '';

    services.redis.servers.affine = {
      enable = true;
      port = cfg.redisPort;
    };

    systemd.tmpfiles.rules = [
      "d ${dataDir} 0700 root root -"
      "d ${dataDir}/storage 0700 root root -"
      "d ${dataDir}/config 0700 root root -"
    ];

    # Nixpkgs only has the desktop app, since the server's licence isn't free
    virtualisation.oci-containers.containers.affine = {
      image = "ghcr.io/toeverything/affine:stable";
      # Upstream runs the migrations in a container of their own before each start
      cmd = [
        "sh"
        "-c"
        "node ./scripts/self-host-predeploy.js && exec node ./dist/main.js"
      ];
      volumes = [
        "${dataDir}/storage:/root/.affine/storage"
        "${dataDir}/config:/root/.affine/config"
        "/run/postgresql:/run/postgresql"
      ];
      environment = {
        DEPLOYMENT_TYPE = "selfhosted";
        DATABASE_URL = "postgresql://affine@localhost/affine?host=/run/postgresql";
        REDIS_SERVER_HOST = "127.0.0.1";
        REDIS_SERVER_PORT = toString cfg.redisPort;
        AFFINE_SERVER_EXTERNAL_URL = url;
        AFFINE_SERVER_PORT = toString cfg.port;
        LISTEN_ADDR = "127.0.0.1";
      };
      extraOptions = [
        "--pull=newer"
        # Reaches Redis on the host's loopback
        "--network=host"
      ];
    };

    systemd.services.podman-affine = rec {
      requires = [
        "postgresql.target"
        "redis-affine.service"
      ];
      after = requires;
      # AFFiNE rewrites its config file at startup, so give it a writable copy
      preStart = "install -m 0600 ${settings} ${dataDir}/config/config.json";
    };

    # Dump the database at 01:15, well before restic's 03:30 run
    services.postgresqlBackup = {
      enable = true;
      databases = [ "affine" ];
    };

    # Back up the dump, uploads and AFFiNE's private key
    backups.services.affine.paths = [
      dataDir
      config.services.postgresqlBackup.location
    ];

    # Let CrowdSec read the journal, named after the Caddy service as public ones require
    crowdsec.acquisitions.${cfg.subdomain} = {
      journalmatch = "_SYSTEMD_UNIT=podman-affine.service";
      type = "syslog";
    };

    # Expose AFFiNE via Caddy
    caddy.services.${cfg.subdomain} = {
      port = cfg.port;
      public = cfg.enable == "public";
    };

    # Monitor AFFiNE via uptime-kuma
    uptime-kuma.monitors.affine = {
      port = cfg.port;
      path = "/info";
    };

    # Create AFFiNE entry for homepage
    homepage.services.AFFiNE = {
      icon = "affine.png";
      description = "Docs and whiteboards";
      href = url;
      ping = "http://127.0.0.1:${toString cfg.port}";
    };
  };
}

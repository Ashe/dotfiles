{
  config,
  lib,
  ...
}:

let
  cfg = config.opentodo;
  domain = if cfg.enable == "public" then config.server.publicDomain else config.server.domain;
  url = "https://${cfg.subdomain}.${domain}";
  dataDir = "/var/lib/opentodo";
in
{
  options.opentodo = {
    enable = lib.mkOption {
      type = lib.types.nullOr (
        lib.types.enum [
          "local"
          "public"
        ]
      );
      default = null;
      description = "How OpenTodo is exposed. null disables it, local restricts to tailnet/LAN, public additionally exposes via the server's public domain.";
    };

    subdomain = lib.mkOption {
      type = lib.types.str;
      default = "todo";
      description = "Subdomain to access OpenTodo at.";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = config.server.defaultPorts.opentodo;
      description = "Port for the OpenTodo web UI and sync API.";
    };
  };

  config = lib.mkIf (cfg.enable != null) {

    # The image runs as distroless nonroot, uid and gid 65532
    systemd.tmpfiles.rules = [
      "d ${dataDir} 0700 65532 65532 -"
      # Exists before the first archive, so restic never finds the folder missing
      "d ${dataDir}/backups 0700 65532 65532 -"
    ];

    # OpenTodo isn't in nixpkgs, so run the upstream image and follow its 1.x releases
    # Waiting: nixpkgs#opentodo, then use the package instead of the upstream image
    virtualisation.oci-containers.containers.opentodo = {
      image = "ghcr.io/opentodoapp/opentodo:1";
      ports = [ "127.0.0.1:${toString cfg.port}:8080" ];
      volumes = [ "${dataDir}:/data" ];
      environment = {
        # Sets secure cookies, origin checks and the passkey host
        OPENTODO_BASE_URL = url;
        OPENTODO_ALLOW_SIGNUP = "false";
        # Caddy proxies every request, so first-owner setup needs the one-time code from the journal
        OPENTODO_SETUP_CODE = "required";
        # Seeds OpenTodo's own nightly archive once, unless backups were already set up in Settings
        OPENTODO_BACKUP_DESTINATION = "local";
        OPENTODO_BACKUP_SCHEDULE = "daily";
        # The container runs on UTC, so 01:00 lands well before restic's 03:30 run all year
        OPENTODO_BACKUP_TIME = "01:00";
        # Restic keeps the long history
        OPENTODO_BACKUP_KEEP = "3";
        # Restic compresses and encrypts, and plain archives let it skip unchanged attachments
        OPENTODO_BACKUP_COMPRESS = "false";
      };
      extraOptions = [ "--pull=newer" ];
    };

    # Back up OpenTodo's archives, which hold a consistent copy of the database
    backups.services.opentodo.paths = [ "${dataDir}/backups" ];

    # CrowdSec — parse OpenTodo's systemd journal for threats
    # Named after the Caddy service, as public Caddy services require
    crowdsec.acquisitions.${cfg.subdomain} = {
      journalmatch = "_SYSTEMD_UNIT=podman-opentodo.service";
      type = "syslog";
    };

    # Failed sign-ins get a 401 with no Basic challenge, which the hub's http-generic-bf misses, so count only sign-in paths because expired sessions also get 401s
    services.crowdsec.settings.scenarios = lib.mkIf (cfg.enable == "public") [
      {
        type = "leaky";
        name = "local/opentodo-bf";
        description = "Detect OpenTodo sign-in brute force";
        filter = "evt.Meta.log_type == 'http_access-log' && evt.Meta.target_fqdn == '${cfg.subdomain}.${config.server.publicDomain}' && evt.Meta.http_status == '401' && evt.Meta.http_path matches '^/api/v1/auth/(login|mfa|passkey/)'";
        groupby = "evt.Meta.source_ip";
        capacity = 5;
        leakspeed = "10s";
        blackhole = "1m";
        labels = {
          service = "opentodo";
          behavior = "http:bruteforce";
          label = "OpenTodo Bruteforce";
          classification = [ "attack.T1110" ];
          confidence = 3;
          spoofable = 0;
          remediation = true;
        };
      }
    ];

    # Expose OpenTodo via Caddy
    caddy.services.${cfg.subdomain} = {
      port = cfg.port;
      public = cfg.enable == "public";
    };

    # Monitor OpenTodo via uptime-kuma
    uptime-kuma.monitors.opentodo = {
      port = cfg.port;
      path = "/healthz";
    };

    # Create OpenTodo entry for homepage
    homepage.services.OpenTodo = {
      icon = "mdi-checkbox-marked-circle-outline";
      description = "Tasks and to-dos";
      href = url;
      ping = "http://127.0.0.1:${toString cfg.port}";
    };
  };
}

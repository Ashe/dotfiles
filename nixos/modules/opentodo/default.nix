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
    ];

    # OpenTodo isn't in nixpkgs, so run the upstream image and follow its 1.x releases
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
      };
      extraOptions = [ "--pull=newer" ];
    };

    # CrowdSec — parse OpenTodo's systemd journal for threats
    # Named after the Caddy service, as public Caddy services require
    crowdsec.acquisitions.${cfg.subdomain} = {
      journalmatch = "_SYSTEMD_UNIT=podman-opentodo.service";
      type = "syslog";
    };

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

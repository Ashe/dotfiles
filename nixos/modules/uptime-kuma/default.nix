{
  config,
  lib,
  pkgs,
  ...
}:

let
  tomlFormat = pkgs.formats.toml { };
  jsonFormat = pkgs.formats.json { };

  # AutoKuma takes each file's name as its id, so the prefix keeps notifications from clashing with monitors
  notificationIds = map (id: "notification-${id}") (lib.attrNames config.uptime-kuma.notifications);

  # Generate a directory of .toml files, one per declared monitor
  monitorsDir = pkgs.linkFarm "autokuma-monitors" (
    lib.mapAttrsToList (
      id: monitor:
      let
        fields = {
          inherit (monitor) type interval;
          name = monitor.name;
        }
        // lib.optionalAttrs (monitor.type == "http") {
          url = "http://${monitor.host}:${toString monitor.port}${monitor.path}";
        }
        // lib.optionalAttrs (monitor.type == "port") {
          hostname = monitor.host;
          inherit (monitor) port;
        }
        // lib.optionalAttrs (monitor.type == "push") {
          push_token = monitor.pushToken;
        }
        # AutoKuma ignores Uptime Kuma's default notifications, so every monitor lists them
        // lib.optionalAttrs (notificationIds != [ ]) {
          notification_name_list = notificationIds;
        };
      in
      {
        name = "${id}.toml";
        path = tomlFormat.generate "${id}.toml" fields;
      }
    ) config.uptime-kuma.monitors
    ++ lib.mapAttrsToList (id: notification: {
      name = "notification-${id}.toml";
      path = tomlFormat.generate "notification-${id}.toml" {
        type = "notification";
        active = true;
        inherit (notification) name;
        # Kuma stores applyExisting = false and AutoKuma counts it, so leaving it out rewrites the notification every sync
        config = notification.config // {
          applyExisting = false;
        };
      };
    }) config.uptime-kuma.notifications
  );
in

{
  options.uptime-kuma = {
    enable = lib.mkEnableOption "uptime-kuma";

    port = lib.mkOption {
      type = lib.types.port;
      default = config.server.defaultPorts.uptimeKuma;
      description = "Port for the Uptime Kuma web UI.";
    };

    subdomain = lib.mkOption {
      type = lib.types.str;
      default = "uptime-kuma";
      description = "Subdomain for the Uptime Kuma web UI.";
    };

    monitors = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule (
          { name, ... }:
          {
            options = {
              name = lib.mkOption {
                type = lib.types.str;
                default = name;
                description = "Display name shown in the uptime-kuma dashboard";
              };
              type = lib.mkOption {
                type = lib.types.enum [
                  "http"
                  "port"
                  "push"
                ];
                default = "http";
                description = "How to check the service. A push monitor waits for a request to /api/push/<pushToken> at least once every `interval` seconds.";
              };
              port = lib.mkOption {
                type = lib.types.nullOr lib.types.port;
                default = null;
                description = "Port to monitor on the local host. Required for http and port monitors.";
              };
              pushToken = lib.mkOption {
                type = lib.types.nullOr (lib.types.strMatching "[A-Za-z0-9]{32}");
                default = null;
                description = "Token in a push monitor's URL. Required for push monitors.";
              };
              host = lib.mkOption {
                type = lib.types.str;
                default = "127.0.0.1";
              };
              path = lib.mkOption {
                type = lib.types.str;
                default = "";
                description = "URL path appended to the HTTP monitor URL (e.g. \"/myservice\").";
              };
              interval = lib.mkOption {
                type = lib.types.int;
                default = 60;
              };
            };
          }
        )
      );
      default = { };
      description = "Monitors declaratively managed via AutoKuma. Other modules append to this.";
    };

    notifications = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule (
          { name, ... }:
          {
            options = {
              name = lib.mkOption {
                type = lib.types.str;
                default = name;
                description = "Display name shown in the uptime-kuma dashboard";
              };
              config = lib.mkOption {
                type = jsonFormat.type;
                description = "Provider settings, as Uptime Kuma stores them, including the provider's `type`.";
              };
            };
          }
        )
      );
      default = { };
      description = "Notification providers declaratively managed via AutoKuma, sent every monitor's alerts. Other modules append to this.";
    };
  };

  config = lib.mkIf config.uptime-kuma.enable {

    assertions = lib.concatLists (
      lib.mapAttrsToList (id: monitor: [
        {
          assertion = monitor.type == "push" -> monitor.pushToken != null;
          message = "uptime-kuma: push monitor '${id}' needs a pushToken";
        }
        {
          assertion = monitor.type != "push" -> monitor.port != null;
          message = "uptime-kuma: ${monitor.type} monitor '${id}' needs a port";
        }
      ]) config.uptime-kuma.monitors
    );

    # Enable uptime-kuma, a self-hosted uptime monitor and status page
    services.uptime-kuma = {
      enable = true;
      settings = {
        HOST = "127.0.0.1";
        PORT = toString config.uptime-kuma.port;
      };
    };

    sops.templates.uptime-kuma-credentials =
      lib.mkIf
        (lib.all (k: config.secrets.available ? ${k}) [
          "uptime-kuma-password"
          "uptime-kuma-username"
        ])
        {
          mode = "0444";
          content = lib.concatMapStrings (line: line + "\n") [
            "AUTOKUMA__KUMA__USERNAME=${config.sops.placeholder.uptime-kuma-username}"
            "AUTOKUMA__KUMA__PASSWORD=${config.sops.placeholder.uptime-kuma-password}"
          ];
        };
    systemd.services.autokuma = lib.mkIf (config.sops.templates ? uptime-kuma-credentials) {
      description = "AutoKuma — declarative Uptime Kuma monitor sync";
      after = [ "uptime-kuma.service" ];
      requires = [ "uptime-kuma.service" ];
      wantedBy = [ "multi-user.target" ];
      environment = {
        AUTOKUMA__KUMA__URL = "http://127.0.0.1:${toString config.uptime-kuma.port}";
        AUTOKUMA__STATIC_MONITORS = "${monitorsDir}";
        AUTOKUMA__DOCKER__ENABLED = "false";
        AUTOKUMA__FILES__FOLLOW_SYMLINKS = "true";
        AUTOKUMA__DATA_PATH = "/var/lib/autokuma";
        # Monitors that fail to sync are deleted after this grace period, so leave time to notice
        AUTOKUMA__DELETE_GRACE_PERIOD = "600";
        RUST_LOG = "autokuma=info";
      };
      serviceConfig = {
        Type = "simple";
        ExecStart = "${pkgs.autokuma}/bin/autokuma";
        EnvironmentFile = config.sops.templates.uptime-kuma-credentials.path;
        DynamicUser = true;
        StateDirectory = "autokuma";
        Restart = "on-failure";
        RestartSec = "10s";
        LogRateLimitIntervalSec = 0;
      };
    };

    # AutoKuma syncs declarative monitors into uptime-kuma via its socket API.
    # Enabled only once the credentials secret exists — create it first, then redeploy.

    # Expose uptime-kuma via caddy
    caddy.services.${config.uptime-kuma.subdomain}.port = config.uptime-kuma.port;

    # Monitor uptime-kuma itself
    uptime-kuma.monitors.uptime-kuma.port = config.uptime-kuma.port;

    # Create uptime-kuma entry for homepage
    homepage.services."Uptime Kuma" = {
      icon = "uptime-kuma.png";
      href = "https://${config.uptime-kuma.subdomain}.${config.server.domain}";
      description = "Service monitoring";
      ping = "http://127.0.0.1:${toString config.uptime-kuma.port}";
      widget = {
        type = "uptimekuma";
        url = "http://127.0.0.1:${toString config.uptime-kuma.port}";
        slug = "home";
      };
    };
  };
}

{ config, lib, ... }:

{
  options.homepage = {

    enable = lib.mkEnableOption "homepage dashboard";

    port = lib.mkOption {
      type = lib.types.port;
      default = config.server.defaultPorts.homepage;
      description = "Port for the Homepage dashboard.";
    };

    subdomain = lib.mkOption {
      type = lib.types.str;
      default = "homepage";
      description = "Subdomain for the Homepage dashboard.";
    };

    disks = lib.mkOption {
      type = with lib.types; listOf str;
      default = [ "/" ] ++ lib.optional (config.fileSystems ? "/data") "/data";
      description = "Mount points whose usage is shown in the resources widget.";
    };

    services = lib.mkOption {
      type = with lib.types; attrsOf (lazyAttrsOf anything);
      default = { };
      description = ''
        Per-service homepage widget definitions, keyed by the display
        name used in the dashboard layout. Other modules contribute
        to this attrset; this module decides ordering/grouping.
      '';
    };

    layout = lib.mkOption {
      type = with lib.types; listOf (lazyAttrsOf anything);
      description = ''
        Dashboard layout, as an ordered list of groups (and
        optionally nested sub-groups via `groups`). Each leaf group
        describes its services via a `widgets` list of names, which
        is matched against `homepage.services` to produce the
        dashboard's services list. List order here determines render
        order. Everything other than `name`/`widgets`/`groups` is
        passed through to homepage's `settings.layout`.
      '';
      default = [
        {
          name = "Media";
          style = "row";
          columns = 2;
          groups = [
            {
              name = "Servers";
              header = false;
              style = "column";
              columns = 1;
              widgets = [
                "Jellyfin"
                "Kavita"
              ];
            }
            {
              name = "Providers";
              header = false;
              style = "row";
              columns = 2;
              widgets = [
                "Sonarr"
                "Radarr"
                "Suwayomi"
                "Prowlarr"
                "qBittorrent"
              ];
            }
          ];
        }
        {
          name = "System";
          style = "row";
          columns = 3;
          widgets = [
            "AdGuard"
            "Uptime Kuma"
            "Caddy"
            "Grafana"
            "FreshRSS"
            "Mealie"
            "Tangled"
            "CrowdSec"
            "Shelfmark"
            "Cockpit"
            "Forgejo"
            "Cleanuparr"
            "Alloy"
            "Victoria Metrics"
            "Wireguard"
            "Byparr"
            "Byparr VPN"
            "Loki"
          ];
        }
      ];
    };
  };

  config = lib.mkIf config.homepage.enable {

    # Enable homepage, a fancy monitoring dashboard
    services.homepage-dashboard = {
      enable = true;
      listenPort = config.homepage.port;

      # Only allow access to dashboard via this domain
      allowedHosts = "${config.homepage.subdomain}.${config.server.domain}";

      # Configure appearance of dashboard
      settings = {
        title = "Home: ${config.server.domain}";
        showStats = true;
        headerStyle = "boxedWidgets";
        statusStyle = "dot";
        disableIndexing = true;
        useEqualHeights = true;

        # Allow for searching of services and the web
        quicklaunch = {
          showSearchSuggestions = true;
          hideVisitURL = true;
          provider = "duckduckgo";
          mobileButtonPosition = "bottom-right";
        };

        # Define layout of page
        layout =
          let
            toLayoutAttrs =
              list:
              lib.listToAttrs (
                map (
                  item:
                  let
                    cleaned = removeAttrs item [
                      "name"
                      "widgets"
                      "groups"
                    ];
                    nested = if item ? groups then toLayoutAttrs item.groups else { };
                  in
                  {
                    name = item.name;
                    value = cleaned // nested;
                  }
                ) list
              );
          in
          toLayoutAttrs config.homepage.layout;
      };

      # Information widgets at top of page
      widgets = [
        {
          greeting = {
            text_size = "xl";
            text = config.server.domain;
          };
        }
        {
          datetime = {
            text_size = "lg";
            format = {
              dateStyle = "long";
              timeStyle = "short";
              hour12 = true;
            };
          };
        }
        {
          resources = {
            cpu = true;
            memory = true;
            cputemp = true;
            uptime = true;
            units = "metric";
            disk = config.homepage.disks;
          };
        }
      ];

      # Show service widgets
      services =
        let
          # Get service by display name, if it exists
          svc =
            name:
            lib.optional (config.homepage.services ? ${name}) {
              ${name} = config.homepage.services.${name};
            };

          # Create nested widget groups from layout
          buildGroup =
            group:
            if group ? groups then
              map (sub: { ${sub.name} = buildGroup sub; }) group.groups
            else
              lib.flatten (map svc (group.widgets or [ ]));
        in
        map (group: { ${group.name} = buildGroup group; }) config.homepage.layout;
    };

    # Allow access to secrets
    sops.templates.homepage-secrets =
      lib.mkIf
        (lib.all (k: config.secrets.available ? ${k}) [
          "adguard-password"
          "adguard-username"
          "freshrss-api-password"
          "freshrss-username"
          "grafana-password"
          "grafana-username"
          "homepage-comment-1"
          "homepage-comment-10"
          "homepage-comment-11"
          "homepage-comment-2"
          "homepage-comment-3"
          "homepage-comment-4"
          "homepage-comment-5"
          "homepage-comment-6"
          "homepage-comment-7"
          "homepage-comment-8"
          "homepage-comment-9"
          "jellyfin-api-key"
          "kavita-api-key"
          "mealie-api-key"
          "prowlarr-api-key"
          "qbittorrent-password"
          "qbittorrent-username"
          "radarr-api-key"
          "sonarr-api-key"
          "suwayomi-password"
          "suwayomi-username"
        ])
        {
          mode = "0444";
          content = lib.concatMapStrings (line: line + "\n") [
            config.sops.placeholder.homepage-comment-1
            "HOMEPAGE_VAR_ADGUARD_USER=${config.sops.placeholder.adguard-username}"
            "HOMEPAGE_VAR_ADGUARD_PASS=${config.sops.placeholder.adguard-password}"
            ""
            config.sops.placeholder.homepage-comment-2
            "HOMEPAGE_VAR_SONARR_KEY=${config.sops.placeholder.sonarr-api-key}"
            ""
            config.sops.placeholder.homepage-comment-3
            "HOMEPAGE_VAR_RADARR_KEY=${config.sops.placeholder.radarr-api-key}"
            ""
            config.sops.placeholder.homepage-comment-4
            "HOMEPAGE_VAR_PROWLARR_KEY=${config.sops.placeholder.prowlarr-api-key}"
            ""
            config.sops.placeholder.homepage-comment-5
            "HOMEPAGE_VAR_QBITTORRENT_USER=${config.sops.placeholder.qbittorrent-username}"
            "HOMEPAGE_VAR_QBITTORRENT_PASS=${config.sops.placeholder.qbittorrent-password}"
            ""
            config.sops.placeholder.homepage-comment-6
            "HOMEPAGE_VAR_JELLYFIN_KEY=${config.sops.placeholder.jellyfin-api-key}"
            ""
            config.sops.placeholder.homepage-comment-7
            "HOMEPAGE_VAR_KAVITA_KEY=${config.sops.placeholder.kavita-api-key}"
            ""
            config.sops.placeholder.homepage-comment-8
            "HOMEPAGE_VAR_FRESHRSS_USER=${config.sops.placeholder.freshrss-username}"
            "HOMEPAGE_VAR_FRESHRSS_API_PASS=${config.sops.placeholder.freshrss-api-password}"
            ""
            config.sops.placeholder.homepage-comment-9
            "HOMEPAGE_VAR_GRAFANA_USER=${config.sops.placeholder.grafana-username}"
            "HOMEPAGE_VAR_GRAFANA_PASSWORD=${config.sops.placeholder.grafana-password}"
            ""
            config.sops.placeholder.homepage-comment-10
            "HOMEPAGE_VAR_MEALIE_API_KEY=${config.sops.placeholder.mealie-api-key}"
            ""
            config.sops.placeholder.homepage-comment-11
            "HOMEPAGE_VAR_SUWAYOMI_USERNAME=${config.sops.placeholder.suwayomi-username}"
            "HOMEPAGE_VAR_SUWAYOMI_PASSWORD=${config.sops.placeholder.suwayomi-password}"
          ];
        };
    sops.secrets = lib.mkIf (config.secrets.available ? homepage-secrets) {
      homepage-secrets.mode = "0444";
      homepage-secrets.restartUnits = [ "homepage-dashboard.service" ];
    };

    # Pass secrets via systemd EnvironmentFile
    systemd.services.homepage-dashboard = lib.mkIf (config.secrets.available ? homepage-secrets) {
      serviceConfig.EnvironmentFile = config.sops.secrets.homepage-secrets.path;
    };

    # Expose homepage via caddy
    caddy.services.${config.homepage.subdomain}.port = config.homepage.port;

    # Monitor status of homepage via uptime-kuma
    uptime-kuma.monitors.homepage.port = config.homepage.port;
  };
}

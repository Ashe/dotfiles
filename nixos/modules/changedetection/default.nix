{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.changedetection;
  url = "https://${cfg.subdomain}.${config.server.domain}";
  localUrl = "http://127.0.0.1:${toString cfg.port}";
  dataDir = config.services.changedetection-io.datastorePath;
  user = config.services.changedetection-io.user;
  group = config.services.changedetection-io.group;

  # Apprise's ntfy plugin skips changedetection's private address guard, which only covers post:// and json://
  ntfyUrl = "ntfy://127.0.0.1:${toString config.ntfy.port}/${config.ntfy.topics.changedetection.name}";

  exampleWatches = [
    "https://changedetection.io/CHANGELOG.txt"
    "https://news.ycombinator.com/"
  ];

  # The API adds a URL only when it's missing, so this keeps URLs added in the web UI
  addNotificationScript = pkgs.writeShellApplication {
    name = "changedetection-add-notification";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.curl
      pkgs.jq
    ];
    text = ''
      token=""
      deadline=$((SECONDS + 70))
      # The token is written on first start, before the API answers
      until [[ -n "$token" ]] && curl --silent --fail --max-time 5 --output /dev/null \
        --header "x-api-key: $token" ${localUrl}/api/v1/notifications; do
        if ((SECONDS >= deadline)); then
          echo "changedetection's API didn't answer in time" >&2
          exit 1
        fi
        sleep 1
        token="$(jq -r '.settings.application.api_access_token // empty' ${dataDir}/changedetection.json 2>/dev/null || true)"
      done

      api() {
        curl --silent --show-error --fail --max-time 10 --header "x-api-key: $token" "$@"
      }

      # A fresh datastore holds only the two example watches, which would otherwise notify every few hours
      if [[ "$(api ${localUrl}/api/v1/notifications | jq '.notification_urls | length')" == 0 ]]; then
        api ${localUrl}/api/v1/watch \
          | jq -r --argjson examples '${builtins.toJSON exampleWatches}' \
            'if ([.[].url] | sort) == $examples then keys[] else empty end' \
          | while read -r uuid; do
            api --request DELETE --output /dev/null ${localUrl}/api/v1/watch/"$uuid"
          done
      fi

      jq -n --arg url ${lib.escapeShellArg ntfyUrl} '{ notification_urls: [ $url ] }' \
        | api --output /dev/null --header "Content-Type: application/json" \
          --data @- ${localUrl}/api/v1/notifications
    '';
  };

  # Shared by changedetection and the unit that adds its notification URL
  sandbox = {
    UMask = "0077";

    ProtectSystem = lib.mkForce "strict";
    ProtectHome = true;
    PrivateTmp = true;
    PrivateDevices = true;
    PrivateUsers = true;
    PrivateMounts = true;
    DevicePolicy = "closed";

    ProtectHostname = true;
    ProtectClock = true;
    ProtectKernelTunables = true;
    ProtectKernelModules = true;
    ProtectKernelLogs = true;
    ProtectControlGroups = true;
    ProtectProc = "invisible";
    ProcSubset = "pid";

    NoNewPrivileges = true;
    CapabilityBoundingSet = "";
    AmbientCapabilities = "";
    RestrictSUIDSGID = true;
    RestrictRealtime = true;
    RestrictNamespaces = true;
    LockPersonality = true;
    RemoveIPC = true;
    MemoryDenyWriteExecute = true;

    SystemCallArchitectures = "native";
    SystemCallFilter = [
      "@system-service"
      "~@privileged"
      "~@resources"
    ];
    SystemCallErrorNumber = "EPERM";
    RestrictAddressFamilies = [
      "AF_INET"
      "AF_INET6"
      "AF_UNIX"
    ];
  };
in
{
  options.changedetection = {
    enable = lib.mkEnableOption "changedetection.io, which watches web pages for changes";

    subdomain = lib.mkOption {
      type = lib.types.str;
      default = "changedetection";
      description = "Subdomain for the changedetection.io web UI. It's only served locally, as the UI has no login by default and its notification URLs can reach hosts on the LAN.";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = config.server.defaultPorts.changedetection;
      description = "Port for the changedetection.io web UI and API.";
    };
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        services.changedetection-io = {
          enable = true;
          listenAddress = "127.0.0.1";
          port = cfg.port;
          baseURL = url;
          behindProxy = true;
        };

        systemd.services.changedetection-io = {
          environment = {
            # Versions come from nixpkgs, so the upgrade nag only adds noise
            DISABLE_VERSION_CHECK = "true";
            # It logs every check at debug level otherwise
            LOGGER_LEVEL = "INFO";
          };

          # Upstream only sets ProtectHome and ProtectSystem, and watches fetch arbitrary pages
          serviceConfig = sandbox;
        };

        # Upstream turns on DNS for podman's default network for its browser containers, which clashes with AdGuard on port 53
        virtualisation.podman.defaultNetwork.settings = lib.mkOverride 99 { };

        # Expose changedetection.io via Caddy
        caddy.services.${cfg.subdomain}.port = cfg.port;

        # Monitor changedetection.io via uptime-kuma
        uptime-kuma.monitors.changedetection.port = cfg.port;

        # Create changedetection.io entry for homepage
        homepage.services."changedetection.io" = {
          icon = "changedetection.png";
          href = url;
          description = "Web page change alerts";
          ping = localUrl;
        };
      }

      (lib.mkIf config.ntfy.enable {
        ntfy.topics.changedetection.description = "Changes on web pages watched by changedetection.io.";

        # Send every watch's changes to ntfy, unless a watch sets its own notification URLs
        systemd.services.changedetection-io-notifications = {
          description = "Add ntfy to changedetection.io's notification URLs";
          wantedBy = [ "changedetection-io.service" ];
          partOf = [ "changedetection-io.service" ];
          after = [ "changedetection-io.service" ];
          serviceConfig = sandbox // {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = lib.getExe addNotificationScript;
            User = user;
            Group = group;
            TimeoutStartSec = 150;
          };
        };
      })
    ]
  );
}

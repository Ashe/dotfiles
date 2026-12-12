{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.ntfy;
  url = "https://${cfg.subdomain}.${config.server.domain}";
  localUrl = "http://127.0.0.1:${toString cfg.port}";

  topic = lib.types.strMatching "[-_A-Za-z0-9]{1,64}";
  topicNames = map (topic: topic.name) (lib.attrValues cfg.topics);

  # Lets ntfy-publish expand bare topic names to this server
  clientConfig = (pkgs.formats.yaml { }).generate "ntfy-client.yml" {
    default-host = localUrl;
  };

  publish = pkgs.writeShellApplication {
    name = "ntfy-publish";
    runtimeInputs = [ config.services.ntfy-sh.package ];
    text = ''
      exec ntfy publish --config ${clientConfig} "$@"
    '';
  };

  failedUnitsScript = pkgs.writeShellApplication {
    name = "ntfy-failed-units";
    runtimeInputs = [
      publish
      pkgs.coreutils
      pkgs.gawk
      pkgs.glibc.bin
      pkgs.systemd
    ];
    text = ''
      state="$RUNTIME_DIRECTORY/failed"
      current="$(mktemp)"
      touch "$state"

      systemctl list-units --state=failed --plain --no-legend --full \
        | awk '{ print $1 }' | LC_ALL=C sort > "$current"

      for unit in $(LC_ALL=C comm -13 "$state" "$current"); do
        # ntfy turns long or invalid UTF-8 bodies into attachments, and byte cuts can split characters
        logs="$(journalctl --unit "$unit" --lines 15 --output cat --no-pager | cut -c 1-300 | tail -c 3000 | { iconv -f UTF-8 -t UTF-8 -c 2>/dev/null || true; })"
        ntfy-publish --quiet --title "$unit failed" --priority high --tags rotating_light \
          --message "''${logs:-No logs}" ${cfg.topics.alerts.name}
      done

      for unit in $(LC_ALL=C comm -23 "$state" "$current"); do
        ntfy-publish --quiet --title "$unit recovered" --priority low --tags white_check_mark \
          --message "$unit is no longer failed" ${cfg.topics.alerts.name}
      done

      cp "$current" "$state"
    '';
  };
in
{
  options.ntfy = {
    enable = lib.mkEnableOption "ntfy, a push notification server";

    port = lib.mkOption {
      type = lib.types.port;
      default = config.server.defaultPorts.ntfy;
      description = "Port for the ntfy server.";
    };

    subdomain = lib.mkOption {
      type = lib.types.str;
      default = "ntfy";
      description = "Subdomain to access ntfy at.";
    };

    url = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = url;
      defaultText = lib.literalExpression ''"https://''${config.ntfy.subdomain}.''${config.server.domain}"'';
      description = "URL ntfy is served at, which phones and desktops subscribe to.";
    };

    topics = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule (
          { name, ... }:
          {
            options = {
              name = lib.mkOption {
                type = topic;
                default = "${config.networking.hostName}-${name}";
                defaultText = lib.literalExpression ''"''${config.networking.hostName}-<name>"'';
                description = "Name of the topic on the server, which modules publish to.";
              };

              description = lib.mkOption {
                type = lib.types.uniq lib.types.str;
                description = "What the topic is for. Only one module can register a topic, so a second registration fails to evaluate.";
              };
            };
          }
        )
      );
      default = { };
      description = ''
        Topics on this server, which any module can register and publish to with `ntfy-publish ''${config.ntfy.topics.<name>.name}`.
        `alerts` is always registered, for anything that needs attention. Desktops with the home module subscribe to every registered topic.
      '';
    };

    failedUnits.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Whether to send a notification when a systemd unit fails, with its latest logs, and when it recovers.";
    };

    publish = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = publish;
      defaultText = lib.literalMD "a wrapper around `ntfy publish`";
      description = "`ntfy-publish`, which runs `ntfy publish` against this server, so modules can send to a bare topic name.";
    };
  };

  config = lib.mkIf cfg.enable {

    assertions = [
      {
        assertion = lib.allUnique topicNames;
        message = "ntfy: more than one topic is named ${
          lib.concatStringsSep ", " (
            lib.unique (lib.filter (n: lib.count (m: m == n) topicNames > 1) topicNames)
          )
        }, so their messages would mix";
      }
      # Reading every description also makes a topic registered by two modules fail here
      {
        assertion = lib.all (topic: topic.description != "") (lib.attrValues cfg.topics);
        message = "ntfy: every topic needs a description";
      }
    ];

    ntfy.topics.alerts.description = "Anything that needs attention, such as failed units and services going down.";

    # Enable ntfy, which pushes notifications to phones and desktops
    services.ntfy-sh = {
      enable = true;
      settings = {
        base-url = url;
        listen-http = "127.0.0.1:${toString cfg.port}";
        behind-proxy = true;
        # Phones off the LAN for a while still catch up on alerts
        cache-duration = "72h";
      };
    };

    environment.systemPackages = [ publish ];

    # Notify about failed units
    systemd.services.ntfy-failed-units = lib.mkIf cfg.failedUnits.enable {
      description = "Notify about failed systemd units";
      after = [ "ntfy-sh.service" ];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = lib.getExe failedUnitsScript;
        DynamicUser = true;
        SupplementaryGroups = [ "systemd-journal" ];
        # Kept in /run so failures from before a reboot aren't reported as recovered
        RuntimeDirectory = "ntfy-failed-units";
        RuntimeDirectoryPreserve = true;
      };
    };
    systemd.timers.ntfy-failed-units = lib.mkIf cfg.failedUnits.enable {
      wantedBy = [ "timers.target" ];
      timerConfig.OnCalendar = "*:0/2";
    };

    # Expose ntfy via caddy
    caddy.services.${cfg.subdomain}.port = cfg.port;

    # Monitor ntfy via uptime-kuma
    uptime-kuma.monitors.ntfy = {
      port = cfg.port;
      path = "/v1/health";
    };

    # Send uptime-kuma's alerts to ntfy
    uptime-kuma.notifications.ntfy.config = {
      type = "ntfy";
      ntfyserverurl = localUrl;
      ntfytopic = cfg.topics.alerts.name;
      ntfyPriority = 4;
      ntfyAuthenticationMethod = "none";
    };

    # Create ntfy entry for homepage
    homepage.services.ntfy = {
      icon = "ntfy.png";
      href = url;
      description = "Push notifications";
      ping = "${localUrl}/v1/health";
    };
  };
}

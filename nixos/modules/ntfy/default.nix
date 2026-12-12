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

  host = config.networking.hostName;
  revision = builtins.substring 0 12 (
    if config.system.configurationRevision == null then
      "unknown"
    else
      config.system.configurationRevision
  );

  # Baking the revision in changes the script every commit, so a switch restarts the unit and it reports the switch
  lifecycleScript = pkgs.writeShellApplication {
    name = "ntfy-lifecycle";
    runtimeInputs = [
      publish
      pkgs.coreutils
      pkgs.systemd
    ];
    text = ''
      state="$STATE_DIRECTORY"
      boot_id="$(cat /proc/sys/kernel/random/boot_id)"

      # Retries while ntfy is still starting, but gives up quickly on a hung server so boot and switches never stall
      send() {
        local topic="$1" priority="$2" tags="$3" title="$4" message="$5"
        local deadline=$((SECONDS + 20)) timeouts=0 status
        while ((SECONDS < deadline)); do
          status=0
          timeout 5 ntfy-publish --quiet --priority "$priority" --tags "$tags" \
            --title "$title" --message "$message" "$topic" || status=$?
          if ((status == 0)); then
            return 0
          elif ((status == 124)); then
            timeouts=$((timeouts + 1))
            ((timeouts < 2)) || break
          fi
          sleep 1
        done
        echo "Couldn't send \"$title\" to ntfy" >&2
      }

      # NTFY_LIFECYCLE_EVENT lets tests pick the event, since boots and shutdowns can't be faked
      event() {
        if [[ -n "''${NTFY_LIFECYCLE_EVENT:-}" ]]; then
          echo "$NTFY_LIFECYCLE_EVENT"
        elif [[ "$1" == start ]]; then
          # multi-user.target waits for this unit, so it's only active already when a switch restarts it
          if systemctl is-active --quiet multi-user.target; then echo switch; else echo boot; fi
        else
          local system jobs
          system="$(systemctl is-system-running || true)"
          if [[ "$system" != stopping ]]; then
            echo none
            return
          fi
          jobs="$(systemctl list-jobs --no-legend --plain || true)"
          if [[ "$jobs" == *reboot.target* || "$jobs" == *kexec.target* ]]; then echo reboot; else echo poweroff; fi
        fi
      }

      running="Running ${revision} on kernel $(uname -r)"

      ev="$(event "$1")"
      case "$ev" in
        boot)
          # The previous boot was clean if its shutdown left a marker naming it
          if [[ ! -e "$state/boot-id" ]] || [[ -e "$state/clean-shutdown" && "$(cat "$state/clean-shutdown")" == "$(cat "$state/boot-id")" ]]; then
            send ${cfg.topics.system.name} default arrow_up "${host} started" "$running"
          else
            send ${cfg.topics.alerts.name} high warning "${host} started after an unclean shutdown" \
              "It may have lost power or crashed. $running"
          fi
          # Soft reboots keep the boot ID, so a leftover marker would hide a later crash
          rm -f "$state/clean-shutdown"
          echo "$boot_id" > "$state/boot-id"
          ;;
        switch)
          echo "$boot_id" > "$state/boot-id"
          message="Now on ${revision}"
          for file in kernel initrd kernel-modules; do
            if [[ -e /run/booted-system/$file && "$(readlink -f /run/booted-system/$file)" != "$(readlink -f /run/current-system/$file)" ]]; then
              message="$message"$'\n'"Reboot needed to use the new kernel"
              break
            fi
          done
          send ${cfg.topics.system.name} low arrows_counterclockwise "${host} switched" "$message"
          ;;
        reboot | poweroff)
          echo "$boot_id" > "$state/clean-shutdown"
          if [[ "$ev" == reboot ]]; then
            send ${cfg.topics.system.name} default arrow_down "${host} is rebooting" "Was running ${revision}"
          else
            send ${cfg.topics.system.name} default arrow_down "${host} is shutting down" "Was running ${revision}"
          fi
          ;;
        none)
          # Stopped outside a shutdown, such as by a rollback, so the next boot can't know whether this boot ended cleanly
          rm -f "$state/boot-id"
          ;;
      esac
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

    lifecycle.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Whether to send a notification when the host boots, shuts down, reboots or is switched, and an alert when it boots after an unclean shutdown.";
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

    ntfy.topics.system = lib.mkIf cfg.lifecycle.enable {
      description = "When the host boots, shuts down, reboots or is switched.";
    };

    # Notify when the host boots, shuts down or switches
    systemd.services.ntfy-lifecycle = lib.mkIf cfg.lifecycle.enable {
      description = "Notify when the host boots, shuts down or switches";
      wantedBy = [ "multi-user.target" ];
      wants = [ "network-online.target" ];
      # Stopping before these at shutdown lets the notice reach phones and desktops
      after = [
        "network-online.target"
        "ntfy-sh.service"
        "caddy.service"
        "dbus.service"
        "tailscaled.service"
      ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${lib.getExe lifecycleScript} start";
        ExecStop = "${lib.getExe lifecycleScript} stop";
        DynamicUser = true;
        StateDirectory = "ntfy-lifecycle";
        TimeoutStartSec = 30;
        TimeoutStopSec = 30;
      };
    };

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

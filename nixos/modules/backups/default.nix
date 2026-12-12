{
  config,
  lib,
  pkgs,
  utils,
  ...
}:

let
  cfg = config.backups;
  url = "https://${cfg.ui.subdomain}.${config.server.domain}";
  hasPassword = config.secrets.available ? restic-password;
  hasAppSecret = config.secrets.available ? zerobyte-app-secret;
  uiEnabled = cfg.ui.enable && hasAppSecret;
  provisioned = uiEnabled && hasPassword && cfg.ui.organizationId != null;
  passwordFile = config.sops.secrets.restic-password.path;

  # Zerobyte holds repository locks while someone browses, so wait them out instead of failing
  retryLock = "--retry-lock 10m";

  # Zerobyte only opens the repositories restic writes, and leaves checks to the restic jobs
  provisioning = pkgs.writeText "zerobyte-provisioning.json" (
    builtins.toJSON {
      version = 1;
      repositories = lib.mapAttrsToList (name: repo: {
        id = name;
        inherit name;
        organizationId = cfg.ui.organizationId;
        backend = "local";
        autoCheckEnabled = false;
        config = {
          backend = "local";
          inherit (repo) path;
          isExistingRepository = true;
          # Zerobyte reads file:// secrets from /run/secrets, where sops-nix puts this key
          customPassword = "file://restic-password";
        };
      }) cfg.repositories;
      volumes = [ ];
    }
  );

  repoNames = lib.attrNames cfg.repositories;

  # One backup job for every repository a service goes to, leaving unknown names to the assertion
  jobs = lib.concatLists (
    lib.mapAttrsToList (
      service: settings:
      map (repo: {
        name = "${service}-${repo}";
        inherit service settings repo;
      }) (lib.filter (repo: cfg.repositories ? ${repo}) settings.repositories)
    ) cfg.services
  );
  jobNames = map (job: job.name) jobs;
  initUnit = repo: "restic-init-${repo}.service";

  # Every timer-driven restic unit, with how the report names it
  reportUnits =
    map (job: "restic-backups-${job.name}") jobs ++ map (repo: "restic-backups-${repo}") repoNames;
  reportLabels =
    map (job: "${job.service} → ${job.repo}") jobs
    ++ map (repo: "${repo} forget, prune and check") repoNames;

  # Kuma's push URL is only reachable from the LAN, so a token in the store is fine
  heartbeatToken = builtins.substring 0 32 (
    builtins.hashString "sha256" "${config.networking.hostName}-backups-heartbeat"
  );

  report = pkgs.writeShellApplication {
    name = "backups-report";
    runtimeInputs = [
      config.ntfy.publish
      pkgs.coreutils
      pkgs.curl
      pkgs.systemd
    ];
    text = ''
      units=(${lib.escapeShellArgs reportUnits})
      labels=(${lib.escapeShellArgs reportLabels})
      healthy=true
      lines=()

      epoch() {
        local value="''${1#@}"
        case "$value" in
          "" | *[!0-9]*) echo "" ;;
          *) echo "$value" ;;
        esac
      }

      boot="$(epoch "$(systemctl show -P UserspaceTimestamp --timestamp=unix)")"

      for i in "''${!units[@]}"; do
        unit="''${units[$i]}"
        trigger="$(epoch "$(systemctl show -P LastTriggerUSec --timestamp=unix "$unit.timer")")"
        start="$(epoch "$(systemctl show -P ExecMainStartTimestamp --timestamp=unix "$unit.service")")"
        result="$(systemctl show -P Result "$unit.service")"

        if [ -z "$trigger" ]; then
          status="not due yet"
        # Systemd forgets when units ran at reboot, but timers remember when they fired
        elif [ -z "$start" ] && [ -n "$boot" ] && [ "$trigger" -lt "$boot" ]; then
          status="ran before the last reboot"
        # A unit whose dependencies failed, such as a missing mount, keeps its last Result but never starts
        elif [ -z "$start" ] || [ "$start" -lt "$trigger" ]; then
          status="didn't run"
          healthy=false
        elif [ "$result" != success ]; then
          status="failed ($result)"
          healthy=false
        else
          status="OK at $(date -d "@$start" +%H:%M)"
        fi
        lines+=("''${labels[$i]}: $status")
      done

      message="$(printf '%s\n' "''${lines[@]}")"

      if [ "$healthy" = true ]; then
        ${lib.optionalString config.uptime-kuma.enable ''
          # Ping before publishing, so an ntfy outage doesn't also look like missing backups
          curl -fsS --max-time 10 -o /dev/null \
            "http://127.0.0.1:${toString config.uptime-kuma.port}/api/push/${heartbeatToken}?status=up&msg=OK" \
            || echo "Couldn't reach Uptime Kuma's push monitor" >&2
        ''}
        ntfy-publish --quiet --title "Backups OK" --priority low --tags white_check_mark \
          --message "$message" ${config.ntfy.topics.backups.name}
      else
        ntfy-publish --quiet --title "Backups need attention" --priority high --tags warning \
          --message "$message" ${config.ntfy.topics.backups.name}
      fi
    '';
  };
in
{
  options.backups = {
    enable = lib.mkEnableOption "restic backups of service state";

    repositories = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule {
          options.path = lib.mkOption {
            type = lib.types.str;
            description = "Local path of the restic repository. Backups wait for the mounts it needs.";
          };
        }
      );
      default = { };
      example = {
        root.path = "/var/backups/restic";
      };
      description = ''
        Restic repositories. Each service gets its own backup in every
        repository it lists, so they stay independent. Every night at 05:00
        each repository forgets old snapshots, keeping 7 daily, 4 weekly and
        12 monthly per service, and checks itself. A removed service's newest
        snapshots stay until deleted by hand.
      '';
    };

    services = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            paths = lib.mkOption {
              type = lib.types.nonEmptyListOf lib.types.str;
              description = "Paths to back up.";
            };

            exclude = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              default = [ ];
              description = "Restic exclude patterns.";
            };

            repositories = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              default = repoNames;
              defaultText = lib.literalExpression "lib.attrNames config.backups.repositories";
              description = "Names from `backups.repositories` to back up to.";
            };

            schedule = lib.mkOption {
              type = lib.types.str;
              default = "03:30";
              example = "hourly";
              description = "When to back up, as a systemd calendar expression. Missed runs happen at the next boot.";
            };
          };
        }
      );
      default = { };
      example = {
        opentodo.paths = [ "/var/lib/opentodo/backups" ];
      };
      description = "Services to back up, each into its own snapshots tagged with its name. Service modules add their own.";
    };

    ui = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Whether to run Zerobyte to browse and restore snapshots.";
      };

      subdomain = lib.mkOption {
        type = lib.types.str;
        default = "backups";
        description = "Subdomain to access Zerobyte at.";
      };

      port = lib.mkOption {
        type = lib.types.port;
        default = config.server.defaultPorts.zerobyte;
        description = "Port for the Zerobyte web UI.";
      };

      organizationId = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "Zerobyte organization to add the repositories to, from Settings → Organization after the first sign-in. null leaves them to be added by hand.";
      };
    };
  };

  config = lib.mkMerge [
    {
      warnings =
        lib.optional (!cfg.enable && cfg.services != { })
          "backups: ${lib.concatStringsSep ", " (lib.attrNames cfg.services)} asked to be backed up, but backups.enable is off";
    }

    (lib.mkIf cfg.enable (
      lib.mkMerge [
        {
          assertions = [
            {
              assertion = cfg.repositories != { };
              message = "backups: set at least one of backups.repositories";
            }
            {
              assertion = lib.allUnique (repoNames ++ jobNames);
              message = "backups: a <service>-<repository> job name clashes with another job or repository name";
            }
          ]
          ++ lib.mapAttrsToList (service: settings: {
            assertion = lib.all (repo: cfg.repositories ? ${repo}) settings.repositories;
            message = "backups.services.${service}.repositories names a repository that backups.repositories doesn't define";
          }) cfg.services;

          warnings =
            lib.optional (
              !hasPassword
            ) "backups: nothing is backed up until restic-password is in the host's secrets file"
            ++ lib.optional (
              cfg.ui.enable && !hasAppSecret
            ) "backups: Zerobyte stays off until zerobyte-app-secret is in the host's secrets file";
        }

        (lib.mkIf hasPassword {
          services.restic.backups =
            # Repository upkeep, with no paths so it only forgets, prunes and checks
            lib.mapAttrs (_: repo: {
              repository = repo.path;
              inherit passwordFile;
              pruneOpts = [
                retryLock
                "--group-by host,tags"
                "--keep-daily 7"
                "--keep-weekly 4"
                "--keep-monthly 12"
              ];
              checkOpts = [ retryLock ];
              timerConfig = {
                OnCalendar = "05:00";
                Persistent = true;
              };
            }) cfg.repositories
            // lib.listToAttrs (
              map (
                job:
                lib.nameValuePair job.name {
                  repository = cfg.repositories.${job.repo}.path;
                  inherit passwordFile;
                  inherit (job.settings) paths exclude;
                  extraBackupArgs = [
                    retryLock
                    "--tag ${utils.escapeSystemdExecArg job.service}"
                  ];
                  timerConfig = {
                    OnCalendar = job.settings.schedule;
                    Persistent = true;
                  };
                }
              ) jobs
            );

          systemd.services =
            # Several jobs initialising a new repository at once could leave it with mismatched keys
            lib.mapAttrs' (
              name: repo:
              lib.nameValuePair "restic-init-${name}" {
                description = "Initialise the ${name} restic repository";
                unitConfig.RequiresMountsFor = [ repo.path ];
                environment = {
                  RESTIC_REPOSITORY = repo.path;
                  RESTIC_PASSWORD_FILE = passwordFile;
                };
                path = [ pkgs.restic ];
                script = ''
                  restic --no-cache cat config --no-lock > /dev/null || {
                    status=$?
                    if [ "$status" -eq 10 ]; then
                      restic --no-cache init
                    else
                      exit "$status"
                    fi
                  }
                '';
                # Jobs start it on every run, so a moved or deleted repository is set up again
                serviceConfig.Type = "oneshot";
              }
            ) cfg.repositories
            // lib.mapAttrs' (
              name: repo:
              lib.nameValuePair "restic-backups-${name}" {
                unitConfig.RequiresMountsFor = [ repo.path ];
                wants = [ (initUnit name) ];
                # Prune locks the repository, so it waits for backups that start alongside it, such as catch-up runs at boot
                after = [
                  (initUnit name)
                ]
                ++ map (job: "restic-backups-${job.name}.service") (lib.filter (job: job.repo == name) jobs);
              }
            ) cfg.repositories
            // lib.listToAttrs (
              map (
                job:
                lib.nameValuePair "restic-backups-${job.name}" {
                  unitConfig.RequiresMountsFor = [ cfg.repositories.${job.repo}.path ] ++ job.settings.paths;
                  wants = [ (initUnit job.repo) ];
                  after = [ (initUnit job.repo) ];
                }
              ) jobs
            );
        })

        (lib.mkIf (hasPassword && config.ntfy.enable) {

          ntfy.topics.backups.description = "Nightly backup reports, whether they went fine or not.";

          # Report on the night's backups once maintenance is done
          systemd.services.backups-report = {
            description = "Report on restic backups through ntfy";
            after = map (unit: "${unit}.service") reportUnits;
            serviceConfig = {
              Type = "oneshot";
              ExecStart = lib.getExe report;
              DynamicUser = true;
            };
          };
          systemd.timers.backups-report = {
            wantedBy = [ "timers.target" ];
            timerConfig = {
              OnCalendar = "06:00";
              Persistent = true;
            };
          };

          # Alert when the report goes missing, such as when the timers never fired
          uptime-kuma.monitors.backups = {
            type = "push";
            pushToken = heartbeatToken;
            # A day plus slack, since slow maintenance or catch-up runs delay the report
            interval = 30 * 60 * 60;
          };
        })

        (lib.mkIf uiEnabled {
          sops.secrets = {
            zerobyte-app-secret.restartUnits = [ "zerobyte.service" ];
            restic-password.restartUnits = lib.mkIf provisioned [ "zerobyte.service" ];
          };

          services.zerobyte = {
            enable = true;

            # Repositories are root's, and in-place restores must give files back their owners
            user = "root";
            group = "root";

            appSecretFile = config.sops.secrets.zerobyte-app-secret.path;
            provisioningFile = lib.mkIf provisioned provisioning;
            settings = {
              BASE_URL = url;
              PORT = cfg.ui.port;
              TRUST_PROXY = true;
            };
          };

          # Upstream bounds it to CAP_SYS_ADMIN, which would leave root unable to read or restore service state
          systemd.services.zerobyte.serviceConfig.CapabilityBoundingSet = [
            "CAP_CHOWN"
            "CAP_DAC_OVERRIDE"
            "CAP_DAC_READ_SEARCH"
            "CAP_FOWNER"
            "CAP_FSETID"
          ];

          # Expose Zerobyte via Caddy
          caddy.services.${cfg.ui.subdomain}.port = cfg.ui.port;

          # Monitor Zerobyte via uptime-kuma
          uptime-kuma.monitors.zerobyte.port = cfg.ui.port;

          # Create Zerobyte entry for homepage
          homepage.services.Zerobyte = {
            icon = "mdi-backup-restore";
            description = "Browse and restore backups";
            href = url;
            ping = "http://127.0.0.1:${toString cfg.ui.port}";
          };
        })
      ]
    ))
  ];
}

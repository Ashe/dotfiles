{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.backups;
  url = "https://${cfg.ui.subdomain}.${config.server.domain}";
  hasPassword = config.secrets.available ? restic-password;
  hasAppSecret = config.secrets.available ? zerobyte-app-secret;
  uiEnabled = cfg.ui.enable && hasAppSecret;
  provisioned = uiEnabled && hasPassword && cfg.ui.organizationId != null;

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
in
{
  options.backups = {
    enable = lib.mkEnableOption "nightly restic backups of service state";

    paths = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Paths to back up. Service modules append their own state.";
    };

    exclude = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Restic exclude patterns. Service modules append their own.";
    };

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
      description = "Restic repositories. Each gets its own full backup of `backups.paths`, so they stay independent.";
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

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        assertions = [
          {
            assertion = cfg.repositories != { };
            message = "backups: set at least one of backups.repositories";
          }
        ];

        warnings =
          lib.optional (
            !hasPassword
          ) "backups: nothing is backed up until restic-password is in the host's secrets file"
          ++ lib.optional (
            cfg.ui.enable && !hasAppSecret
          ) "backups: Zerobyte stays off until zerobyte-app-secret is in the host's secrets file";
      }

      (lib.mkIf hasPassword {
        services.restic.backups = lib.mapAttrs (_: repo: {
          repository = repo.path;
          passwordFile = config.sops.secrets.restic-password.path;
          initialize = true;
          inherit (cfg) paths exclude;
          extraBackupArgs = [ retryLock ];
          pruneOpts = [
            retryLock
            "--keep-daily 7"
            "--keep-weekly 4"
            "--keep-monthly 12"
          ];
          checkOpts = [ retryLock ];
          timerConfig = {
            OnCalendar = "03:30";
            Persistent = true;
          };
        }) cfg.repositories;

        # One repository at a time, so services a backup stops are never stopped twice at once
        systemd.services = lib.listToAttrs (
          lib.imap0 (
            i: name:
            lib.nameValuePair "restic-backups-${name}" {
              unitConfig.RequiresMountsFor = [ cfg.repositories.${name}.path ];
              after = lib.optional (i > 0) "restic-backups-${lib.elemAt repoNames (i - 1)}.service";
            }
          ) repoNames
        );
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
  );
}

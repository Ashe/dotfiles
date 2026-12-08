{
  config,
  lib,
  pkgs,
  ...
}:

{
  options.forgejo = {
    enable = lib.mkOption {
      type = lib.types.nullOr (
        lib.types.enum [
          "local"
          "public"
        ]
      );
      default = null;
    };

    appName = lib.mkOption {
      type = lib.types.str;
      default = "Forgejo";
      description = "Display name shown in the Forgejo UI and emails.";
    };

    subdomain = lib.mkOption {
      type = lib.types.str;
      default = "forge";
      description = "Subdomain to access forgejo at.";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = config.server.defaultPorts.forgejo;
      description = "Port for the Forgejo web UI.";
    };

    user = lib.mkOption {
      type = lib.types.str;
      default = "git";
      description = ''
        User/Group to own the service.
        Doubles as ssh user user@forgejo.domain.
      '';
    };
  };

  config = lib.mkIf (config.forgejo.enable != null) {

    # Create forgejo user
    users.users.${config.forgejo.user} = {
      isSystemUser = true;
      group = config.forgejo.user;
      home = "/var/lib/forgejo";
      shell = pkgs.bash; # needs a real shell — the forced SSH command runs via `shell -c ...`
    };
    users.groups.${config.forgejo.user} = { };

    # Set up forgejo
    services.forgejo = {
      enable = true;

      # Allow for git@forge.domain ssh
      user = config.forgejo.user;
      group = config.forgejo.user;

      # Use SQLite for simplicity; swap to "postgres" if you need scale.
      database.type = "sqlite3";

      settings = {
        DEFAULT.APP_NAME = config.forgejo.appName;

        server =
          let
            domain =
              if config.forgejo.enable == "public" then config.server.publicDomain else config.server.domain;
            forgejoHost = "${config.forgejo.subdomain}.${domain}";
          in
          {
            # Tell Forgejo what domain it lives on so clone URLs are correct
            DOMAIN = "${forgejoHost}";
            ROOT_URL = "https://${forgejoHost}";

            # Bind HTTP to loopback only
            HTTP_ADDR = "127.0.0.1";
            HTTP_PORT = config.forgejo.port;

            # Allow ssh connections using regular ssh port
            START_SSH_SERVER = false;
            SSH_CREATE_AUTHORIZED_KEYS_FILE = false;
            SSH_PORT = config.ssh.local.port;
            SSH_USER = config.forgejo.user;
          };

        # Disable public registration entirely.
        # New accounts must be created by an admin or via invite links.
        service.DISABLE_REGISTRATION = true;

        # Forgejo Actions (CI runner) disabled by default — opt in
        # deliberately once the instance is stable.
        actions.ENABLED = false;

        log = {
          LEVEL = "Info";
          MODE = "console";
        };
      };
    };

    # Ensure that app.ini is writeable
    systemd.services.forgejo.serviceConfig.ExecStartPre = [
      "+${pkgs.coreutils}/bin/chmod 640 /var/lib/forgejo/custom/conf/app.ini"
    ];

    # Ensure credentials are accessible
    sops.templates.forgejo-credentials =
      lib.mkIf
        (lib.all (k: config.secrets.available ? ${k}) [
          "forgejo-admin-email"
          "forgejo-admin-password"
          "forgejo-admin-username"
        ])
        {
          mode = "0444";
          content = lib.concatMapStrings (line: line + "\n") [
            "EMAIL=${config.sops.placeholder.forgejo-admin-email}"
            "USER=${config.sops.placeholder.forgejo-admin-username}"
            "PASSWORD=${config.sops.placeholder.forgejo-admin-password}"
          ];
        };
    sops.secrets.forgejo-credentials = lib.mkIf (config.secrets.available ? forgejo-credentials) {
      mode = "0444";
    };

    # Create default admin account
    systemd.services.forgejo.preStart = lib.mkIf (config.secrets.available ? forgejo-credentials) (
      lib.mkAfter (
        let
          adminCmd = "${lib.getExe config.services.forgejo.package} admin user";
          credentials = config.sops.secrets.forgejo-credentials.path;
          extractKey = key: "$(grep '^${key}=' ${credentials} | cut -d'=' -f2- | tr -d '\n')";
        in
        ''
          ${adminCmd} create --admin \
              --email ${extractKey "EMAIL"} \
              --username ${extractKey "USER"} \
              --password ${extractKey "PASSWORD"} \
              || true
        ''
      )
    );

    # Create a wrapper around the forgejo package to allow for ssh
    # bin/forgejo is a makeWrapper script and wrappers must target an ELF, so use the
    # unwrapped binary; `forgejo keys` doesn't need the PATH entries the script adds
    security.wrappers.forgejo-keys = {
      source = "${config.services.forgejo.package}/bin/.forgejo-wrapped";
      owner = "root";
      group = "root";
      permissions = "u+rx,g+rx,o+rx";
    };

    # Register forgejo with ssh module
    ssh.local.services.${config.forgejo.user} = {
      authorizedKeysCommand =
        let
          user = config.forgejo.user;
        in
        "/run/wrappers/bin/forgejo-keys keys -c /var/lib/forgejo/custom/conf/app.ini -e ${user} -u %u -t %t -k %k";
    };

    # Expose Forgejo via Caddy
    caddy.services.${config.forgejo.subdomain} = {
      port = config.forgejo.port;
      public = config.forgejo.enable == "public";
    };

    # Monitor Forgejo HTTP availability via uptime-kuma
    uptime-kuma.monitors.forgejo.port = config.forgejo.port;

    # CrowdSec — parse Forgejo's systemd journal for threats.
    # No official Forgejo collection exists; the journald acquisition
    # combined with the Caddy collection covers HTTP-layer attacks.
    crowdsec.acquisitions.forgejo = {
      journalmatch = "_SYSTEMD_UNIT=forgejo.service";
      type = "syslog";
    };

    # Create Forgejo entry for homepage
    homepage.services.Forgejo = {
      icon = "forgejo.png";
      description = "Software forge";
      href =
        if config.forgejo.enable == "public" then
          "https://${config.forgejo.subdomain}.${config.server.publicDomain}"
        else
          "https://${config.forgejo.subdomain}.${config.server.domain}";
      ping = "https://127.0.0.1:${toString config.forgejo.port}";
    };
  };
}

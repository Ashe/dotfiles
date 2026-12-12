{
  config,
  lib,
  pkgs,
  inputs,
  ...
}:

let
  cfg = config.ntfy;

  topic = lib.types.strMatching "[-_A-Za-z0-9]{1,64}";

  # Every NixOS configuration in this flake that runs an ntfy server, with the topics its modules registered
  discovered = lib.mapAttrs (_: host: {
    inherit (host.config.ntfy) url;
    topics = map (topic: topic.name) (lib.attrValues host.config.ntfy.topics);
  }) (lib.filterAttrs (_: host: host.config.ntfy.enable or false) inputs.self.nixosConfigurations);

  servers = lib.attrValues cfg.servers;

  notify = pkgs.writeShellApplication {
    name = "ntfy-notify";
    runtimeInputs = [ pkgs.libnotify ];
    text = ''
      case "''${NTFY_PRIORITY:-3}" in
        1 | 2) urgency=low ;;
        5) urgency=critical ;;
        *) urgency=normal ;;
      esac
      # Notification daemons read the body as markup, so logs with < or & would garble
      body="''${NTFY_MESSAGE:-}"
      body="''${body//&/\&amp;}"
      body="''${body//</\&lt;}"
      body="''${body//>/\&gt;}"
      notify-send --app-name=ntfy --urgency="$urgency" "''${NTFY_TITLE:-$NTFY_TOPIC}" "$body"
    '';
  };

  clientConfig = (pkgs.formats.yaml { }).generate "ntfy-client.yml" (
    {
      subscribe = lib.concatMap (
        server:
        map (topic: {
          topic = "${server.url}/${topic}";
          command = lib.getExe notify;
        }) server.topics
      ) servers;
    }
    # Without a default host, publishing to a bare topic would go to the public ntfy.sh
    // lib.optionalAttrs (cfg.defaultServer != null) {
      default-host = cfg.servers.${cfg.defaultServer}.url;
    }
  );
in
{
  options.ntfy = {
    enable = lib.mkEnableOption "desktop notifications from ntfy";

    package = lib.mkPackageOption pkgs "ntfy-sh" { };

    servers = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            url = lib.mkOption {
              type = lib.types.str;
              description = "URL of the ntfy server.";
            };

            topics = lib.mkOption {
              type = lib.types.listOf topic;
              description = "Topics on the server to show as desktop notifications.";
            };
          };
        }
      );
      default = discovered;
      defaultText = lib.literalMD "every NixOS configuration in this flake with `ntfy.enable`, and every topic registered there";
      description = "ntfy servers to subscribe to, by name.";
    };

    defaultServer = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default =
        if lib.length (lib.attrNames cfg.servers) == 1 then lib.head (lib.attrNames cfg.servers) else null;
      defaultText = lib.literalMD "the only server in `ntfy.servers`, if there is just one";
      description = "Name of the server in `ntfy.servers` that `ntfy publish` sends bare topic names to.";
    };
  };

  config = lib.mkIf cfg.enable {

    assertions = [
      {
        assertion = pkgs.stdenv.hostPlatform.isLinux;
        message = "ntfy: desktop notifications need systemd and notify-send, so they only work on Linux";
      }
      {
        assertion = servers != [ ];
        message = "ntfy: no NixOS configuration in this flake enables ntfy, so set ntfy.servers to choose what to subscribe to";
      }
      {
        assertion = cfg.defaultServer == null || cfg.servers ? ${cfg.defaultServer};
        message = "ntfy: ntfy.defaultServer names a server that isn't in ntfy.servers";
      }
      {
        assertion = lib.length servers <= 1 || cfg.defaultServer != null;
        message = "ntfy: with several servers, set ntfy.defaultServer so `ntfy publish` doesn't fall back to the public ntfy.sh";
      }
    ];

    home.packages = [ cfg.package ];

    # Lets ntfy publish and subscribe from the shell use the same server
    xdg.configFile."ntfy/client.yml".source = clientConfig;

    # Show ntfy messages as desktop notifications
    systemd.user.services.ntfy-client = {
      Unit = {
        Description = "Desktop notifications from ntfy";
        After = [ "graphical-session.target" ];
        PartOf = [ "graphical-session.target" ];
      };
      Service = {
        # The store path changes with the config, so a switch restarts the client
        ExecStart = "${lib.getExe' cfg.package "ntfy"} subscribe --config ${clientConfig} --from-config";
        Restart = "always";
        RestartSec = 30;
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };
  };
}

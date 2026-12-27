{
  config,
  lib,
  pkgs,
  inputs,
  ...
}:

let
  cfg = config.mira;
  home = config.users.users.${cfg.user}.home;

  configDir = "${home}/.config/mira";
  stateDir = "${home}/.local/state/mira";
  tokenFile = "${configDir}/t3code.token";
  cleanupTokenFile = "${configDir}/t3code-cleanup.token";
  configFile = (pkgs.formats.yaml { }).generate "mira.yaml" cfg.settings;

  # Listen on every address only when the firewall lets someone in
  address = if cfg.allowedSources == [ ] then "127.0.0.1" else "0.0.0.0";

  # Mira reviews through T3 Code, so it waits for T3 Code and stops when T3 Code closes
  runner = pkgs.writeShellApplication {
    name = "mira-run";
    runtimeInputs = [
      cfg.package
      pkgs.curl
      pkgs.jq
      pkgs.coreutils
      pkgs.findutils
    ];
    text = ''
      # Use the user's own t3, which matches the T3 Code that's running
      PATH="$PATH:${home}/.nix-profile/bin:/etc/profiles/per-user/${cfg.user}/bin"
      endpoint=${lib.escapeShellArg cfg.t3code.endpoint}
      t3_up() { curl -s -o /dev/null --max-time 3 "$endpoint"; }

      until t3_up; do sleep 5; done
      echo "T3 Code is open, starting Mira"

      # Tokens last 30 days with no refresh, so swap in a fresh one weekly
      if [ ! -s ${tokenFile} ] || [ -n "$(find ${tokenFile} -mtime +6)" ]; then
        code=$(t3 auth pairing create --ttl 2m --label "Mira" --json | jq -r .credential)
        mira t3-auth --endpoint "$endpoint" --approval-code "$code" --access auto \
          --token-file ${tokenFile}.new >/dev/null
        mv ${tokenFile}.new ${tokenFile}
        echo "Renewed Mira's T3 Code token"
      fi

      # Deleting threads goes through T3 Code's WebSocket, which the MCP token can't reach
      renew_cleanup_token() {
        local issued session
        issued=$(t3 auth session issue --scope orchestration:read --scope orchestration:operate \
          --ttl 30d --subject mira-cleanup --label "Mira thread cleanup" --json) || return 1
        session=$(jq -re .sessionId <<<"$issued") || return 1
        jq -re .token <<<"$issued" >${cleanupTokenFile}.new || return 1
        mv ${cleanupTokenFile}.new ${cleanupTokenFile} || return 1

        # Revoke only once the new token is in place, so a failed renewal keeps the old one
        t3 auth session list --json \
          | jq -r --arg keep "$session" \
            '.[] | select(.subject == "mira-cleanup" and .sessionId != $keep) | .sessionId' \
          | while read -r old; do t3 auth session revoke "$old" >/dev/null || true; done
        return 0
      }

      # Without this token Mira still runs and settles its threads, so a failure must not stop it
      if [ ! -s ${cleanupTokenFile} ] || [ -n "$(find ${cleanupTokenFile} -mtime +6)" ]; then
        if renew_cleanup_token; then
          echo "Renewed Mira's T3 Code cleanup token"
        else
          rm -f ${cleanupTokenFile}.new
          echo "Could not renew Mira's T3 Code cleanup token, so finished threads are settled" >&2
        fi
      fi

      mira serve --host ${address} --port ${toString cfg.port} &
      pid=$!
      trap 'kill "$pid" 2>/dev/null; wait "$pid"' EXIT

      # Restart, renewing the token, once it is a week old even if T3 Code stays open
      while kill -0 "$pid" 2>/dev/null && t3_up && [ -z "$(find ${tokenFile} -mtime +6)" ]; do
        sleep 15
      done
      echo "T3 Code closed or the token is due for renewal, stopping Mira"
    '';
  };
in
{
  options.mira = {
    enable = lib.mkEnableOption "Mira, an AI PR reviewer that runs its reviews through T3 Code";

    user = lib.mkOption {
      type = lib.types.str;
      example = "ashe";
      description = "User whose T3 Code runs the reviews. Mira runs as them while their T3 Code is open, reading secrets from ~/.config/mira/env and keeping state in ~/.local/state/mira.";
    };

    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.callPackage ../../../packages/mira { src = inputs.mira-t3; };
      description = "The Mira package.";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = config.server.defaultPorts.mira;
      description = "Port for Mira's webhooks and dashboard.";
    };

    allowedSources = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "192.168.1.83" ];
      description = "IPv4 addresses the firewall lets reach Mira, such as a forge that sends webhooks. Empty keeps Mira on localhost.";
    };

    botName = lib.mkOption {
      type = lib.types.str;
      default = "mira";
      description = "Mira's account name on the forges, which it answers to in @mentions.";
    };

    forgejo.url = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "https://forge.lab";
      description = "Forgejo to review pull requests on, with MIRA_FORGEJO_TOKEN and MIRA_FORGEJO_WEBHOOK_SECRET in ~/.config/mira/env. null turns Forgejo off.";
    };

    t3code = {
      endpoint = lib.mkOption {
        type = lib.types.str;
        default = "http://127.0.0.1:${toString config.server.defaultPorts.t3code}/mcp";
        description = "T3 Code's MCP endpoint, which runs the reviews.";
      };

    };

    settings = lib.mkOption {
      type = (pkgs.formats.yaml { }).type;
      default = { };
      description = "Mira's deployment config, written to mira.yaml.";
    };
  };

  config = lib.mkIf cfg.enable {

    # Review through T3 Code with the token the runner keeps fresh
    mira.settings.llm = {
      provider = lib.mkDefault "t3code";
      t3code = {
        endpoint = lib.mkDefault cfg.t3code.endpoint;
        token_file = lib.mkDefault tokenFile;
        cleanup_token_file = lib.mkDefault cleanupTokenFile;

        # T3 Code hides threads with this tag, and their notifications, through hiddenThreadTags
        thread_tag = lib.mkDefault "mira_review";
      };
    };

    # Mira can't look up repo permissions without being a repo admin, so trust its own user's commands
    mira.settings.commands.allowed_users = lib.mkDefault [ cfg.user ];

    systemd.user.services.mira = {
      description = "Mira PR reviewer, while T3 Code is open";
      wantedBy = [ "default.target" ];
      unitConfig.ConditionUser = cfg.user;

      environment = {
        MIRA_CONFIG = "${configFile}";
        MIRA_INDEX_DIR = stateDir;

        # Mira otherwise asks Forgejo once at boot and falls back to miracodeai
        MIRA_BOT_NAME = cfg.botName;

        # Python's certifi ignores the system store, which holds lab's CA
        SSL_CERT_FILE = "/etc/ssl/certs/ca-certificates.crt";
        NIX_SSL_CERT_FILE = "/etc/ssl/certs/ca-certificates.crt";
      }
      // lib.optionalAttrs (cfg.forgejo.url != null) {
        MIRA_FORGEJO_BASE_URL = cfg.forgejo.url;
        MIRA_FORGEJO_API_URL = "${cfg.forgejo.url}/api/v1";
      };

      serviceConfig = {
        ExecStartPre = "${pkgs.coreutils}/bin/install -d -m 0700 ${configDir} ${stateDir}";
        ExecStart = lib.getExe runner;
        EnvironmentFile = "-${configDir}/env";
        UMask = "0077";

        # Go back to waiting for T3 Code whenever it closes or Mira stops
        Restart = "always";
        RestartSec = 5;
      };
    };

    # Let only the listed sources through, ahead of the firewall's final refuse
    networking.firewall.extraCommands = lib.concatMapStrings (source: ''
      iptables -I nixos-fw -p tcp -s ${source} --dport ${toString cfg.port} -j nixos-fw-accept
    '') cfg.allowedSources;

    environment.systemPackages = [ cfg.package ];
  };
}

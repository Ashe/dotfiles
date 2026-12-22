{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.agents;

  # Tells agents and the hook whether work landed, also after a squash or rebase merge
  landed = pkgs.writeShellApplication {
    name = "agents-landed";
    runtimeInputs = with pkgs; [
      coreutils
      git
      gnugrep
      gnused
      jujutsu
    ];
    text = builtins.readFile ./landed.sh;
  };

  # Harness-neutral hook script, with its tools pinned rather than taken from the agent's PATH
  hook = pkgs.writeShellApplication {
    name = "agents-hook";
    runtimeInputs = with pkgs; [
      coreutils
      gawk
      git
      gnugrep
      jq
      jujutsu
      landed
      nixfmt
    ];
    runtimeEnv = {
      AGENTS_HOOK_SPLIT = "${./split.awk}";
      AGENTS_HOOK_CHECK_REPOS = lib.concatStringsSep "\n" cfg.checkRepos;
      AGENTS_HOOK_NUDGE_REPOS = lib.concatStringsSep "\n" cfg.nudge.repos;
      AGENTS_HOOK_PROTECTED_BRANCHES = lib.concatStringsSep "\n" (
        lib.concatLists (
          lib.mapAttrsToList (repo: map (branch: "${repo}\t${branch}")) cfg.protectedBranches
        )
      );
      AGENTS_HOOK_TIDY_REPOS = lib.concatStringsSep "\n" cfg.tidy.repos;
      AGENTS_HOOK_KEEP_BOOKMARKS = lib.concatStringsSep "\n" cfg.tidy.keepBookmarks;
    };
    text = builtins.readFile ./hook.sh;
  };

  # opencode loads every file in its plugins folder
  opencodePlugin = pkgs.replaceVars ./opencode.ts { hook = lib.getExe hook; };

  # Codex trusts a hook by its definition, so a path that survives rebuilds keeps it trusted
  codexHooks =
    let
      command = {
        type = "command";
        command = "${config.home.profileDirectory}/bin/agents-hook codex";
      };
    in
    {
      PreToolUse = [
        {
          matcher = "^(Bash|apply_patch)$";
          hooks = [ command ];
        }
      ];
      PostToolUse = [
        {
          matcher = "^apply_patch$";
          hooks = [ command ];
        }
      ];
      Stop = [ { hooks = [ command ]; } ];
    };

  # Claude Code loads this as a personal plugin, which leaves settings.json alone
  claudePlugin =
    let
      json = pkgs.formats.json { };
      command = {
        type = "command";
        command = "${lib.getExe hook} claude";
      };
      manifest = json.generate "agents-plugin.json" {
        name = "agents";
        description = "Personal hooks for coding agents";
      };
      hooks = json.generate "agents-hooks.json" {
        hooks = {
          PreToolUse = [
            {
              matcher = "Bash|Monitor";
              hooks = [ command ];
            }
            {
              matcher = "Edit|MultiEdit|Write|NotebookEdit";
              hooks = [ command ];
            }
            {
              matcher = "Read|Grep";
              hooks = [ command ];
            }
          ];
          PostToolUse = [
            {
              matcher = "Edit|MultiEdit|Write";
              hooks = [ command ];
            }
          ];
          Stop = [ { hooks = [ command ]; } ];
        };
      };
    in
    pkgs.runCommand "agents-claude-plugin" { } ''
      install -Dm644 ${manifest} $out/.claude-plugin/plugin.json
      install -Dm644 ${hooks} $out/hooks/hooks.json
    '';

  # Links out of the store so skills and hooks dropped in the folder load without a switch
  experimentalPlugin =
    let
      manifest = (pkgs.formats.json { }).generate "experimental-plugin.json" {
        name = "experimental";
        description = "Ashe's local, uncommitted skills and hooks";
      };
    in
    pkgs.runCommand "agents-experimental-claude-plugin" { } ''
      install -Dm644 ${manifest} $out/.claude-plugin/plugin.json
      ln -s ${lib.escapeShellArg "${cfg.experimental.directory}/skills"} $out/skills
      ln -s ${lib.escapeShellArg "${cfg.experimental.directory}/hooks/claude"} $out/hooks
    '';
in
{
  options.agents = {
    enable = lib.mkEnableOption "personal hooks and skills for coding agents";
    skills = lib.mkOption {
      type = lib.types.attrsOf lib.types.path;
      default = lib.optionalAttrs (builtins.pathExists ./skills) (
        lib.mapAttrs (name: _: ./skills + "/${name}") (
          lib.filterAttrs (_: type: type == "directory") (builtins.readDir ./skills)
        )
      );
      description = "Skills to install for every agent harness, each a folder holding a SKILL.md";
    };
    experimental = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Whether every agent harness picks up the unmanaged skills and hooks in agents.experimental.directory";
      };
      directory = lib.mkOption {
        type = lib.types.str;
        default = "${config.xdg.dataHome}/agents";
        defaultText = lib.literalExpression ''"''${config.xdg.dataHome}/agents"'';
        description = "Unmanaged folder whose skills/<name>/SKILL.md every harness loads and whose hooks/claude/hooks.json Claude Code runs, as docs/experimental-skills.md in the dotfiles describes";
      };
    };
    checkRepos = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        "${config.home.homeDirectory}/.dotfiles"
        "${config.home.homeDirectory}/.dotfiles-*"
      ];
      description = "Repos, as shell globs, whose .agents/check the Stop hook runs after a session edited them";
    };
    nudge.repos = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = cfg.checkRepos;
      defaultText = lib.literalExpression "config.agents.checkRepos";
      description = "Repos, as shell globs, where a session's first change points the agent at the change skill and the repo's CONTRIBUTING.md";
    };
    protectedBranches = lib.mkOption {
      type = lib.types.attrsOf (lib.types.listOf lib.types.str);
      default = {
        "${config.home.homeDirectory}/.dotfiles" = [ "main" ];
        "${config.home.homeDirectory}/.dotfiles-*" = [ "main" ];
      };
      description = "Branches that agents never push to, move or delete in each repo, keyed by a shell glob of the repo's root, since changes reach them through pull requests";
    };
    tidy = {
      repos = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ "${config.home.homeDirectory}/.dotfiles" ];
        description = "Main checkouts whose leftover workspaces and bookmarks the Stop hook reports to sessions working in them";
      };
      keepBookmarks = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [
          "main"
          "dev"
        ];
        description = "Local bookmarks the Stop hook never reports as left behind";
      };
    };
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [

      # The workspace skill tells agents to run it
      { home.packages = [ landed ]; }

      # opencode and Codex read skills from ~/.agents/skills
      {
        home.file = lib.mapAttrs' (
          name: source:
          lib.nameValuePair ".agents/skills/${name}" {
            inherit source;
            recursive = true;
          }
        ) cfg.skills;
      }

      # One link for the whole folder, so a new skill needs no switch
      (lib.mkIf cfg.experimental.enable {
        assertions = [
          {
            assertion = !(cfg.skills ? experimental);
            message = "agents.skills can't hold a skill named experimental, since that name links the experimental folder";
          }
        ];
        home.file.".agents/skills/experimental".source =
          config.lib.file.mkOutOfStoreSymlink "${cfg.experimental.directory}/skills";
        home.activation.agentsExperimental = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
          run mkdir -p ${lib.escapeShellArg "${cfg.experimental.directory}/skills"}
        '';
      })

      # Claude Code reads plugins, not nested folders, from its skills folder
      (lib.mkIf (cfg.experimental.enable && config.programs.claude-code.enable) {
        programs.claude-code.plugins.experimental = experimentalPlugin;
      })

      # Claude Code only reads its own skills folder
      (lib.mkIf config.programs.claude-code.enable {
        programs.claude-code = {
          inherit (cfg) skills;
          plugins.agents = claudePlugin;
          # Merged into settings.json at activation, since Claude Code writes its own settings there too
          mutableSettings = true;
          # No attribution in commits or pull requests. The object form, since older versions reject false
          settings.attribution = {
            commit = "";
            pr = "";
            sessionUrl = false;
          };
        };
      })

      # opencode runs the hooks through a plugin
      (lib.mkIf config.programs.opencode.enable {
        xdg.configFile."opencode/plugins/agents.ts".source = opencodePlugin;
      })

      # Codex runs the hooks from its hooks.json
      (lib.mkIf config.programs.codex.enable {
        home.packages = [ hook ];
        programs.codex.hooks = codexHooks;
      })
    ]
  );
}

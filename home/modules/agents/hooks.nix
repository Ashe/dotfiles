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
in
{
  options.agents = {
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
    hook = lib.mkOption {
      type = lib.types.package;
      default = hook;
      internal = true;
      readOnly = true;
      description = "Script every harness runs its hooks through";
    };
  };

  config = lib.mkIf cfg.enable {

    # The workspace skill tells agents to run it
    home.packages = [ landed ];
  };
}

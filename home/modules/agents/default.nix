{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.agents;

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
      nixfmt
    ];
    runtimeEnv.AGENTS_HOOK_SPLIT = "${./split.awk}";
    text = builtins.readFile ./hook.sh;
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
              matcher = "Bash";
              hooks = [ command ];
            }
          ];
          PostToolUse = [
            {
              matcher = "Edit|MultiEdit|Write";
              hooks = [ command ];
            }
          ];
        };
      };
    in
    pkgs.runCommand "agents-claude-plugin" { } ''
      install -Dm644 ${manifest} $out/.claude-plugin/plugin.json
      install -Dm644 ${hooks} $out/hooks/hooks.json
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
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [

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

      # Claude Code only reads its own skills folder
      (lib.mkIf config.programs.claude-code.enable {
        programs.claude-code = {
          inherit (cfg) skills;
          plugins.agents = claudePlugin;
        };
      })
    ]
  );
}

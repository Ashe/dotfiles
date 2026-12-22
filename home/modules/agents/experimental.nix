{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.agents;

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
  options.agents.experimental = {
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

  config = lib.mkIf (cfg.enable && cfg.experimental.enable) {
    assertions = [
      {
        assertion = !(cfg.skills ? experimental);
        message = "agents.skills can't hold a skill named experimental, since that name links the experimental folder";
      }
    ];

    # One link for the whole folder, so a new skill needs no switch
    home.file.".agents/skills/experimental".source =
      config.lib.file.mkOutOfStoreSymlink "${cfg.experimental.directory}/skills";
    home.activation.agentsExperimental = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      run mkdir -p ${lib.escapeShellArg "${cfg.experimental.directory}/skills"}
    '';

    # Claude Code reads plugins, not nested folders, from its skills folder
    programs.claude-code.plugins = lib.mkIf config.programs.claude-code.enable {
      experimental = experimentalPlugin;
    };
  };
}

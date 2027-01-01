{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.agents;

  # Claude Code loads this as a personal plugin, which leaves settings.json alone
  claudePlugin =
    let
      json = pkgs.formats.json { };
      command = {
        type = "command";
        command = "${lib.getExe cfg.hook} claude";
      };
      manifest = json.generate "agents-plugin.json" {
        name = "agents";
        description = "Personal hooks for coding agents";
      };
      hooks = json.generate "agents-hooks.json" {
        hooks = {
          UserPromptSubmit = [ { hooks = [ command ]; } ];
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
        };
      };
    in
    pkgs.runCommand "agents-claude-plugin" { } ''
      install -Dm644 ${manifest} $out/.claude-plugin/plugin.json
      install -Dm644 ${hooks} $out/hooks/hooks.json
    '';
in
{
  config = lib.mkIf (cfg.enable && config.programs.claude-code.enable) {

    # Claude Code only reads its own skills folder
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
      # Notes from old sessions load into every new one and steer it off course
      settings.autoMemoryEnabled = false;
    };
  };
}

{
  config,
  lib,
  ...
}:

let
  cfg = config.agents;

  # Codex trusts a hook by its definition, so a path that survives rebuilds keeps it trusted
  codexHooks =
    let
      command = {
        type = "command";
        command = "${config.home.profileDirectory}/bin/agents-hook codex";
      };
    in
    {
      UserPromptSubmit = [ { hooks = [ command ]; } ];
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
    };
in
{
  config = lib.mkIf (cfg.enable && config.programs.codex.enable) {

    # Codex runs the hooks from its hooks.json
    home.packages = [ cfg.hook ];
    programs.codex.hooks = codexHooks;
  };
}

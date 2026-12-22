{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.agents;

  # opencode loads every file in its plugins folder
  opencodePlugin = pkgs.replaceVars ./opencode.ts { hook = lib.getExe cfg.hook; };
in
{
  config = lib.mkIf (cfg.enable && config.programs.opencode.enable) {

    # opencode runs the hooks through a plugin
    xdg.configFile."opencode/plugins/agents.ts".source = opencodePlugin;
  };
}

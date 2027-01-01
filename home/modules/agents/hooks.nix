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

  promptHooks = lib.filter builtins.pathExists (
    map (skill: "${skill}/hooks/prompt.sh") (lib.attrValues cfg.skills)
  );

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
    text = "prompt_hooks=(${lib.escapeShellArgs promptHooks})\n" + builtins.readFile ./hook.sh;
  };
in
{
  options.agents.hook = lib.mkOption {
    type = lib.types.package;
    default = hook;
    internal = true;
    readOnly = true;
    description = "Script every harness runs its hooks through";
  };

  config = lib.mkIf cfg.enable {

    # The jj skill tells agents to run it
    home.packages = [ landed ];
  };
}

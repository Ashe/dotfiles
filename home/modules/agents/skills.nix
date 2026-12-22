{
  config,
  lib,
  inputs,
  ...
}:

let
  cfg = config.agents;

  # Finds each folder in a skills folder, so a new skill needs no change here
  readSkills =
    directory:
    lib.mapAttrs (name: _: directory + "/${name}") (
      lib.filterAttrs (_: type: type == "directory") (builtins.readDir directory)
    );
  personal = readSkills ./skills;
  shared = readSkills "${inputs.ai}/skills";
  hidden = lib.attrNames (builtins.intersectAttrs personal shared);
in
{
  options.agents.skills = lib.mkOption {
    type = lib.types.attrsOf lib.types.path;
    # Personal skills win a name clash, since they know more about the user than the shared ones
    default = shared // personal;
    description = "Skills to install for every agent harness, each a folder holding a SKILL.md";
  };

  config = lib.mkIf cfg.enable {
    warnings =
      lib.optional (hidden != [ ])
        "agents: personal skills hide the ai input's skills of the same name: ${lib.concatStringsSep ", " hidden}";

    # opencode and Codex read skills from ~/.agents/skills
    home.file = lib.mapAttrs' (
      name: source:
      lib.nameValuePair ".agents/skills/${name}" {
        inherit source;
        recursive = true;
      }
    ) cfg.skills;
  };
}

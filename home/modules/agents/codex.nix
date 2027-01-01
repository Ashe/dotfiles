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

  # The names Codex saves each approval under, such as pre_tool_use:0:0
  codexHookKeys = lib.concatLists (
    lib.mapAttrsToList (
      event: groups:
      lib.concatLists (
        lib.imap0 (
          group:
          { hooks, ... }:
          lib.imap0 (hook: _: "${snakeCase event}:${toString group}:${toString hook}") hooks
        ) groups
      )
    ) codexHooks
  );
  snakeCase =
    name:
    lib.removePrefix "_" (
      lib.concatMapStrings (char: if lib.toLower char == char then char else "_${lib.toLower char}") (
        lib.stringToCharacters name
      )
    );
in
{
  config = lib.mkIf (cfg.enable && config.programs.codex.enable) {

    # Codex runs the hooks from its hooks.json
    home.packages = [ cfg.hook ];
    programs.codex.hooks = codexHooks;

    # Codex skips hooks the user has not approved, and T3 Code shows nothing when it does
    home.activation.agentsCodexHookTrust = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
      codexHooksFile=${lib.escapeShellArg "${config.home.homeDirectory}/.codex/hooks.json"}
      codexHooksNeedApproval=
      for key in ${lib.escapeShellArgs codexHookKeys}; do
        grep -qsF "[hooks.state.\"$codexHooksFile:$key\"]" "$HOME/.codex/config.toml" || codexHooksNeedApproval=1
      done

      # An approval only covers the definition it was given for
      if [[ -n "''${oldGenPath:-}" && -e "$oldGenPath/home-files/.codex/hooks.json" ]] &&
        ! cmp -s "$oldGenPath/home-files/.codex/hooks.json" "$newGenPath/home-files/.codex/hooks.json"; then
        codexHooksNeedApproval=1
      fi
      if [[ -n "$codexHooksNeedApproval" ]]; then
        warnEcho "agents: Codex skips its hooks until you approve them: run codex, then type /hooks"
      fi
      unset codexHooksFile codexHooksNeedApproval key
    '';
  };
}

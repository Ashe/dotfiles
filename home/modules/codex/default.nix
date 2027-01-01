{
  config,
  lib,
  ...
}:

{
  options.codex.enable = lib.mkEnableOption "codex";

  config = lib.mkIf config.codex.enable {

    # Configure Codex - OpenAI's AI agent harness
    programs.codex.enable = true;
  };
}

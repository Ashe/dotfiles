{ lib, ... }:

{
  imports = [
    ./claude.nix
    ./codex.nix
    ./experimental.nix
    ./hooks.nix
    ./opencode.nix
    ./skills.nix
  ];

  options.agents.enable = lib.mkEnableOption "personal hooks and skills for coding agents";
}

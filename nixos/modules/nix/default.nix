{
  inputs,
  config,
  pkgs,
  lib,
  ...
}:

let
  lock = builtins.fromJSON (builtins.readFile "${inputs.self}/flake.lock");
  lockedInput = name: lock.nodes.${lock.nodes.${lock.root}.inputs.${name}}.locked;
in
{
  options.nix.config.enable = lib.mkEnableOption "nix.config";

  config = lib.mkIf config.nix.config.enable {
    nix = {

      # Use Lix
      package = pkgs.lixPackageSets.stable.lix;

      # Configure nix
      settings = {

        # Enable flakes and 'nix' command
        experimental-features = [
          "nix-command"
          "flakes"
        ];

        # Deduplicate and optimize nix store
        auto-optimise-store = true;

        # Lets older commands find each input as <input>, the way nix-shell -p finds <nixpkgs>
        nix-path = lib.mapAttrsToList (
          key: value: "${key}=${value.to.path or "flake:${key}"}"
        ) config.nix.registry;
      };

      # Lets `nix run <input>#<package>` work from anywhere without keeping every input's source in the system
      registry = lib.mapAttrs (
        name: value:
        if name == "nixpkgs" || name == "self" then { flake = value; } else { to = lockedInput name; }
      ) (lib.filterAttrs (_: value: value._type or null == "flake") inputs);
    };
  };
}

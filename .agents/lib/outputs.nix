# Turns the flake's configurations and packages into "kind name system" lines
flake:
let
  inherit (builtins)
    attrNames
    concatMap
    concatStringsSep
    tryEval
    ;
  # A configuration that fails to evaluate still gets listed, so callers report it instead of skipping it
  systemOf =
    cfg:
    let
      r = tryEval cfg.pkgs.stdenv.hostPlatform.system;
    in
    if r.success then r.value else "unknown";
  configs = kind: set: map (name: "${kind} ${name} ${systemOf set.${name}}") (attrNames set);
  packages =
    set:
    concatMap (system: map (name: "package ${name} ${system}") (attrNames set.${system})) (
      attrNames set
    );
  lines =
    configs "nixos" (flake.nixosConfigurations or { })
    ++ configs "home" (flake.homeConfigurations or { })
    ++ packages (flake.packages or { });
in
concatStringsSep "\n" lines + "\n"

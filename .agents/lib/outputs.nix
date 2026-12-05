# Turns one of the flake's output sets into "kind name system" lines
{ kind }:
set:
let
  inherit (builtins)
    attrNames
    concatMap
    concatStringsSep
    tryEval
    ;
  line = name: system: "${kind} ${name} ${system}";
  # A configuration that fails to evaluate still gets listed, so callers report it instead of skipping it
  systemOf =
    cfg:
    let
      r = tryEval cfg.pkgs.stdenv.hostPlatform.system;
    in
    if r.success then r.value else "unknown";
  lines =
    if kind == "package" then
      concatMap (system: map (name: line name system) (attrNames set.${system})) (attrNames set)
    else
      map (name: line name (systemOf set.${name})) (attrNames set);
in
concatStringsSep "\n" lines + "\n"

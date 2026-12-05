# Summarises `nix derivation show` output for derivations that would be built locally, leaving out trivial glue
{
  file,
  full ? false,
  cap ? 15,
}:
let
  inherit (builtins)
    attrNames
    baseNameOf
    concatMap
    concatStringsSep
    filter
    fromJSON
    genList
    length
    listToAttrs
    readFile
    sort
    lessThan
    ;

  raw = fromJSON (readFile file);
  drvs = raw.derivations or raw;
  paths = attrNames drvs;

  # Trivial builders like writeText and runCommandLocal ask to build locally and skip substitution
  isGlue =
    drv:
    let
      env = drv.env or { };
    in
    # Structured attrs keep the real values as JSON booleans
    if env ? __json then
      let
        attrs = fromJSON env.__json;
      in
      (attrs.preferLocalBuild or false) == true || (attrs.allowSubstitutes or true) == false
    else
      (env.preferLocalBuild or "") == "1" || (env.allowSubstitutes or "1") == "";

  real = filter (p: !isGlue drvs.${p}) paths;

  # Store paths may or may not carry the store prefix depending on the Nix version
  inputsOfReal = listToAttrs (
    concatMap (
      p:
      map (i: {
        name = baseNameOf i;
        value = true;
      }) (attrNames (drvs.${p}.inputDrvs or { }))
    ) real
  );
  top = filter (p: !(inputsOfReal ? ${baseNameOf p})) real;

  uniqueNames =
    ps:
    sort lessThan (
      attrNames (
        listToAttrs (
          map (p: {
            name = drvs.${p}.name;
            value = true;
          }) ps
        )
      )
    );

  topNames = uniqueNames top;
  shown = if length topNames > cap then genList (i: builtins.elemAt topNames i) cap else topNames;
  more = length topNames - length shown;
in
if full then
  concatStringsSep "\n" (uniqueNames real) + "\n"
else
  "${toString (length paths)} to build here, ${
    toString (length paths - length real)
  } glue, ${toString (length real)} other"
  + (
    if topNames == [ ] then
      ""
    else
      ", topmost: ${concatStringsSep ", " shown}${if more > 0 then " and ${toString more} more" else ""}"
  )

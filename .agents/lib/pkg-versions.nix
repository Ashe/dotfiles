# Maps one NixOS or home-manager configuration to an attrset from package name to version
cfg:
let
  inherit (builtins)
    attrNames
    attrValues
    concatMap
    filter
    getContext
    groupBy
    listToAttrs
    match
    parseDrvName
    sort
    stringLength
    substring
    tryEval
    unsafeDiscardStringContext
    ;
  isHome = cfg ? activationPackage;
  config = cfg.config;

  ok = x: (tryEval x).success;
  fromPackage =
    p:
    let
      parsed = parseDrvName (p.name or "");
      info = {
        name = p.pname or parsed.name;
        version = p.version or parsed.version;
      };
      r = tryEval (builtins.deepSeq info info);
    in
    if r.success then [ r.value ] else [ ];

  # Store paths look like /nix/store/<32 char hash>-<name>-<version>.drv
  fromStorePath =
    path:
    let
      base = substring 44 (stringLength path) path;
      m = match "(.*)\\.drv" base;
      parsed = parseDrvName (if m == null then base else builtins.head m);
    in
    if parsed.version == "" || match "unit-.*" parsed.name != null then [ ] else [ parsed ];

  packages = concatMap fromPackage (
    if isHome then config.home.packages else config.environment.systemPackages
  );

  # Services pull in packages that never reach systemPackages, so read them from the unit files
  unitPackages =
    if isHome then
      [ ]
    else
      concatMap (
        unit:
        let
          text = unit.text or null;
        in
        if text == null || !(ok text) then [ ] else concatMap fromStorePath (attrNames (getContext text))
      ) (attrValues config.systemd.units);

  kernel =
    if isHome || !(ok config.boot.kernelPackages.kernel.version) then
      [ ]
    else
      [
        {
          name = "linux-kernel";
          version = config.boot.kernelPackages.kernel.version;
        }
      ];

  all = filter (p: p.name != "") (packages ++ unitPackages ++ kernel);
  grouped = groupBy (p: p.name) all;
  versions =
    ps:
    let
      vs = attrNames (
        listToAttrs (
          map (p: {
            name = unsafeDiscardStringContext p.version;
            value = null;
          }) ps
        )
      );
    in
    builtins.concatStringsSep ", " (sort (x: y: x < y) vs);
in
builtins.mapAttrs (_: versions) grouped

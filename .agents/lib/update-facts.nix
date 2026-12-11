# Collects what an update can change in one configuration: package versions, and news, options and modules from its module system
{
  part ? "both",
}:
cfg:
let
  packagesOf =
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
    builtins.mapAttrs (_: versions) grouped;
  modulesOf =
    cfg:
    let
      inherit (builtins)
        attrNames
        filter
        isAttrs
        listToAttrs
        tryEval
        ;
      isHome = cfg ? activationPackage;
      inherit (cfg) config options;

      try =
        x: default:
        let
          r = tryEval x;
        in
        if r.success then r.value else default;

      # A module namespace like programs.git is an attrset of options rather than an option itself
      isModule = o: isAttrs o && (o._type or null) != "option";
      modules = ns: filter (n: try (isModule options.${ns}.${n}) false) (attrNames options.${ns});
      # Renamed modules are hidden aliases, and reading them only prints deprecation traces
      enabled =
        ns: n:
        try (
          options.${ns}.${n} ? enable
          && (options.${ns}.${n}.enable.visible or true) != false
          && config.${ns}.${n}.enable == true
        ) false;
      optionsOf =
        ns:
        map (n: {
          name = "${ns}.${n}";
          value = filter (o: o != "_module") (attrNames options.${ns}.${n});
        }) (filter (enabled ns) (modules ns));

      news =
        if isHome then
          map (e: {
            name = e.id;
            value = e.message;
          }) (filter (e: try (e.condition == true) false) config.news.entries)
        else
          [ ];
    in
    {
      kind = if isHome then "home-manager" else "NixOS";
      news = listToAttrs news;
      used = listToAttrs (optionsOf "programs" ++ optionsOf "services");
      modules =
        map (n: "programs.${n}") (modules "programs") ++ map (n: "services.${n}") (modules "services");
    };
in
# A half can be asked for alone, so a config that breaks one half still reports the other
(if part == "modules" then { } else { packages = packagesOf cfg; })
// (if part == "packages" then { } else { modules = modulesOf cfg; })

# Collects what one configuration can learn from its module system: news, options of enabled modules, module names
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
}

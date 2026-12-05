# Merges per-configuration version maps from two locks into Markdown tables of what changed
{ dir, configs }:
let
  inherit (builtins)
    attrNames
    concatMap
    concatStringsSep
    filter
    fromJSON
    groupBy
    length
    pathExists
    readFile
    sort
    ;
  load =
    side: name:
    let
      f = "${dir}/${side}/${name}.json";
    in
    if pathExists f then fromJSON (readFile f) else null;
  loaded = map (name: {
    inherit name;
    old = load "old" name;
    new = load "new" name;
  }) configs;
  good = filter (c: c.old != null && c.new != null) loaded;
  failed = filter (c: c.old == null || c.new == null) loaded;

  rows = concatMap (
    c:
    let
      names = attrNames (c.old // c.new);
    in
    concatMap (
      p:
      let
        o = c.old.${p} or null;
        n = c.new.${p} or null;
      in
      if o == n then
        [ ]
      else
        [
          {
            name = p;
            old = if o == null then "" else o;
            new = if n == null then "" else n;
            config = c.name;
          }
        ]
    ) names
  ) good;

  # One row per package change, listing every configuration it reaches
  merged = map (
    group:
    (builtins.head group)
    // {
      configs = concatStringsSep ", " (map (r: r.config) group);
    }
  ) (builtins.attrValues (groupBy (r: "${r.name}\t${r.old}\t${r.new}") rows));
  sorted = sort (a: b: a.name < b.name) merged;
  pick = f: filter f sorted;
  changed = pick (r: r.old != "" && r.new != "");
  added = pick (r: r.old == "");
  removed = pick (r: r.new == "");

  table =
    title: header: line: list:
    if list == [ ] then
      ""
    else
      "### ${title} (${toString (length list)})\n\n${header}\n${concatStringsSep "\n" (map line list)}\n\n";
in
table "Changed" "| package | from | to | configurations |\n|---|---|---|---|" (
  r: "| ${r.name} | ${r.old} | ${r.new} | ${r.configs} |"
) changed
+ table "Added" "| package | version | configurations |\n|---|---|---|" (
  r: "| ${r.name} | ${r.new} | ${r.configs} |"
) added
+ table "Removed" "| package | version | configurations |\n|---|---|---|" (
  r: "| ${r.name} | ${r.old} | ${r.configs} |"
) removed
+ (
  if failed == [ ] then
    ""
  else
    "### Failed to evaluate\n\n${
      concatStringsSep "\n" (
        map (
          c:
          "- ${c.name} (${if c.old == null then "current lock" else ""}${
            if c.old == null && c.new == null then ", " else ""
          }${if c.new == null then "new lock" else ""}): see ${dir}/<side>/${c.name}.err"
        ) failed
      )
    }\n"
)

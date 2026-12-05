# Turns per-configuration discover.nix results from two locks into a Markdown digest
{ dir, configs }:
let
  inherit (builtins)
    attrNames
    attrValues
    concatMap
    concatStringsSep
    elem
    filter
    fromJSON
    groupBy
    head
    length
    listToAttrs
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
  minus = a: b: filter (x: !(elem x b)) a;
  uniq =
    xs:
    attrNames (
      listToAttrs (
        map (x: {
          name = x;
          value = null;
        }) xs
      )
    );
  configsOf = group: concatStringsSep ", " (map (r: r.config) group);

  news = attrValues (
    groupBy (r: r.id) (
      concatMap (
        c:
        map (id: {
          inherit id;
          message = c.new.news.${id};
          config = c.name;
        }) (minus (attrNames c.new.news) (attrNames c.old.news))
      ) good
    )
  );
  newsText = concatStringsSep "\n\n" (
    map (group: "- **${configsOf group}:** ${(head group).message}") news
  );

  # Only modules enabled under both locks, so options gained or lost come from the update itself
  usedRows = attrValues (
    groupBy (r: "${r.module}\t${r.change}") (
      concatMap (
        c:
        concatMap (
          m:
          let
            o = c.old.used.${m};
            n = c.new.used.${m};
            added = map (x: "+${x}") (minus n o);
            removed = map (x: "-${x}") (minus o n);
            change = concatStringsSep " " (added ++ removed);
          in
          if change == "" then
            [ ]
          else
            [
              {
                module = "${c.new.kind}: ${m}";
                inherit change;
                config = c.name;
              }
            ]
        ) (filter (m: c.old.used ? ${m}) (attrNames c.new.used))
      ) good
    )
  );
  usedText = concatStringsSep "\n" (
    sort (a: b: a < b) (
      map (group: "- ${(head group).module} (${configsOf group}): ${(head group).change}") usedRows
    )
  );

  kinds = uniq (map (c: c.new.kind) good);
  moduleDiff =
    kind:
    let
      cs = filter (c: c.new.kind == kind) good;
      before = uniq (concatMap (c: c.old.modules) cs);
      after = uniq (concatMap (c: c.new.modules) cs);
      added = minus after before;
      removed = minus before after;
    in
    if added == [ ] && removed == [ ] then
      ""
    else
      "- ${kind}: ${concatStringsSep ", " (map (m: "+${m}") added ++ map (m: "-${m}") removed)}";
  modulesText = concatStringsSep "\n" (filter (s: s != "") (map moduleDiff kinds));

  section = title: body: if body == "" then "" else "### ${title}\n\n${body}\n\n";
in
section "home-manager news (${toString (length news)})" newsText
+ section "Options added (+) or removed (-) in modules you use" usedText
+ section "Modules added (+) or removed (-), including renames" modulesText
+ section "Failed to evaluate" (
  concatStringsSep "\n" (
    map (c: "- ${c.name}: see ${dir}/old/${c.name}.err and ${dir}/new/${c.name}.err") failed
  )
)

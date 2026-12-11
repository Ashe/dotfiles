# Merges per-configuration facts from two locks into Markdown: package tables, then news, option and module changes
{ dir, configs }:
let
  inherit (builtins) fromJSON pathExists readFile;
  # Facts come from one combined eval, or from its two halves when that failed
  loadPart =
    part: side: name:
    let
      both = "${dir}/${side}/${name}.json";
      one = "${dir}/${side}/${name}.${part}.json";
    in
    if pathExists both then
      (fromJSON (readFile both)).${part}
    else if pathExists one then
      (fromJSON (readFile one)).${part}
    else
      null;
  packagesReport =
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
      load = loadPart "packages";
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
              }${
                if c.new == null then "new lock" else ""
              }): see ${dir}/<side>/${c.name}.packages.err, or ${c.name}.err beside it"
            ) failed
          )
        }\n"
    );
  modulesReport =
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
      load = loadPart "modules";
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
        map (
          c: "- ${c.name}: see ${c.name}.modules.err, or ${c.name}.err, in ${dir}/old and ${dir}/new"
        ) failed
      )
    );
in
{
  inherit packagesReport modulesReport;
}

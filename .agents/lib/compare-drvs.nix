# Prints a derivation closure from `nix derivation show -r` as lines that only change where a derivation really changed
{ file, flake }:
let
  inherit (builtins)
    attrNames
    attrValues
    baseNameOf
    concatLists
    concatMap
    concatStringsSep
    elemAt
    filter
    fromJSON
    genList
    hashString
    head
    isAttrs
    isList
    isString
    length
    listToAttrs
    readFile
    removeAttrs
    replaceStrings
    sort
    split
    substring
    toJSON
    ;
  self = import ./compare-self.nix flake;

  raw = fromJSON (readFile file);
  drvs = raw.derivations or raw;

  # Store paths may or may not carry the store prefix depending on the Nix version
  hashOf = p: substring 0 32 (baseNameOf p);
  outputsOf = d: filter (o: o ? path) (attrValues (d.outputs or { }));
  derived = listToAttrs (
    concatMap (
      p:
      map (h: {
        name = h;
        value = null;
      }) ([ (hashOf p) ] ++ map (o: hashOf o.path) (outputsOf drvs.${p}))
    ) (attrNames drvs)
  );

  # A dependency's hash changes whenever anything under it does, so only plain sources keep theirs
  str =
    s:
    concatStringsSep "" (
      map (x: if isList x then "/nix/store/${if derived ? ${head x} then "<drv>" else head x}-" else x) (
        split "/nix/store/([0-9a-z]{32})-" (replaceStrings self.from self.to s)
      )
    );
  path = p: if substring 0 1 p == "/" then str p else str "/nix/store/${p}";

  # Structured attrs keep the whole environment in one JSON string, so open it up to diff key by key
  envOf =
    d:
    let
      env = d.env or { };
    in
    if env ? __json then removeAttrs env [ "__json" ] // { __json = fromJSON env.__json; } else env;

  normalise =
    d:
    let
      walk =
        v:
        if isString v then
          str v
        else if isList v then
          map walk v
        else if isAttrs v then
          listToAttrs (
            map (n: {
              name = str n;
              value = walk v.${n};
            }) (attrNames v)
          )
        else
          v;
    in
    {
      name = d.name or "?";
      system = d.system or "?";
      builder = str (d.builder or "");
      args = map str (d.args or [ ]);
      outputs = map (n: "${n} ${toJSON (removeAttrs (walk d.outputs.${n}) [ "path" ])}") (
        attrNames (d.outputs or { })
      );
      inputSrcs = sort (a: b: a < b) (map path (d.inputSrcs or [ ]));
      # Kept as a list because two inputs can normalise to the same name
      inputDrvs = sort (a: b: a < b) (
        map (p: "${path p} ${toJSON (d.inputDrvs.${p}.outputs or d.inputDrvs.${p})}") (
          attrNames (d.inputDrvs or { })
        )
      );
      env = walk (envOf d);
    };

  lines =
    prefix: k: v:
    if isAttrs v then
      if v == { } then
        [ "${prefix} ${k} = {}" ]
      else
        concatMap (n: lines prefix "${k}.${toJSON n}" v.${n}) (attrNames v)
    else if isList v then
      if v == [ ] then
        [ "${prefix} ${k} = []" ]
      else
        concatLists (genList (i: lines prefix "${k}[${toString i}]" (elemAt v i)) (length v))
    else if isString v then
      let
        parts = filter isString (split "\n" v);
      in
      if length parts == 1 then
        [ "${prefix} ${k} = ${toJSON v}" ]
      else
        map (l: "${prefix} ${k} | ${l}") parts
    else
      [ "${prefix} ${k} = ${toJSON v}" ];

  entries = map (
    p:
    let
      d = normalise drvs.${p};
    in
    {
      id = "${d.name}@${substring 0 8 (hashString "sha256" (toJSON d))}";
      inherit d;
    }
  ) (attrNames drvs);
  # Lines carry only the name, so a changed derivation lines up with its old self in the diff
  sorted = sort (a: b: a.id < b.id) entries;
in
concatStringsSep "\n" (
  concatMap (
    e:
    concatMap (k: lines e.d.name k e.d.${k}) [
      "system"
      "builder"
      "args"
      "outputs"
      "inputSrcs"
      "inputDrvs"
      "env"
    ]
  ) sorted
)
+ "\n"

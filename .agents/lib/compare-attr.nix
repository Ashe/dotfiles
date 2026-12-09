# Flattens one value of a flake into sorted "path = value" lines, with whatever changes with every commit replaced
{
  flake,
  select,
  apply ? null,
}:
let
  inherit (builtins)
    attrNames
    baseNameOf
    concatLists
    concatMap
    concatStringsSep
    elemAt
    filter
    genList
    hashFile
    head
    isAttrs
    isFunction
    isList
    isPath
    isString
    length
    match
    readFileType
    replaceStrings
    split
    toJSON
    toString
    tryEval
    ;
  self = import ./compare-self.nix flake;

  # Any store path built from the flake changes with every commit, so paths compare by name and --toplevel compares content
  norm =
    s:
    concatStringsSep "" (
      map (x: if isList x then "/nix/store/…-" else x) (
        split "/nix/store/[0-9a-z]{32}-" (replaceStrings self.from self.to s)
      )
    );

  value = if apply == null then select flake else apply (select flake);

  key = n: if match "[A-Za-z_][A-Za-z0-9_'-]*" n != null then n else toJSON n;
  join = path: n: if path == "" then key n else "${path}.${key n}";
  line = path: v: "${if path == "" then "<value>" else path} = ${v}";

  # Multi-line strings such as scripts and templates get a line each, so a diff points at the line that changed
  str =
    path: s:
    let
      lines = filter isString (split "\n" (norm s));
    in
    if length lines == 1 then
      [ (line path (toJSON (head lines))) ]
    else
      map (l: "${path} | ${l}") lines;

  # A path inside the flake shows as <self>/..., so its content hash is what reveals a change
  pathValue =
    p:
    let
      hash =
        if !(builtins.pathExists p) then
          "missing"
        else if readFileType p == "directory" then
          "directory ${baseNameOf (builtins.path { path = p; })}"
        else
          "sha256 ${hashFile "sha256" p}";
    in
    "${norm (toString p)} (${hash})";

  # Removed or unset options throw when read, so they show as <error> instead of stopping the comparison
  walk =
    path: v:
    let
      forced = tryEval v;
    in
    if !forced.success then [ (line path "<error>") ] else walkValue path forced.value;

  walkValue =
    path: v:
    if isFunction v then
      [ (line path "<function>") ]
    else if isAttrs v && ((tryEval (v.type or null)).value or null) == "derivation" then
      [
        (line path (
          let
            r = tryEval v.outPath;
          in
          if r.success then toJSON (norm r.value) else "<error>"
        ))
      ]
    else if isAttrs v then
      if v == { } then [ (line path "{}") ] else concatMap (n: walk (join path n) v.${n}) (attrNames v)
    else if isList v then
      if v == [ ] then
        [ (line path "[]") ]
      else
        concatLists (genList (i: walk "${path}[${toString i}]" (elemAt v i)) (length v))
    else if isPath v then
      [ (line path (pathValue v)) ]
    else if isString v then
      str path v
    else if v == self.lastModified then
      [ (line path "<lastModified>") ]
    else
      [ (line path (toJSON v)) ];
in
concatStringsSep "\n" (walk "" value) + "\n"

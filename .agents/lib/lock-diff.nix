# Compares two flake.lock files and prints one tab-separated line per locked node
{ old, new }:
let
  inherit (builtins)
    attrNames
    attrValues
    concatStringsSep
    elem
    filter
    fromJSON
    isString
    readFile
    toString
    ;
  read = path: (fromJSON (readFile path)).nodes;
  a = read old;
  b = read new;
  locked = nodes: filter (k: nodes.${k} ? locked) (attrNames nodes);
  keys = attrNames (
    builtins.listToAttrs (
      map (k: {
        name = k;
        value = null;
      }) (locked a ++ locked b)
    )
  );
  # Direct inputs are named by flake.nix, other nodes by the inputs that pull them in
  rootInputs = (a.root.inputs or { }) // (b.root.inputs or { });
  direct = filter isString (attrValues rootInputs);
  aliases = k: filter (name: rootInputs.${name} == k) (attrNames rootInputs);
  users =
    k:
    filter (
      p:
      p != "root"
      && elem k (filter isString (attrValues ((a.${p}.inputs or { }) // (b.${p}.inputs or { }))))
    ) (attrNames (a // b));
  label =
    k:
    if elem k direct then
      concatStringsSep "," (aliases k)
    else
      "${k} via ${concatStringsSep "," (users k)}";
  source =
    l:
    if l ? owner then
      "${l.owner}/${l.repo}"
    else if l ? url then
      l.url
    else
      l.path or "?";
  rev = l: l.rev or (l.narHash or "-");
  line =
    k:
    let
      o = a.${k}.locked or null;
      n = b.${k}.locked or null;
      l = if n != null then n else o;
      status =
        if o == null then
          "added"
        else if n == null then
          "removed"
        else if rev o == rev n then
          "same"
        else
          "changed";
    in
    concatStringsSep "\t" [
      status
      (if elem k direct then "direct" else "transitive")
      (label k)
      l.type
      (source l)
      (if o == null then "-" else rev o)
      (if n == null then "-" else rev n)
      (if o == null then "-" else toString (o.lastModified or "-"))
      (if n == null then "-" else toString (n.lastModified or "-"))
    ];
in
concatStringsSep "\n" (map line keys) + "\n"

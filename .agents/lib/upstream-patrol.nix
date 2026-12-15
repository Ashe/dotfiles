# Checks nixpkgs markers at the branch head and the locked rev, printing "index<TAB>status<TAB>detail" lines
{
  headUrl,
  # Empty unless the head is the locked rev
  headHash,
  lockUrl,
  lockHash,
  branch,
  # Lines of "index<TAB>attr.path<TAB>version", with an empty version for an existence check
  queries,
}:
let
  inherit (builtins)
    compareVersions
    concatStringsSep
    filter
    fetchTarball
    isString
    match
    split
    tryEval
    ;

  # The locked source is already in the store, so its hash saves a download
  sources = {
    head =
      if headHash == "" then
        fetchTarball headUrl
      else
        fetchTarball {
          url = headUrl;
          sha256 = headHash;
        };
    lock = fetchTarball {
      url = lockUrl;
      sha256 = lockHash;
    };
  };
  lib = import (sources.head + "/lib");
  # Unfree and broken packages still count as present, since only the attribute and its version are read
  pkgsOf =
    src:
    import src {
      system = builtins.currentSystem;
      config.allowUnfree = true;
      overlays = [ ];
    };
  pkgs = {
    head = pkgsOf sources.head;
    lock = pkgsOf sources.lock;
  };

  # A missing attribute can't be caught by tryEval, so check for it before reading it
  probe =
    set: path:
    let
      has = tryEval (lib.hasAttrByPath path set);
      value = tryEval (lib.getAttrFromPath path set);
      present = has.success && has.value && value.success;
      # Falls back to the name's version like lib.getVersion, for packages with no version attribute
      version = tryEval (
        let
          v = value.value;
        in
        if v ? version then
          v.version
        else if v ? name then
          (builtins.parseDrvName v.name).version
        else
          null
      );
    in
    {
      inherit present;
      version =
        if present && version.success && isString version.value && version.value != "" then
          version.value
        else
          null;
    };

  stripV = v: if match "v[0-9].*" v != null then lib.substring 1 (-1) v else v;
  atLeast = have: want: compareVersions (stripV have) (stripV want) >= 0;

  describe =
    where: p:
    if !p.present then
      "${where} doesn't have it"
    else if p.version != null then
      "${where} has ${p.version}"
    else
      "${where} has it";

  check =
    line:
    let
      fields = lib.splitString "\t" line;
      index = lib.elemAt fields 0;
      path = lib.splitString "." (lib.elemAt fields 1);
      want = lib.elemAt fields 2;
      head = probe pkgs.head path;
      lock = probe pkgs.lock path;
      detail = "${describe branch head}, ${describe "the lock" lock}";
      status =
        if want == "" then
          (if head.present then "over" else "waiting")
        else if !head.present then
          "waiting"
        else if head.version == null then
          "bad"
        else if atLeast head.version want then
          "over"
        else
          "waiting";
      shown = if status == "bad" then "${branch} has it but it has no version" else detail;
    in
    "${index}\t${status}\t${shown}";

  lines = filter (l: isString l && l != "") (split "\n" queries);
in
concatStringsSep "\n" (map check lines) + "\n"

# Lists the values that change with every commit of a flake, each full value before any prefix of it such as shortRev
flake:
let
  inherit (builtins) filter toString;
  fields = [
    {
      name = "outPath";
      label = "<self>";
    }
    {
      name = "rev";
      label = "<rev>";
    }
    {
      name = "dirtyRev";
      label = "<rev>";
    }
    {
      name = "narHash";
      label = "<narHash>";
    }
    {
      name = "lastModifiedDate";
      label = "<lastModifiedDate>";
    }
    {
      name = "lastModified";
      label = "<lastModified>";
    }
    {
      name = "shortRev";
      label = "<rev>";
    }
    {
      name = "dirtyShortRev";
      label = "<rev>";
    }
  ];
  present = filter (f: flake ? ${f.name}) fields;
in
{
  from = map (f: toString flake.${f.name}) present;
  to = map (f: f.label) present;
  lastModified = flake.lastModified or null;
}

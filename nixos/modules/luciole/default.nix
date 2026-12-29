{
  config,
  lib,
  pkgs,
  ...
}:

{
  options.luciole.enable = lib.mkEnableOption "the system services Luciole needs, and its file picker";

  config = lib.mkIf config.luciole.enable {

    # Trash, network folders and phones go through GVfs
    services.gvfs.enable = true;

    # Offer Luciole's Open and Save windows to other apps, which Umbriel's portal config already prefers over GTK's
    xdg.portal.extraPortals = [ pkgs.luciole ];
  };
}

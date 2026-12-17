{
  config,
  lib,
  pkgs,
  ...
}:

{
  config = lib.mkIf (config.noctalia.enable && config.blanket.enable) {

    # Bar button, panel and Control Center tile for Blanket, from the scripts beside this file
    noctalia.localPlugins.blanket.paths = {
      blanket = lib.getExe pkgs.blanket;
      busctl = "${pkgs.systemd}/bin/busctl";
      dconf = lib.getExe pkgs.dconf;
      sleep = "${pkgs.coreutils}/bin/sleep";
    };

    programs.noctalia.settings = {

      # Keep the media widget, Control Center media tab and media keys on real media while the rain plays
      shell.mpris.blacklist = [ "org.mpris.MediaPlayer2.Blanket" ];

      widget.blanket.type = "dotfiles/blanket:widget";
    };
  };
}

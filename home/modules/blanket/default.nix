{
  config,
  lib,
  pkgs,
  ...
}:

{
  options.blanket.enable = lib.mkEnableOption "blanket";

  config = lib.mkIf config.blanket.enable {

    # Start it with `blanket --hidden` rather than services.blanket
    home.packages = [ pkgs.blanket ];

    # Blanket sets each sound's volume itself, so stop WirePlumber restoring a saved stream volume over it
    # Otherwise the last value saved, often 0 from a muted sound, silences every sound at login
    xdg.configFile."wireplumber/wireplumber.conf.d/51-blanket.conf".text = builtins.toJSON {
      "stream.rules" = [
        {
          matches = [ { "application.name" = "Blanket"; } ];
          actions.update-props."state.restore-props" = false;
        }
      ];
    };
  };
}

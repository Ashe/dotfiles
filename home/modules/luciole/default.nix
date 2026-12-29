{
  config,
  lib,
  pkgs,
  ...
}:

let
  # Qt apps show KDE's own file window unless its platform theme is told to use the portal, where Luciole's is
  portalVariables.PLASMA_INTEGRATION_USE_PORTAL = "1";
in
{
  options.luciole.enable = lib.mkEnableOption "luciole";

  config = lib.mkIf config.luciole.enable {

    # Install Luciole - Noctalia's file manager, which handles archives itself
    home.packages = [ pkgs.luciole ];

    # Set for apps started from a shell and by systemd alike
    home.sessionVariables = portalVariables;
    systemd.user.sessionVariables = portalVariables;
  };
}

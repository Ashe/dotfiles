{
  config,
  lib,
  pkgs,
  ...
}:

{
  options.dolphin.enable = lib.mkEnableOption "dolphin";

  config = lib.mkIf config.dolphin.enable {

    # Install the KDE file manager plus Ark for file compression/extraction
    home.packages = with pkgs; [
      kdePackages.dolphin
      kdePackages.ark
    ];

    # KDE apps build 'Open With' from the XDG application menu, which only Plasma ships
    xdg.configFile."menus/applications.menu".text = ''
      <!DOCTYPE Menu PUBLIC "-//freedesktop//DTD Menu 1.0//EN"
        "http://www.freedesktop.org/standards/menu-spec/1.0/menu.dtd">
      <Menu>
        <Name>Applications</Name>
        <DefaultAppDirs/>
        <DefaultDirectoryDirs/>
        <Include>
          <All/>
        </Include>
      </Menu>
    '';
  };
}

{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.vlc;

  settingsType = lib.types.attrsOf (
    lib.types.attrsOf (
      lib.types.oneOf [
        lib.types.str
        lib.types.int
      ]
    )
  );

  # One tab separated section, key and value line per setting, as merge-ini.awk reads them
  specFile =
    name: settings:
    pkgs.writeText "vlc-${name}-settings" (
      lib.concatStrings (
        lib.flatten (
          lib.mapAttrsToList (
            section: keys: lib.mapAttrsToList (key: value: "${section}\t${key}\t${toString value}\n") keys
          ) settings
        )
      )
    );

  # Merged in place so settings saved from VLC's preferences survive
  mergeIni = pkgs.writeShellScript "vlc-merge-settings" ''
    file="$1"
    spec="$2"
    ${pkgs.coreutils}/bin/mkdir -p "$(${pkgs.coreutils}/bin/dirname "$file")"
    [ -e "$file" ] || (umask 077 && ${pkgs.coreutils}/bin/touch "$file")
    tmp=$(${pkgs.coreutils}/bin/mktemp "$file.XXXXXX")
    if LC_ALL=C ${lib.getExe pkgs.gawk} -f ${./merge-ini.awk} "$spec" "$file" > "$tmp" && ! ${pkgs.diffutils}/bin/cmp -s "$tmp" "$file"; then
      ${pkgs.coreutils}/bin/chmod --reference="$file" "$tmp"
      ${pkgs.coreutils}/bin/mv "$tmp" "$file"
    else
      ${pkgs.coreutils}/bin/rm -f "$tmp"
    fi
  '';
in
{
  options.vlc = {
    enable = lib.mkEnableOption "VLC";
    package = lib.mkPackageOption pkgs "vlc" { };
    finalPackage = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = config.lib.nixGL.wrap cfg.package;
      defaultText = lib.literalExpression "config.lib.nixGL.wrap config.vlc.package";
      description = "The installed VLC, wrapped with nixGL where that is enabled";
    };
    settings = lib.mkOption {
      type = settingsType;
      default = { };
      description = "Keys set in vlcrc by section on every switch. Changes saved from VLC last until the next switch, and keys removed here keep their last value";
    };
    interfaceSettings = lib.mkOption {
      type = settingsType;
      default = { };
      description = "Keys set in vlc-qt-interface.conf by section on every switch, the same way as settings";
    };
  };

  config = lib.mkIf cfg.enable {

    # Install VLC
    home.packages = [ cfg.finalPackage ];

    vlc.settings = {

      # Dark minimal interface without the first run privacy prompt
      qt = {
        qt-minimal-view = 1;
        qt-dark-palette = 1;
        qt-privacy-ask = 0;
      };

      # Fetch cover art and metadata online
      core.metadata-network-access = 1;
    };

    vlc.interfaceSettings.MainWindow = {
      QtStyle = "Fusion";
      status-bar-visible = "false";
    };

    home.activation.vlcSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      run ${mergeIni} "${config.xdg.configHome}/vlc/vlcrc" ${specFile "vlcrc" cfg.settings}
      run ${mergeIni} "${config.xdg.configHome}/vlc/vlc-qt-interface.conf" ${specFile "interface" cfg.interfaceSettings}
    '';
  };
}

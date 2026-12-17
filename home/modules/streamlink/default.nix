{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.streamlink;

  # Named vlc so Streamlink still passes VLC's title argument, which this copies into the title VLC reports to media controls
  vlcWithTitle = pkgs.writeShellScriptBin "vlc" ''
    args=()
    while [ $# -gt 0 ]; do
      if [ "$1" = --input-title-format ] && [ $# -ge 2 ]; then
        args+=("$1" "$2" --meta-title "''${2//\$\$/\$}")
        shift 2
      else
        args+=("$1")
        shift
      fi
    done
    exec ${lib.getExe' config.vlc.finalPackage "vlc"} "''${args[@]}"
  '';
in
{
  options.streamlink = {
    enable = lib.mkEnableOption "Streamlink and Streamlink Twitch GUI";
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {

        # Title Twitch streams with the channel and stream title rather than the URL
        programs.streamlink = {
          enable = true;
          plugins.twitch.settings.title = "{author} - {title}";
        };

        # Install the last Streamlink Twitch GUI release from nixpkgs history
        multiverse = {
          enable = true;
          config.permittedInsecurePackages = [ "electron-25.9.0" ];

          # Waiting: nixpkgs#streamlink-twitch-gui-bin, then install it from nixpkgs in place of the pin
          pins.streamlink-twitch-gui-bin = "2.5.3";
        };
      }
      (lib.mkIf config.vlc.enable {

        # Streams piped into VLC have no title otherwise, which hides them from Noctalia's media controls
        programs.streamlink.settings.player = lib.getExe vlcWithTitle;
      })
    ]
  );
}

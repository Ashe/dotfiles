# Fluxer canary from the AppImage the fluxer-canary input's manifest names, wrapped like nixpkgs' fluxer-canary-bin
{
  lib,
  fetchurl,
  appimageTools,
  imagemagick,
  manifest,
}:

let
  pname = "fluxer-canary";
  release = lib.importJSON manifest;
  inherit (release) version;

  src = fetchurl {
    name = "${pname}-${version}.AppImage";
    inherit (release.files.appimage) url sha256;
  };

  desktopName = "app.fluxer.FluxerDesktopCanary";

  appimageContents = appimageTools.extract { inherit pname version src; };
in
appimageTools.wrapType2 {
  inherit pname version src;

  nativeBuildInputs = [ imagemagick ];

  # Electron loads these at runtime, and appimageTools' default environment lacks them
  extraPkgs =
    pkgs: with pkgs; [
      libnotify
      libappindicator
      speechd-minimal
      libva.out
    ];

  # Fluxer would otherwise write its own desktop entry pointing at the AppImage
  profile = ''
    export FLUXER_DISABLE_DESKTOP_FILE=1
  '';

  # The single 1024px icon isn't a size hicolor's index lists, so it's scaled into the standard ones
  extraInstallCommands = ''
    install -Dm444 ${appimageContents}/${desktopName}.desktop -t $out/share/applications

    substituteInPlace $out/share/applications/${desktopName}.desktop \
      --replace-fail 'Exec=AppRun' 'Exec=${pname}' \
      --replace-fail '"/opt/${pname}/${pname}"' '${pname}'

    install -Dm444 \
      ${appimageContents}/usr/share/icons/hicolor/1024x1024/apps/${pname}.png \
      $out/share/icons/hicolor/1024x1024/apps/${pname}.png

    for size in 16 24 32 48 64 128 256 512; do
      dir=$out/share/icons/hicolor/''${size}x''${size}/apps
      mkdir -p "$dir"
      magick \
        ${appimageContents}/usr/share/icons/hicolor/1024x1024/apps/${pname}.png \
        -resize ''${size}x''${size} "$dir/${pname}.png"
    done
  '';

  meta = {
    description = "Free and open source instant messaging and VoIP chat app (canary channel)";
    homepage = "https://fluxer.app";
    changelog = "https://fluxer.app/blog";
    license = lib.licenses.agpl3Plus;
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
    mainProgram = pname;
  };
}

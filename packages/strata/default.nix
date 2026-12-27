# Strata from upstream's AppImage, which downloads its engine and models itself, outside the Nix store
{
  lib,
  fetchurl,
  appimageTools,
  buildFHSEnv,
}:

let
  pname = "strata";
  version = "0.2.44";

  src = fetchurl {
    url = "https://github.com/Niko1221/Strata/releases/download/v${version}/Strata-${version}-linux-x86_64.AppImage";
    hash = "sha256-h8VgEL8X8Z3cZAqIr563XP/R+gam26+0DBE69diq9Hs=";
  };

  appimageContents = appimageTools.extract { inherit pname version src; };

  # The terminal version inside the AppImage, which serves models without the app
  cli = buildFHSEnv (
    appimageTools.defaultFhsEnvArgs
    // {
      pname = "${pname}-cli";
      inherit version;
      runScript = "${appimageContents}/usr/lib/Strata/control/bin/strata";
    }
  );
in
appimageTools.wrapType2 {
  inherit pname version src;

  extraInstallCommands = ''
    install -Dm444 ${appimageContents}/Strata.desktop $out/share/applications/strata-desktop.desktop

    substituteInPlace $out/share/applications/strata-desktop.desktop \
      --replace-fail 'Exec=strata-desktop' 'Exec=${pname}'

    install -Dm444 \
      ${appimageContents}/usr/share/icons/hicolor/512x512/apps/strata-desktop.png \
      -t $out/share/icons/hicolor/512x512/apps

    ln -s ${lib.getExe' cli "${pname}-cli"} $out/bin/${pname}-cli
  '';

  meta = {
    description = "Run large language models locally, with a chat app and an API for other tools";
    homepage = "https://github.com/Niko1221/Strata";
    changelog = "https://github.com/Niko1221/Strata/releases/tag/v${version}";
    license = lib.licenses.mit;
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
    mainProgram = pname;
  };
}

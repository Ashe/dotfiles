{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.chatterino;

  # Rebuilt from source with the patch, so only when something writes the theme file
  basePackage =
    if cfg.autoReloadTheme then
      cfg.package.overrideAttrs (old: {
        patches = (old.patches or [ ]) ++ [ ./theme-auto-reload.patch ];
      })
    else
      cfg.package;

  settingsFile = pkgs.writeText "chatterino-settings.json" (builtins.toJSON cfg.settings);

  # Merged in place so accounts and everything else set in the app survive
  mergeSettings = pkgs.writeShellScript "chatterino-merge-settings" ''
    dir="''${XDG_DATA_HOME:-$HOME/.local/share}/chatterino/Settings"
    file="$dir/settings.json"
    ${pkgs.coreutils}/bin/mkdir -p "$dir"
    if [ ! -s "$file" ]; then
      ${pkgs.coreutils}/bin/cp ${settingsFile} "$file"
      ${pkgs.coreutils}/bin/chmod 600 "$file"
    else
      tmp=$(${pkgs.coreutils}/bin/mktemp "$file.XXXXXX")
      if ${lib.getExe pkgs.jq} --slurpfile nix ${settingsFile} '. * $nix[0]' "$file" > "$tmp"; then
        ${pkgs.coreutils}/bin/chmod --reference="$file" "$tmp"
        ${pkgs.coreutils}/bin/mv "$tmp" "$file"
      else
        ${pkgs.coreutils}/bin/rm -f "$tmp"
      fi
    fi
  '';

  # Chatterino saves settings.json from memory, so merging at launch beats merging at activation while it's open
  package = pkgs.symlinkJoin {
    name = "chatterino-${basePackage.version}";
    inherit (basePackage) version meta;
    paths = [ basePackage ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/chatterino --run ${mergeSettings}
    '';
  };
in
{
  options.chatterino = {
    enable = lib.mkEnableOption "Chatterino";
    package = lib.mkPackageOption pkgs "chatterino2" { };
    autoReloadTheme = lib.mkEnableOption "reloading the selected theme whenever its file changes, by patching and building Chatterino from source";
    settings = lib.mkOption {
      inherit (pkgs.formats.json { }) type;
      default = { };
      description = "Settings merged into settings.json each time Chatterino starts. Changes made in the app last until the next launch, and keys removed here keep their last value";
    };
  };

  config = lib.mkIf cfg.enable {

    # Install Chatterino - a Twitch chat client
    home.packages = [ package ];

    chatterino.settings = {

      # Right click a username to reply, or mention them while holding the modifier
      behaviour = {
        usernameRightClickBehavior = 0;
        usernameRightClickBehaviorWithModifier = 1;
      };

      # Small thumbnails for links
      appearance.thumbnailSize = 100;
    };
  };
}

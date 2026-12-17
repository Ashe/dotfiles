{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.noctalia.localPlugins;

  pathsFile =
    paths:
    pkgs.writeText "paths.luau" ''
      return {
      ${lib.concatStrings (lib.mapAttrsToList (key: path: "  ${key} = \"${path}\",\n") paths)}}
    '';

  # Leave out the Nix files that configure the plugin, which Noctalia has no use for
  pluginFiles =
    name:
    let
      root = ./. + "/${name}";
    in
    lib.fileset.toSource {
      inherit root;
      fileset = lib.fileset.fileFilter (file: !file.hasExt "nix") root;
    };

  # Fails the build on a syntax error, a failing test.luau or a manifest problem, rather than in the running shell
  build =
    name: plugin:
    pkgs.runCommand "noctalia-plugin-${name}"
      {
        nativeBuildInputs = [
          pkgs.luau
          config.programs.noctalia.package
        ];
      }
      ''
        cp -r ${pluginFiles name} $out
        chmod -R u+w $out
        ${lib.optionalString (plugin.paths != { }) "cp ${pathsFile plugin.paths} $out/paths.luau"}

        for script in $(find $out -name '*.luau'); do
          luau-compile --null "$script"
        done

        if [ -e $out/test.luau ]; then
          luau $out/test.luau
          rm $out/test.luau
        fi

        HOME=$TMPDIR noctalia plugins lint $out
      '';

  # A path source finds each plugin in a folder named after the part of its id after the slash
  source = pkgs.runCommand "noctalia-local-plugins" { } ''
    mkdir $out
    ${lib.concatStrings (
      lib.mapAttrsToList (name: plugin: "cp -r ${build name plugin} $out/${name}\n") cfg
    )}
  '';
in
{
  # Plugins written here, each a folder of scripts with a default.nix that turns it on
  imports = [ ./blanket ];

  options.noctalia.localPlugins = lib.mkOption {
    type = lib.types.attrsOf (
      lib.types.submodule {
        options.paths = lib.mkOption {
          type = lib.types.attrsOf lib.types.str;
          default = { };
          description = "Store paths written to the plugin's paths.luau, so its scripts don't depend on Noctalia's PATH.";
        };
      }
    );
    default = { };
    description = "Plugins from this folder to load, each named after its folder and loaded as dotfiles/<name>.";
  };

  config = lib.mkIf config.noctalia.enable {
    programs.noctalia.settings.plugins = {

      # Setting this replaces the built-in list, so the official and community sources are repeated
      source =
        map
          (source: {
            kind = "git";
            inherit (source) name location;
          })
          [
            {
              name = "official";
              location = "https://github.com/noctalia-dev/official-plugins";
            }
            {
              name = "community";
              location = "https://github.com/noctalia-dev/community-plugins";
            }
          ]
        ++ lib.optional (cfg != { }) {
          name = "dotfiles";
          kind = "path";
          location = "${source}";
        };

      enabled = [

        # Official Umbriel integration: layout and submap widget, layout picker panel
        "noctalia/umbriel-companion"

        # Browse and apply wallpapers from wallhaven.cc, with its API key kept out of the world-readable store and in the settings window
        "noctalia/wallhaven"
      ]
      ++ map (name: "dotfiles/${name}") (lib.attrNames cfg);
    };
  };
}

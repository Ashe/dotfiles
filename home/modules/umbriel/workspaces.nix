{
  config,
  lib,
  pkgs,
  shared-lib,
  ...
}:

# Monitors, their workspaces, and the programs started on them at login
let
  cfg = config.umbriel;

  # A program started at login; a plain string is taken as its command
  program = lib.types.coercedTo lib.types.str (command: { inherit command; }) (
    lib.types.submodule (
      { config, ... }:
      {
        options = {
          command = lib.mkOption {
            type = lib.types.str;
            description = "Command line that starts the program.";
          };
          appId = lib.mkOption {
            type = lib.types.str;
            default = baseNameOf (lib.head (lib.splitString " " config.command));
            defaultText = lib.literalMD "the command's executable name";
            description = "Application ID its window opens with, as listed by `umbriel windows`.";
          };
          maximize = lib.mkOption {
            type = lib.types.bool;
            default = false;
            description = "Open the program's tiled windows maximized at login, as `window-toggle-maximize` would; windows that float by themselves, such as splash screens, are left alone.";
          };
        };
      }
    )
  );

  # One workspace on an output: its name, layout and the programs started on it at login
  workspaceType = lib.types.submodule {
    options = {
      name = lib.mkOption {
        type = with lib.types; nullOr str;
        default = null;
        description = "Name shown for this workspace, or null to show its position.";
      };
      layout = lib.mkOption {
        type =
          with lib.types;
          nullOr (enum [
            "scrolling"
            "dwindle"
            "master"
            "stacking"
          ]);
        default = null;
        description = "Layout mode for this workspace, or null to use the global default.";
      };
      programs = lib.mkOption {
        type = lib.types.listOf program;
        default = [ ];
        description = "Programs started at login and placed on this workspace.";
      };
    };
  };

  # Create each workspace as described in the config
  workspaces = lib.concatLists (
    lib.mapAttrsToList (
      output: outputCfg:
      lib.imap1 (index: workspace: {
        inherit output;
        inherit (workspace) layout programs;
        name = if workspace.name != null then workspace.name else toString index;
      }) outputCfg.workspaces
    ) cfg.outputs
  );

  # Apply rules that only apply at startup to set up the workspaces
  placementRules = lib.concatMap (
    workspace:
    lib.concatMap (
      program:
      let
        match = {
          app_id = "^${lib.escapeRegex program.appId}$";
          at_startup = true;
        };
      in
      [
        {
          inherit match;
          default_output = workspace.output;
          default_workspace = workspace.name;
        }
      ]
      # Kept apart so splash and sign-in windows, which float by themselves, still land on the workspace without being stretched
      ++ lib.optional program.maximize {
        match = match // {
          is_floating = false;
        };
        default_maximize = true;
      }
    ) workspace.programs
  ) workspaces;

  # Declare each workspace on its own output, which creates it at login and keeps it when empty
  workspaceRules = map (
    workspace:
    {
      inherit (workspace) name;
      home_output = workspace.output;
    }
    // lib.optionalAttrs (workspace.layout != null) { layout.mode = workspace.layout; }
  ) workspaces;
in
{
  options.umbriel = {
    outputs = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            settings = lib.mkOption {
              type = (pkgs.formats.toml { }).type;
              default = { };
              description = "Umbriel's `[output]` settings for this monitor, such as `mode` or `vrr`.";
            };
            workspaces = lib.mkOption {
              type = lib.types.listOf workspaceType;
              default = [ ];
              description = ''
                Workspaces on this monitor by position, so the first entry is
                workspace 1. They exist from login and stay when empty; more
                are added after them as needed, labelled by position.
              '';
            };
          };
        }
      );
      default = { };
      description = ''
        Monitors by connector or monitor name, as listed by `umbriel outputs`.
        Monitors not listed here get Umbriel's default numbered workspaces.
      '';
    };

    autostart = lib.mkOption {
      type = with lib.types; listOf str;
      default = [ ];
      description = "Commands started at login without a workspace, such as apps that sit in the tray.";
    };
  };

  config = lib.mkIf cfg.enable {
    programs.umbriel.settings = {

      # Start programs once the tray is up, so the ones with tray icons can register them
      general.autostart = map (command: "${shared-lib.waitForTray pkgs} ${command}") (
        cfg.autostart
        ++ lib.concatMap (workspace: map (program: program.command) workspace.programs) workspaces
      );

      # Each monitor's own settings, keeping at least as many workspaces as it lists
      output = lib.mapAttrs (
        _: outputCfg:
        lib.mkMerge [
          (lib.mkIf (outputCfg.workspaces != [ ]) {
            min_workspaces = lib.mkDefault (lib.length outputCfg.workspaces);
          })
          outputCfg.settings
        ]
      ) cfg.outputs;

      # Skipped when empty, as an empty rule list would discard the packaged rules
      workspace = lib.mkIf (workspaceRules != [ ]) workspaceRules;
      window_rule = lib.mkIf (placementRules != [ ]) placementRules;
    };
  };
}

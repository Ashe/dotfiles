{
  inputs,
  config,
  lib,
  pkgs,
  shared-lib,
  ...
}:

let
  cfg = config.umbriel;

  # Defaults to the flake's package, the same store path the NixOS module installs
  umbriel = config.programs.umbriel.package;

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
      inherit (workspace) name output;
    }
    // lib.optionalAttrs (workspace.layout != null) { layout.mode = workspace.layout; }
  ) workspaces;

  # Run a bind once per key press instead of repeating while held
  once = action: {
    inherit action;
    repeat = false;
  };

  # Step through the focused tab group first, then on to the neighbouring column
  # Relies on layout.tabs.wrap_focus being off, so the last tab leaves focus unchanged
  # The cheatsheet labels spawns by executable name, so this one script lists as "Focus-or-tab: left/right"
  focusOrTabScript = pkgs.writeShellScriptBin "focus-or-tab" ''
    case "$1" in
      left) tab=previous ;;
      right) tab=next ;;
      *) echo "usage: focus-or-tab left|right" >&2; exit 2 ;;
    esac
    focused() {
      ${lib.getExe umbriel} focused-window --json 2>/dev/null \
        | ${lib.getExe pkgs.jq} -r '"\(.id) \(.tabbed)"'
    }
    read -r before tabbed <<< "$(focused)"
    if [ "$tabbed" = true ]; then
      ${lib.getExe umbriel} msg column-focus-tab-$tab
      read -r after _ <<< "$(focused)"
      [ "$after" != "$before" ] && exit 0
    fi
    exec ${lib.getExe umbriel} msg window-focus-$1
  '';
  focusOrTab = direction: "spawn ${lib.getExe focusOrTabScript} ${direction}";
in
{
  imports = [ inputs.umbriel.homeModules.default ];

  options.umbriel = {
    enable = lib.mkEnableOption "umbriel";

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

    # The keybinds below open the default-* launchers from the defaults module
    defaults.enable = lib.mkDefault true;

    # Configure ~/.config/umbriel/config.toml
    programs.umbriel = {
      enable = true;

      settings = {

        # Start from the packaged config and only override what differs
        include.files = [ "${umbriel}/share/umbriel/config.toml" ];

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

        # Colors written by Noctalia's Umbriel template
        include.optional.files = [ "noctalia.toml" ];

        # Don't wrap-around when navigating between tabs
        layout.tabs.wrap_focus = false;

        # Finer steps for Mod+R / Mod+Shift+R, up to the full width
        layout.extent_presets = [
          0.25
          0.333
          0.5
          0.667
          0.75
          1.0
        ];

        # Disable mouse acceleration, matching the old COSMIC setting
        input.mouse.accel_profile = "flat";

        # Keys here merge into the packaged keybinds, mirroring the old COSMIC shortcuts
        keybinds = {

          # General
          "Mod+Slash" = once "cheatsheet-toggle";
          "Alt+Tab" = once "spawn noctalia msg window-switcher hold";
          "Mod+Tab" = once "spawn noctalia msg window-switcher hold";
          "Mod+W" = once "overview-toggle";
          "Mod+Shift+Escape" = once "spawn noctalia msg panel-toggle session";
          "Mod+Shift+S" = once "spawn default-screenshot";
          "Print" = once "spawn default-screenshot";
          "Mod+Q" = once "cursor-show";

          # Application shortcuts
          "Mod+Return" = once "spawn default-terminal";
          "Mod+E" = once "spawn default-file-manager";
          "Mod+B" = once "spawn default-browser";
          "Mod+Escape" = once "spawn missioncenter";

          # Window state
          "Mod+Shift+W" = once "window-close";
          "Mod+Shift+Ctrl+W" = once "window-kill";
          "Alt+F4" = once "window-close";
          "Mod+T" = once "column-toggle-tabbed";
          "Mod+Shift+T" = once "column-toggle-tab-bar";
          "Mod+S" = once "window-toggle-floating";
          "Mod+F" = once "window-toggle-fullscreen";
          "Mod+M" = once "window-toggle-maximize";
          "Mod+Shift+M" = once "window-toggle-maximize-to-edges";
          "Mod+P" = once "window-toggle-pinned";
          "Mod+X" = "window-swap-next";

          # Workspace/layout state
          "Mod+Y" = once "workspace-set-layout toggle";
          "Mod+V" = once "layout-toggle-split";

          # Window focus navigation
          "Mod+H" = focusOrTab "left";
          "Mod+Left" = focusOrTab "left";
          "Mod+J" = "window-focus-or-workspace-down";
          "Mod+Down" = "window-focus-or-workspace-down";
          "Mod+K" = "window-focus-or-workspace-up";
          "Mod+Up" = "window-focus-or-workspace-up";
          "Mod+L" = focusOrTab "right";
          "Mod+Right" = focusOrTab "right";

          # Move windows
          "Mod+Shift+H" = "window-move-left";
          "Mod+Shift+Left" = "window-move-left";
          "Mod+Shift+J" = "window-move-or-workspace-down";
          "Mod+Shift+Down" = "window-move-or-workspace-down";
          "Mod+Shift+K" = "window-move-or-workspace-up";
          "Mod+Shift+Up" = "window-move-or-workspace-up";
          "Mod+Shift+L" = "window-move-right";
          "Mod+Shift+Right" = "window-move-right";

          # Move columns
          "Mod+Shift+Ctrl+H" = "column-move-left";
          "Mod+Shift+Ctrl+Left" = "column-move-left";
          "Mod+Shift+Ctrl+L" = "column-move-right";
          "Mod+Shift+Ctrl+Right" = "column-move-right";

          # Focus workspaces
          "Mod+0" = "workspace-focus-last";
          "Mod+I" = "workspace-previous";
          "Mod+O" = "workspace-next";

          # Moving between workspaces
          "Mod+Shift+Ctrl+Up" = "window-move-to-workspace-previous";
          "Mod+Shift+Ctrl+K" = "window-move-to-workspace-previous";
          "Mod+Shift+I" = "window-move-to-workspace-previous";
          "Mod+Shift+Ctrl+Down" = "window-move-to-workspace-next";
          "Mod+Shift+Ctrl+J" = "window-move-to-workspace-next";
          "Mod+Shift+O" = "window-move-to-workspace-next";

          # Toggle key passthrough to the focused window (e.g. a VM)
          "Mod+Shift+Q" = {
            action = "shortcuts-inhibit-toggle";
            allow_when_inhibited = true;
            repeat = false;
          };
        };
      };
    };
  };
}

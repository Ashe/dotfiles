{
  inputs,
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.umbriel;

  # Defaults to the flake's package, the same store path the NixOS module installs
  umbriel = config.programs.umbriel.package;

  commands = import ./commands.nix { inherit lib pkgs umbriel; };

  # Run a bind once per key press instead of repeating while held
  once = action: {
    inherit action;
    repeat = false;
  };

  focusOrTab = direction: "spawn ${lib.getExe commands.focusOrTab} ${direction}";

  # Noctalia bar gestures, for the empty parts of the bar and the clock that can fill them
  barActions =
    let
      focus = direction: "exec ${lib.getExe commands.focusOrTab} ${direction}";
    in
    {
      right = "exec ${lib.getExe commands.toggleBarAndDock}";
      scroll_up = focus "left";
      scroll_down = focus "right";
      scroll_left = focus "left";
      scroll_right = focus "right";
    };
in
{
  imports = [
    inputs.umbriel.homeModules.default
    ./workspaces.nix
  ];

  options.umbriel.enable = lib.mkEnableOption "umbriel";

  config = lib.mkIf cfg.enable {

    # The keybinds below open the default-* launchers from the defaults module
    defaults.enable = lib.mkDefault true;

    # Scroll through windows and toggle the bar and dock with the mouse, as there's no horizontal scrolling otherwise
    programs.noctalia.settings = {
      bar.default.dead_zone.actions = barActions;
      widget.clock.actions = barActions;

      # The focused window's icon scrolls like the bar around it, and middle click closes that window
      widget.active_window.actions = {
        inherit (barActions)
          scroll_up
          scroll_down
          scroll_left
          scroll_right
          ;
        # Right click toggles maximise, like Mod+M
        right = "exec ${lib.getExe umbriel} msg window-toggle-maximize";
        middle = "exec ${lib.getExe umbriel} msg window-close";
      };

      # A button at the very start of the bar opens the workspace overview, replacing the top-left hot corner
      bar.default.start = lib.mkBefore [ "overview" ];
      widget.overview = {
        type = "custom_button";
        glyph = "layout-grid";
        tooltip = "Workspace overview";
        actions.left = "exec ${lib.getExe umbriel} msg overview-toggle";
      };
    };

    # Configure ~/.config/umbriel/config.toml
    programs.umbriel = {
      enable = true;

      settings = {

        # Start from the packaged config and only override what differs
        include.files = [ "${umbriel}/share/umbriel/config.toml" ];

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

        # The packaged config opens the overview from this corner, which the bar's overview button replaces
        hot_corners.top_left.enabled = false;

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

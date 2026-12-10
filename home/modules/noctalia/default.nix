{
  inputs,
  config,
  lib,
  ...
}:

{
  imports = [
    inputs.noctalia.homeModules.default
    ./themeing.nix
  ];

  options.noctalia.enable = lib.mkEnableOption "noctalia";

  config = lib.mkIf config.noctalia.enable {

    # Configure ~/.config/noctalia/config.toml
    # Anything changed in the settings window is saved separately and takes precedence
    programs.noctalia = {
      enable = true;

      settings = {
        shell = {

          # Show admin password prompts, e.g. for syncing the greeter, as Umbriel has no agent of its own
          polkit_agent = true;

          # Typing in Umbriel's overview searches the launcher
          umbriel_overview_type_to_launch_enabled = true;

          # Order Alt+Tab by most recently used rather than workspace layout
          window_switcher.mru = true;
        };

        # Official Umbriel integration: layout and submap widget, layout picker panel
        plugins.enabled = [ "noctalia/umbriel-companion" ];

        # Full-width bar with square corners
        bar.default = {
          radius = 0;
          margin_ends = 0;
          widget_spacing = 9;
          start = [
            "launcher"
            "workspaces"
            "bar"
          ];
          center = [ "clock" ];
          end = [
            "media"
            "weather"
            "tray"
            "notifications"
            "clipboard"
            "caffeine"
            "nightlight"
            "network"
            "bluetooth"
            "volume"
            "brightness"
            "battery"
            "control-center"
            "session"
          ];
        };

        # Umbriel companion widget
        widget.bar = {
          type = "noctalia/umbriel-companion:bar";
          anchor = true;
          enable_scroll = false;
          scroll_cycles_layout = false;
          show_layout_name = true;
          show_workspace_name = true;
        };

        control_center.width = 1000;
      };
    };
  };
}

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

        # Setting this replaces the built-in list, so the official and community sources are repeated
        plugins.source =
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
              {
                name = "luvcie-plugins";
                location = "https://github.com/luvcie/deskwidgets";
              }
            ];

        # Full-width bar with square corners
        bar.default = {
          radius = 0;
          margin_ends = 0;
          widget_spacing = 9;

          # The umbriel module binds right click and scrolling here too
          dead_zone.actions.left = "panel-toggle control-center";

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

        # Workspace names as plain labels, hiding workspaces with no windows
        widget.workspaces = {
          style = "minimal";
          focused_color = "on_surface";
          hide_when_empty = true;
          max_label_chars = 20;
        };

        # Weekday and date before the time
        widget.clock.format = "{:%a %-d %b  %H:%M}";

        control_center.width = 1000;

        # Allow volume above 100%, up to 150%
        audio.enable_overdrive = true;

        # Zoom between wallpapers, animating the first one at startup too
        wallpaper = {
          transition = [ "zoom" ];
          transition_on_startup = true;
        };

        # Melt into and out of the lock screen
        lockscreen.transition = [ "melt" ];
      };
    };
  };
}

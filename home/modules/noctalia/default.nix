{
  inputs,
  config,
  lib,
  pkgs,
  ...
}:

let
  noctalia = lib.getExe config.programs.noctalia.package;

  # Saved in the settings window layer like other runtime toggles, so it survives restarts until toggled back
  togglePureBlack = pkgs.writeShellScriptBin "toggle-pure-black" ''
    if [ "$(${noctalia} msg config-get theme.pure_black_dark)" = true ]; then
      value=false
    else
      value=true
    fi
    exec ${noctalia} msg config-set theme.pure_black_dark "$value"
  '';
in
{
  imports = [
    inputs.noctalia.homeModules.default
    ./themeing.nix
  ];

  options.noctalia.enable = lib.mkEnableOption "noctalia";

  config = lib.mkIf config.noctalia.enable {

    # Qt apps join the desktop through KDE's platform theme, which reads kdeglobals colors and brings KDE's file dialog
    qt = {
      enable = true;
      platformTheme = {
        name = "kde";
        # KIO's workers let the KDE file dialog list files in Qt apps outside KDE
        package = [
          pkgs.kdePackages.kio
          pkgs.kdePackages.plasma-integration
        ];
      };

      # Installed without overriding the style, so the platform theme picks Breeze from kdeglobals
      style.package = pkgs.kdePackages.breeze;
    };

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

        plugins.enabled = [

          # Official Umbriel integration: layout and submap widget, layout picker panel
          "noctalia/umbriel-companion"

          # Browse and apply wallpapers from wallhaven.cc, with its API key kept out of the world-readable store and in the settings window
          "noctalia/wallhaven"
        ];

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
          dead_zone.actions = {
            left = "panel-toggle control-center";

            # True black backgrounds in dark mode to spare an OLED screen, like the right-click bar and dock toggle
            middle = "exec ${lib.getExe togglePureBlack}";
          };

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
            "wallhaven"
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

        # Wallpapers from the bar: pick or scroll through them, or right click to browse Wallhaven
        widget.wallhaven = {
          type = "noctalia/wallhaven:wallhaven";
          actions = {
            left = "panel-toggle wallpaper";
            right = "panel-toggle noctalia/wallhaven:browser";
            scroll_up = "wallpaper-previous";
            scroll_down = "wallpaper-next";
          };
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

        # Control centre shortcuts, with Wallhaven in place of notifications
        control_center.shortcuts =
          map
            (type: {
              inherit type;
            })
            [
              "wifi"
              "bluetooth"
              "caffeine"
              "nightlight"
              "noctalia/wallhaven:shortcut"
              "power_profile"
            ];

        # Allow volume above 100%, up to 150%
        audio.enable_overdrive = true;

        # Zoom between wallpapers, animating the first one at startup too
        wallpaper = {
          transition = [ "zoom" ];
          transition_on_startup = true;

          # Also where Wallhaven saves, as it has no folder of its own set
          directory = "~/Pictures/Wallpapers";
        };

        # Melt into and out of the lock screen
        lockscreen.transition = [ "melt" ];
      };
    };
  };
}

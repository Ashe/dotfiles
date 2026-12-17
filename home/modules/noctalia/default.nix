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
          center = [
            "active_window"
            "clock"
          ];
          end = [
            "privacy"
            "media"
            "weather"
            "tray"
            "group:system-monitor"
            "notifications"
            "clipboard"
            "caffeine"
            "group:display"
            "group:connectivity"
            "group:audio"
            "brightness"
            "battery"
            "control-center"
            "wallpaper"
            "session"
          ];

          # Accordions that collapse to their first widget and unfold leftwards after half a second of hovering, so a passing pointer doesn't open them
          capsule_group =
            map
              (
                group:
                {
                  enabled = true;
                  accordion = true;
                  accordion_direction = "start";
                  accordion_delay_ms = 500;

                  # No visible capsule behind the group
                  fill = "surface_container";
                  opacity = 0.0;
                  padding = 0.0;
                  border_width = 0.0;
                }
                // group
              )
              [
                {
                  id = "system-monitor";
                  members = [
                    "sysmon"
                    "power_profile"
                    "cpu"
                    "Gpu_usage"
                    "ram"
                    "Disk_percentage"
                    "temp"
                  ];
                }
                {
                  id = "display";
                  members = [
                    "nightlight"
                    "theme_mode"
                  ];
                }
                {
                  id = "connectivity";
                  members = [
                    "network"
                    "bluetooth"
                    "network_rx"
                    "network_tx"
                  ];
                }
                {
                  id = "audio";
                  members = [
                    "volume"
                    "input_volume"
                  ];
                }
              ];
        };

        # Focused app's icon beside the clock
        widget.active_window = {
          display = "icon_only";
          min_length = 0;
        };

        # Microphone, camera and screen-sharing indicators, only while in use
        widget.privacy.hide_inactive = true;

        # Tray icons tucked behind a glyph until hovered
        widget.tray = {
          capsule = false;
          glyph = "dots";
          glyph_position = "after";
          peek = true;
        };

        # The system monitor accordion shows CPU temperature while collapsed
        widget.sysmon = {
          stat = "cpu_temp";
          show_value = false;
        };
        widget.Gpu_usage = {
          type = "sysmon";
          stat = "gpu_usage";
        };
        widget.Disk_percentage = {
          type = "sysmon";
          stat = "disk_used_pct";
        };
        widget.temp = {
          visualization = "graph";
          show_glyph = false;
          show_value = false;
          label_show_units = false;
        };

        # Network traffic as graphs in the connectivity accordion
        widget.network_rx.visualization = "graph";
        widget.network_tx.visualization = "graph";

        # Shown while a player is open, paused or not, with scrolling setting that player's volume rather than skipping tracks
        widget.media = {
          title_scroll = "on_hover";
          show_progress = true;
          hide_when_no_media = true;

          # Every wheel notch changes the volume, as Noctalia counts media commands like track skips and fires them once per gesture
          scroll_repeat = "steps";
          actions = {
            scroll_up = "media volume-up";
            scroll_down = "media volume-down";
          };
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

        # The built-in wallpaper button: pick or scroll through wallpapers, or right click to browse Wallhaven
        widget.wallpaper = {
          actions = {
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

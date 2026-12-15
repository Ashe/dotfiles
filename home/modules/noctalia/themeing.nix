{
  config,
  lib,
  pkgs,
  ...
}:

# Noctalia's palette carried into other apps, with the fonts and icons that go with it
{
  options.noctalia.themeing = {
    enable =
      lib.mkEnableOption "Noctalia theming for GTK, Qt, Umbriel, WezTerm, T3 Code, Chatterino, fonts and icons"
      // {
        default = true;
      };

    # Fluxer is installed as a plain package, so there's no module to follow
    fluxer.enable = lib.mkEnableOption "a Noctalia theme for Fluxer, imported once from its theme settings";
  };

  config = lib.mkIf (config.noctalia.enable && config.noctalia.themeing.enable) (
    lib.mkMerge [
      {

        programs.noctalia.settings = {

          # Write the palette into other apps' themes whenever it changes
          theme.templates = {
            enable_builtin_templates = true;
            builtin_ids = [

              # KDE/Qt apps such as Dolphin, via ~/.config/kdeglobals
              "kcolorscheme"

              # GTK apps, via ~/.config/gtk-*/gtk.css and the adw-gtk3 theme
              "gtk3"
              "gtk4"

              # Umbriel borders, tab bars and overview, via ~/.config/umbriel/noctalia.toml
              "umbriel"
            ];

            # Copies Papirus into ~/.local/share/icons and recolors its folders to match the accent
            enable_community_templates = true;
            community_ids = [ "papirus-icons" ];
          };
        };

        # Use a modern UI font, which the shell and apps pick up through the 'sans-serif' default
        home.packages = with pkgs; [
          inter
          papirus-icon-theme

          # The GTK templates restyle adw-gtk3 and switch between its light and dark variants
          adw-gtk3
        ];

        # Match GTK's font and icons to the Qt side; the GTK theme itself is left for Noctalia to switch
        dconf.settings."org/gnome/desktop/interface" = {
          font-name = "Inter 11";
          icon-theme = "Papirus-Dark";
        };
        fonts.fontconfig = {
          enable = true;
          defaultFonts.sansSerif = [ "Inter" ];
        };

        # Point KDE/Qt apps at the recolored Papirus, without taking over kdeglobals which Noctalia writes to
        home.activation.kdeIconTheme = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
          run ${pkgs.kdePackages.kconfig}/bin/kwriteconfig6 --file kdeglobals --group Icons --key Theme Papirus-Dark
        '';

        # Qt only reads kdeglobals colors through KDE's platform theme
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
      }
      (lib.mkIf config.wezterm.enable {

        # Write WezTerm's palette away from the built-in template's paths, whose leftover undo hook edits wezterm.lua and deletes colors/Noctalia.toml
        programs.noctalia.settings.theme.templates.user.wezterm-palette = {
          input_path = "${config.programs.noctalia.package}/share/noctalia/assets/templates/wezterm/wezterm.toml";
          output_path = "$XDG_CONFIG_HOME/wezterm/noctalia-palette.toml";
        };

        # Runs after the wezterm module's settings, so it overrides the default scheme only where Noctalia has written a palette
        programs.wezterm.extraConfig = lib.mkBefore ''
          local noctalia_palette = wezterm.config_dir .. "/noctalia-palette.toml"
          local palette_file = io.open(noctalia_palette)
          if palette_file then
            palette_file:close()
            wezterm.add_to_config_reload_watch_list(noctalia_palette)

            -- Not named "Noctalia", as the built-in template's undo hook looks for that line
            config.color_schemes = { ["Noctalia Shell"] = wezterm.color.load_scheme(noctalia_palette) }
            config.color_scheme = "Noctalia Shell"
          end
        '';
      })
      (lib.mkIf config.t3code.enable (
        let
          color = token: "{{ colors.${token}.default.hex }}";

          # T3 Code derives the rest of its palette from canvas and accent, with contrast checks
          t3Theme = pkgs.writeText "t3code-noctalia.json" (
            builtins.toJSON {
              version = 1;
              name = "Noctalia";
              appearance = "{{ mode }}";
              canvas = color "surface";
              accent = color "primary";
              colors = {
                accentForeground = color "on_primary";
                text = color "on_surface";
                textMuted = color "on_surface_variant";
                border = color "outline_variant";
                error = color "error";
                errorForeground = color "on_error";
                errorSurface = color "error_container";
                terminalBackground = color "terminal_background";
                terminalForeground = color "terminal_foreground";
                terminalCursor = color "terminal_cursor";
                terminalSelection = color "terminal_selection_bg";
              };
            }
          );

          # Hooks get no XDG expansion, so both sides use the path Nix knows
          rendered = "${config.xdg.stateHome}/noctalia/t3code-theme.json";
        in
        {

          # Publish the palette as T3 Code's theme, which its desktop and web apps pick up live
          programs.noctalia.settings.theme.templates.user.t3code-theme = {
            input_path = "${t3Theme}";
            output_path = rendered;
            post_hook = "${config.home.profileDirectory}/bin/t3 theme set ${rendered} --id noctalia";
          };
        }
      ))
      (lib.mkIf config.chatterino.enable (
        let
          color = token: "{{ colors.${token}.default.hex }}";

          # Chatterino reads #AARRGGBB for translucent colours
          alpha = a: token: "#${a}{{ colors.${token}.default.hex_stripped }}";

          tab = backgrounds: hover: line: text: {
            backgrounds = {
              regular = color backgrounds;
              hover = color hover;
              unfocused = color backgrounds;
            };
            line = {
              regular = color line;
              hover = color line;
              unfocused = color line;
            };
            text = color text;
          };

          # Anything left out falls back to Chatterino's own Dark or Light theme
          chatterinoTheme = pkgs.writeText "chatterino-noctalia.json" (
            builtins.toJSON {
              metadata = {

                # Chatterino names the icon colour, so light icons go with dark mode
                iconTheme = "{{ mode | replace: 'dark', 'swap' | replace: 'light', 'dark' | replace: 'swap', 'light' }}";
              };
              colors = {
                accent = color "primary";
                window = {
                  background = color "surface_container_lowest";
                  text = color "on_surface";
                };
                messages = {
                  backgrounds = {
                    regular = color "surface";
                    alternate = color "surface_container_low";
                  };
                  disabled = alpha "99" "surface";
                  highlightAnimationStart = alpha "6e" "on_surface";
                  highlightAnimationEnd = alpha "00" "on_surface";
                  selection = alpha "40" "primary";
                  textColors = {
                    regular = color "on_surface";
                    caret = color "on_surface";
                    link = color "primary";
                    system = color "on_surface_variant";
                    chatPlaceholder = color "outline";
                  };
                };
                scrollbars = {
                  background = "#00000000";
                  thumb = color "outline_variant";
                  thumbSelected = color "outline";
                };
                splits = {
                  background = color "surface";
                  messageSeperator = color "outline_variant";
                  dropPreview = alpha "30" "primary";
                  dropPreviewBorder = color "primary";
                  dropTargetRect = alpha "00" "primary";
                  dropTargetRectBorder = alpha "00" "primary";
                  resizeHandle = alpha "70" "primary";
                  resizeHandleBackground = alpha "20" "primary";
                  header = {
                    background = color "surface_container";
                    border = color "outline_variant";
                    text = color "on_surface";
                    focusedBackground = color "surface_container_highest";
                    focusedBorder = color "outline";
                    focusedText = color "primary";
                  };
                  input = {
                    background = color "surface_container";
                    backgroundPulse = color "primary_container";
                    text = color "on_surface";
                  };
                };
                tabs = {
                  dividerLine = color "outline_variant";
                  liveIndicator = color "error";
                  regular = tab "surface_container" "surface_container_high" "outline_variant" "on_surface_variant";
                  newMessage = tab "surface_container" "surface_container_high" "outline" "on_surface";
                  highlighted = tab "surface_container" "surface_container_high" "tertiary" "on_surface";
                  selected = tab "secondary_container" "secondary_container" "primary" "on_secondary_container";
                };
              };
            }
          );
        in
        {

          # Chatterino lists themes from its Themes folder at startup and follows the selected one live with the patch
          programs.noctalia.settings.theme.templates.user.chatterino-theme = {
            input_path = "${chatterinoTheme}";
            output_path = "$XDG_DATA_HOME/chatterino/Themes/Noctalia.json";
          };
          chatterino = {
            autoReloadTheme = true;
            settings.appearance.theme.name = "Noctalia.json";
          };
        }
      ))
      (lib.mkIf config.noctalia.themeing.fluxer.enable (
        let
          # Fluxer's solid base colours, leaving its translucent overlays and presence colours to sit on top
          fluxerColors =
            mode:
            let
              color = token: "{{ colors.${token}.${mode}.hex }}";
            in
            {
              "--background-primary" = color "surface";
              "--background-secondary" = color "surface_container_low";
              "--background-secondary-lighter" = color "surface_container";
              "--background-secondary-alt" = color "surface_container";
              "--background-textarea" = color "surface_container";
              "--background-channel-header" = color "surface_container";
              "--background-tertiary" = color "surface_container_high";
              "--guild-list-foreground" = color "surface_container_high";
              "--background-header-primary" = color "surface_container_highest";
              "--background-header-secondary" = color "surface_container_highest";
              "--background-header-primary-hover" = color "outline_variant";
              "--control-button-hover-bg" = color "surface_container_highest";
              "--control-button-active-bg" = color "outline_variant";
              "--text-primary" = color "on_surface";
              "--text-chat" = color "on_surface";
              "--text-secondary" = color "on_surface_variant";
              "--text-primary-muted" = color "on_surface_variant";
              "--text-chat-muted" = color "on_surface_variant";
              "--text-tertiary" = color "outline";
              "--text-tertiary-muted" = color "outline";
              "--text-tertiary-secondary" = color "outline";
              "--brand-primary" = color "primary";
              "--brand-primary-foreground" = color "primary";
              "--brand-secondary" = "color-mix(in srgb, ${color "primary"} 85%, ${color "on_primary"})";
              "--brand-primary-light" = "color-mix(in srgb, ${color "primary"} 60%, ${color "on_surface"})";
              "--text-on-brand-primary" = color "on_primary";
              "--text-on-brand-primary-light" = color "surface";
              "--text-link" = color "primary";
              "--text-selection" = "color-mix(in srgb, ${color "primary"} 35%, transparent)";
              "--focus-primary" = color "primary";
              "--border-color" = "color-mix(in srgb, ${color "outline_variant"} 60%, transparent)";
              "--border-color-hover" = color "outline_variant";
              "--border-color-focus" = color "primary";
              "--status-danger" = color "error";
              "--control-button-danger-text" = color "error";
              "--button-danger-fill" = color "error";
              "--button-danger-active-fill" = "color-mix(in srgb, ${color "error"} 85%, ${color "on_error"})";
              "--button-danger-text" = color "on_error";
            };

          # Fluxer sets its colours without !important, and inline from Theme Studio
          block =
            selector: mode:
            "${selector} {\n"
            + lib.concatStrings (
              lib.mapAttrsToList (name: value: "  ${name}: ${value} !important;\n") (fluxerColors mode)
            )
            + "}\n";

          # Each Fluxer theme gets the matching Noctalia palette, so it follows Fluxer's own light or dark choice
          fluxerTheme = pkgs.writeText "fluxer-noctalia.css" ''
            /**
             * @name Noctalia
             * @description Colours from the Noctalia shell's palette
             */

            ${block ":root,\n.theme-dark,\n.theme-coal,\n.theme-dark_legacy" "dark"}
            ${block ".theme-light" "light"}
          '';
        in
        {

          # Written to a folder of its own, which Fluxer watches once it's imported in its theme settings
          programs.noctalia.settings.theme.templates.user.fluxer-theme = {
            input_path = "${fluxerTheme}";
            output_path = "$XDG_DATA_HOME/noctalia/fluxer/noctalia.css";
          };
        }
      ))
    ]
  );
}

{
  config,
  lib,
  pkgs,
  ...
}:

# Noctalia's palette carried into other apps, with the fonts and icons that go with it
{
  options.noctalia.themeing.enable =
    lib.mkEnableOption "Noctalia theming for GTK, Qt, Umbriel, WezTerm, T3 Code, fonts and icons"
    // {
      default = true;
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
            package = pkgs.kdePackages.plasma-integration;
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
    ]
  );
}

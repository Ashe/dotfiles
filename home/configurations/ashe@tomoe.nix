{
  inputs,
  lib,
  pkgs,
  ...
}:

{
  ##################
  # Custom modules #
  ##################

  agents.enable = true;
  bash.enable = true;
  blanket.enable = true;
  btop.enable = true;
  chatterino.enable = true;
  claude.enable = true;
  codex.enable = true;
  defaults.enable = true;
  fastfetch.enable = true;
  flameshot.enable = true;
  fluxer.enable = true;
  luciole.enable = true;
  mangohud.enable = true;
  neovim.enable = true;
  noctalia.enable = true;
  ntfy.enable = true;
  obs-studio.enable = true;
  obsidian.enable = true;
  opencode.enable = true;
  starship.enable = true;
  strata.enable = true;
  streamlink.enable = true;
  t3code.enable = true;
  umbriel.enable = true;
  vlc.enable = true;
  wezterm.enable = true;
  yazi.enable = true;
  zed.enable = true;
  zen-browser = {
    enable = true;
    certificates = [ ../../nixos/configurations/lab/caddy-ca.crt ];
  };

  ##################
  # Configurations #
  ##################

  # Configure user experience
  home = {

    # Packages to install
    packages = with pkgs; [

      # Packages from inputs
      inputs.hytale-launcher.packages.${pkgs.stdenv.hostPlatform.system}.default
      inputs.self.packages.${pkgs.stdenv.hostPlatform.system}.ladybird

      # Programs
      bat
      bitwarden-desktop
      cheat-engine
      (discord.override {
        # Discord 1.0.171 dropped the module updater and only finds modules through localModulesRoot
        unwrappedDiscord = discord.unwrappedDiscord.overrideAttrs (old: {
          postInstall = (old.postInstall or "") + ''
            info=$out/opt/Discord/resources/build_info.json
            ${lib.getExe jq} --arg root "$out/opt/Discord/modules" '.localModulesRoot = $root' "$info" > build_info.json
            mv build_info.json "$info"
          '';
        });
      })
      gh
      gitea-cli
      glow
      halloy
      magic-wormhole-rs
      # Waiting: NixOS/nixpkgs#607267, then use plain mission-center
      (mission-center.overrideAttrs (old: {
        postPatch =
          lib.replaceStrings [ "debug/build/native" ] [ "debug/build/magpie-platform-linux/native" ]
            old.postPatch;
      }))
      sshfs
      tray-tui
      tree

      # Utilities
      xclip
    ];

    # Environment variables
    sessionVariables = {
      EDITOR = "nvim";
      VISUAL = "nvim";
    };
  };

  # Configure nixpkgs
  nixpkgs.config = {

    # Allow proprietary software
    allowUnfreePredicate = _: true;

    # nixpkgs marks every version insecure over possible adware, so a version pin would only break updates
    allowInsecurePredicate = pkg: lib.getName pkg == "cheat-engine";
  };

  # Configure programs
  programs = {

    # Configure git
    git = {
      settings.user = {
        name = "ashe";
        email = "git@aas.sh";
      };
      lfs.enable = true;
    };

    # Configure jj vcs
    jujutsu.settings.user = {
      name = "ashe";
      email = "git@aas.sh";
    };

    # Terminal UI client for jj
    jjui.enable = true;

    # Fuzzy file finding
    fzf.enable = true;

    # Alternative to find
    fd.enable = true;
  };

  # Main monitor, with its workspaces by position and the programs that open on them at login
  # Any workspaces added past these are labelled by position (5, 6, ...)
  umbriel.outputs."AOC 24G4 12VQ2HA007104" = {
    settings = {
      mode = "1920x1080@180";

      # FreeSync while a fullscreen window is focused, so games don't stutter below 180fps
      vrr = "fullscreen";

      # Let fullscreen games that ask for it present immediately for lower input latency
      tearing = true;
    };

    workspaces = [
      {
        name = "General";
        layout = "scrolling";
        programs = [
          {
            command = "ladybird";
            appId = "org.ladybird.Ladybird";
            maximize = true;
          }
        ];
      }
      {
        name = "Social";
        layout = "scrolling";
        programs = [
          {
            command = "discord";
            maximize = true;
          }
          {
            command = "fluxer-canary";
            appId = "app.fluxer.FluxerDesktopCanary";
            maximize = true;
          }
        ];
      }
      {
        name = "Gaming";
        layout = "scrolling";
        programs = [
          {
            command = "steam";
            maximize = true;
          }
        ];
      }
      {
        name = "Media";
        layout = "master";
      }
    ];
  };

  # Started at login without a workspace
  umbriel.autostart = [
    "streamlink-twitch-gui --tray"
    "blanket --hidden"
  ];

  # Enable discovery of fonts
  fonts.fontconfig.enable = true;
}

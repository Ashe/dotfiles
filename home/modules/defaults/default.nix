{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.defaults;

  xdgMime = "${pkgs.xdg-utils}/bin/xdg-mime";
  terminalExec = lib.getExe config.xdg.terminal-exec.package;

  # The kind (mime, terminal or command) decides how a category's default is applied
  categories = {
    browser = {
      kind = "mime";
      bin = "default-browser";
      description = "Web browser";
      # Firefox-style HTML aliases that Zen claims
      mimeTypes = [
        "x-scheme-handler/http"
        "x-scheme-handler/https"
        "text/html"
        "application/xhtml+xml"
        "application/x-extension-htm"
        "application/x-extension-html"
        "application/x-extension-shtml"
        "application/x-extension-xht"
        "application/x-extension-xhtml"
      ];
      default = [
        "org.ladybird.Ladybird.desktop"
        "zen-beta.desktop"
        "zen.desktop"
        "firefox.desktop"
        "google-chrome.desktop"
        "chromium-browser.desktop"
      ];
    };
    fileManager = {
      kind = "mime";
      bin = "default-file-manager";
      description = "File manager";
      mimeTypes = [ "inode/directory" ];
      default = [
        "dev.noctalia.luciole.desktop"
        "org.gnome.Nautilus.desktop"
        "yazi.desktop"
      ];
    };
    terminal = {
      kind = "terminal";
      bin = "default-terminal";
      description = "Terminal";
      default = [
        "org.wezfurlong.wezterm.desktop"
        "com.mitchellh.ghostty.desktop"
      ];
    };
    screenshot = {
      kind = "command";
      bin = "default-screenshot";
      description = "Interactive screenshot command";
      default = [ "flameshot gui" ];
    };
    agent = {
      kind = "command";
      bin = "default-agent";
      description = "Coding agent command that answers a single prompt and exits";
      default = [
        "claude --effort low --print"
        "opencode run"
      ];
    };
  };

  ofKind = kind: lib.filterAttrs (_: category: category.kind == kind) categories;

  # How each kind's launcher uses its arguments
  usage = {
    mime = bin: "`${bin}` opens the current default, passing on any URLs or paths.";
    terminal = bin: "`${bin}` opens it, and runs any arguments as a command inside it.";
    command =
      bin: "`${bin}` runs the first one whose program is on PATH, adding any arguments to the end.";
  };

  # Searched in the same order launchers use
  dataDirs = [
    config.xdg.dataHome
    "$newGenPath/home-path/share"
    "$HOME/.nix-profile/share"
    "/etc/profiles/per-user/${config.home.username}/share"
    "/run/current-system/sw/share"
    "/nix/var/nix/profiles/default/share"
    "${config.xdg.dataHome}/flatpak/exports/share"
    "/var/lib/flatpak/exports/share"
  ];

  # First installed desktop entry, skipping hidden ones
  firstInstalledApp = ''
    firstInstalledApp() {
      local id dir file
      for id in "$@"; do
        for dir in ${lib.concatMapStringsSep " " (dir: ''"${dir}"'') dataDirs}; do
          file="$dir/applications/$id"
          if [ -e "$file" ]; then
            if ! grep -q '^Hidden=true' "$file"; then
              echo "$id"
              return
            fi
            # Launchers use the first match, so a hidden one rules the ID out
            continue 2
          fi
        done
      done
    }
  '';

  # First command whose first word is on PATH
  firstInstalledCommand = ''
    firstInstalledCommand() {
      local candidate
      for candidate in "$@"; do
        if command -v "''${candidate%% *}" >/dev/null 2>&1; then
          echo "$candidate"
          return
        fi
      done
    }
  '';

  # Opens whatever is currently the default, even if set by hand
  mimeLauncher =
    category:
    let
      mimeType = lib.escapeShellArg (lib.head category.mimeTypes);
    in
    pkgs.writeShellScriptBin category.bin ''
      id=$(${xdgMime} query default ${mimeType})
      if [ -z "$id" ]; then
        echo ${lib.escapeShellArg "${category.bin}: no app is set or installed for"} ${mimeType} >&2
        exit 1
      fi
      exec ${pkgs.gtk3}/bin/gtk-launch "$id" "$@"
    '';

  terminalLauncher =
    category:
    pkgs.writeShellScriptBin category.bin ''
      exec ${terminalExec} "$@"
    '';

  # Runs the first installed command with any extra arguments
  commandLauncher =
    name: category:
    pkgs.writeShellScriptBin category.bin ''
      ${firstInstalledCommand}
      candidate=$(firstInstalledCommand ${lib.escapeShellArgs cfg.${name}})
      if [ -z "$candidate" ]; then
        echo ${lib.escapeShellArg "${category.bin}: none of these are installed: ${lib.concatStringsSep ", " cfg.${name}}"} >&2
        exit 127
      fi
      eval "exec $candidate \"\$@\""
    '';

  # Lists each default and its store path
  report = pkgs.writeShellScriptBin "defaults" ''
    ${firstInstalledCommand}

    # Finds a desktop entry's file the way launchers do
    desktopFile() {
      local dir dirs
      IFS=: read -ra dirs <<< "''${XDG_DATA_HOME:-$HOME/.local/share}:''${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
      for dir in "''${dirs[@]}"; do
        if [ -e "$dir/applications/$1" ]; then
          readlink -f "$dir/applications/$1"
          return
        fi
      done
    }

    row() {
      printf '%-14s %-32s %s\n' "$1" "''${2:-(none)}" "$3"
    }

    ${lib.concatStrings (
      lib.mapAttrsToList (name: category: ''
        id=$(${xdgMime} query default ${lib.escapeShellArg (lib.head category.mimeTypes)})
        row ${name} "$id" "$([ -n "$id" ] && desktopFile "$id")"
      '') (ofKind "mime")
    )}
    ${lib.concatStrings (
      lib.mapAttrsToList (name: _: ''
        id=$(${terminalExec} --print-id 2>/dev/null)
        row ${name} "$id" "$([ -n "$id" ] && desktopFile "$id")"
      '') (ofKind "terminal")
    )}
    ${lib.concatStrings (
      lib.mapAttrsToList (name: _: ''
        candidate=$(firstInstalledCommand ${lib.escapeShellArgs cfg.${name}})
        row ${name} "$candidate" "$([ -n "$candidate" ] && readlink -f "$(command -v "''${candidate%% *}")")"
      '') (ofKind "command")
    )}
  '';

  launcher =
    name: category:
    {
      mime = mimeLauncher category;
      terminal = terminalLauncher category;
      command = commandLauncher name category;
    }
    .${category.kind};
in
assert lib.assertMsg (!categories ? enable) "defaults: a category can't be called enable";
{
  options.defaults = {
    enable = lib.mkEnableOption "choosing default programs from ordered preference lists";
  }
  // lib.mapAttrs (
    _: category:
    lib.mkOption {
      type =
        with lib.types;
        listOf (if category.kind == "command" then str else strMatching ".+\\.desktop");
      inherit (category) default;
      description = ''
        ${category.description}, ${
          if category.kind == "command" then "as command lines" else "as desktop entry IDs"
        } in order of preference. ${usage.${category.kind} category.bin}
      '';
    }
  ) categories;

  config = lib.mkIf cfg.enable {

    assertions = [
      {
        assertion = config.xdg.terminal-exec.package != null;
        message = "defaults: xdg.terminal-exec.package must be set, as default-terminal runs it.";
      }
    ];

    # Launchers plus the `defaults` report
    home.packages = [ report ] ++ lib.mapAttrsToList launcher categories;

    # xdg-terminal-exec picks the first installed terminal
    xdg.terminal-exec = {
      enable = true;
      settings.default = lib.concatLists (lib.mapAttrsToList (name: _: cfg.${name}) (ofKind "terminal"));
    };

    # Applies the lists on every switch, only touching their own mime types
    home.activation.defaultApps = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
      ${firstInstalledApp}

      # setDefaultApp CATEGORY CANDIDATE... -- MIMETYPE...
      setDefaultApp() {
        local category="$1" id mimeType
        local -a candidates=() mimeTypes=()
        shift
        while [ "$1" != "--" ]; do
          candidates+=("$1")
          shift
        done
        shift
        mimeTypes=("$@")
        id=$(firstInstalledApp "''${candidates[@]}")
        if [ -z "$id" ]; then
          warnEcho "defaults: none of the $category options are installed, leaving its default unchanged"
          return
        fi
        for mimeType in "''${mimeTypes[@]}"; do
          if [ "$(${xdgMime} query default "$mimeType")" != "$id" ]; then
            run ${xdgMime} default "$id" "$mimeType" \
              || warnEcho "defaults: couldn't make $id the default for $mimeType"
          fi
        done
      }

      ${lib.concatStrings (
        lib.mapAttrsToList (name: category: ''
          setDefaultApp ${name} ${
            lib.escapeShellArgs cfg.${name}
          } -- ${lib.escapeShellArgs category.mimeTypes}
        '') (ofKind "mime")
      )}
      unset -f firstInstalledApp setDefaultApp
    '';
  };
}

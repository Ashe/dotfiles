{
  lib,
  pkgs,
  umbriel,
}:

# Scripts bound to keys in default.nix
{

  # Step through the focused tab group first, then on to the neighbouring column
  # Relies on layout.tabs.wrap_focus being off, so the last tab leaves focus unchanged
  # The cheatsheet labels spawns by executable name, so this one script lists as "Focus-or-tab: left/right"
  focusOrTab = pkgs.writeShellScriptBin "focus-or-tab" ''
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

  # Reserve space only while the bar and dock are always shown, so windows fill the screen when they auto-hide
  toggleBarAndDock = pkgs.writeShellScriptBin "toggle-bar-and-dock" ''
    if [ "$(noctalia msg config-get bar.default.smart_auto_hide)" = true ]; then
      shown=true hidden=false
    else
      shown=false hidden=true
    fi
    # Set as one table per target so the bar and dock never briefly overlap windows or leave a gap
    for target in bar.default dock; do
      noctalia msg config-set "$target" "{ smart_auto_hide = $hidden, auto_hide = false, reserve_space = $shown }"
    done
  '';
}

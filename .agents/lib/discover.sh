#!/usr/bin/env bash
# Prints home-manager news, option changes in enabled modules and new modules between two locks
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "$0")/common.sh"

usage="usage: discover.sh [-C repo] [--old <flake.lock>] --new <flake.lock> [--out <dir>]"
dir=$PWD
old=""
new=""
out=""
while [[ $# -gt 0 ]]; do
  case $1 in
    -C) dir=$2; shift 2 ;;
    --old) old=$(realpath "$2"); shift 2 ;;
    --new) new=$(realpath "$2"); shift 2 ;;
    --out) out=$2; shift 2 ;;
    *) die "$usage" ;;
  esac
done
[[ -n $new ]] || die "$usage"
use_repo "$dir"
out=${out:-$(run_dir discover)}
mkdir -p "$out/old" "$out/new"
out=$(realpath "$out")

listing=$("$lib_dir/outputs.sh" -C "$repo")
configs=()
while read -r kind name _; do
  case $kind in
    nixos) attr="nixosConfigurations.$name" ;;
    home) attr="homeConfigurations.\"$name\"" ;;
    *) continue ;;
  esac
  configs+=("$name")
  for side in old new; do
    lock=$old
    [[ $side == new ]] && lock=$new
    note "inspecting modules of $name ($side lock)"
    # A configuration that fails to evaluate is reported in the output instead of stopping the run
    if ! nix_eval "$lock" --json "$repo#$attr" --apply "import $lib_dir/discover.nix" \
      >"$out/$side/$name.json" 2>"$out/$side/$name.err"; then
      rm -f "$out/$side/$name.json"
      note "  failed, see $out/$side/$name.err"
    fi
  done
done <<<"$listing"

list=$(printf '"%s" ' "${configs[@]}")
nix eval --impure --raw --expr "import $lib_dir/discover-merge.nix { dir = \"$out\"; configs = [ $list ]; }"
finish 0 "printed the module report; raw results: $out"

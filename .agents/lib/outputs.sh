#!/usr/bin/env bash
# Lists the flake's outputs as "kind name system", and with --local only this machine's
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "$0")/common.sh"
# Other code reads stdout, so the result line goes to stderr
result_fd=2

dir=$PWD
local_only=false
while [[ $# -gt 0 ]]; do
  case $1 in
    -C) dir=$2; shift 2 ;;
    --local) local_only=true; shift ;;
    *) die "usage: outputs.sh [-C repo] [--local]" ;;
  esac
done
use_repo "$dir"

all=$(
  for kind in nixos home package; do
    case $kind in
      nixos) attr=nixosConfigurations ;;
      home) attr=homeConfigurations ;;
      package) attr=packages ;;
    esac
    nix_eval "" --raw "$repo#$attr" --apply "import $lib_dir/outputs.nix { kind = \"$kind\"; }" || exit 1
  done
)

if ! $local_only; then
  echo "$all"
  finish 0 "listed every output"
fi

host=$(hostname)
# This machine is the NixOS config named after the host plus the home config for this user on it
awk -v host="$host" -v home="$USER@$host" \
  '($1 == "nixos" && $2 == host) || ($1 == "home" && $2 == home)' <<<"$all"
finish 0 "listed this machine's outputs"

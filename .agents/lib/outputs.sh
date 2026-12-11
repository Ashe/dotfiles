#!/usr/bin/env bash
# Lists the flake's outputs as "kind name system", and with --local only this machine's
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "$0")/common.sh"
# Other code reads stdout, so the result line goes to stderr
result_fd=2

usage="usage: outputs.sh [-C repo] [--local | --mark-local]  (--mark-local adds a fourth column, local, to this machine's outputs)"
dir=$PWD
mode=all
while [[ $# -gt 0 ]]; do
  case $1 in
    -C) [[ $# -ge 2 ]] || die "$usage"; dir=$2; shift 2 ;;
    --local) mode=local; shift ;;
    --mark-local) mode=mark; shift ;;
    *) die "$usage" ;;
  esac
done
use_repo "$dir"

# getFlake reads a bare path as a path: flake that copies .jj and ignored files, so name git+file as the command line does
flake=$repo
if [[ -e $repo/.git ]]; then
  # A URL needs these escaped, while the command line took the path as it was
  url=${repo//%/%25}
  url=${url// /%20}
  url=${url//#/%23}
  flake=git+file://${url//\?/%3F}
fi
# Paths go through the environment so no path needs quoting inside the expression
export OUTPUTS_LIB=$lib_dir/outputs.nix OUTPUTS_FLAKE=$flake
all=$(nix_eval "" --raw --expr 'import (builtins.getEnv "OUTPUTS_LIB") (builtins.getFlake (builtins.getEnv "OUTPUTS_FLAKE"))') || die "the flake's outputs don't evaluate"

if [[ $mode == all ]]; then
  echo "$all"
  finish 0 "listed every output"
fi

host=$(hostname)
# This machine is the NixOS config named after the host plus the home config for this user on it
awk -v host="$host" -v home="$USER@$host" -v mode="$mode" '
  { mine = ($1 == "nixos" && $2 == host) || ($1 == "home" && $2 == home) }
  mode == "local" && mine { print }
  mode == "mark" { print $0 (mine ? " local" : "") }
' <<<"$all"
[[ $mode == local ]] && finish 0 "listed this machine's outputs"
finish 0 "listed every output, marking this machine's"

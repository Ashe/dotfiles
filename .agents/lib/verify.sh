#!/usr/bin/env bash
# Evaluates every configuration and builds every x86_64-linux output one at a time, reporting all failures
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "$0")/common.sh"

usage="usage: verify.sh [-C repo] [--only name[,name...]] [--eval-only] [--out <dir>]"
dir=$PWD
only=""
build=true
out=""
while [[ $# -gt 0 ]]; do
  case $1 in
    -C) dir=$2; shift 2 ;;
    --only) only=",$2,"; shift 2 ;;
    --eval-only) build=false; shift ;;
    --out) out=$2; shift 2 ;;
    *) die "$usage" ;;
  esac
done
use_repo "$dir"
out=${out:-$(scratch)}
mkdir -p "$out"
out=$(realpath "$out")
note "logs: $out"

local_outputs=$("$lib_dir/outputs.sh" -C "$repo" --local | awk '{print $2}')
failed=()
report() {
  printf '%-6s %-5s %s\n' "$1" "$2" "$3"
  [[ $2 == ok ]] || failed+=("$1 $3")
}

listing=$("$lib_dir/outputs.sh" -C "$repo")
mapfile -t outputs <<<"$listing"
selected=()
for line in "${outputs[@]}"; do
  read -r _ name _ <<<"$line"
  [[ -z $only || $only == *",$name,"* ]] && selected+=("$line")
done
[[ ${#selected[@]} -gt 0 ]] || die "no outputs match --only"

for line in "${selected[@]}"; do
  read -r kind name _ <<<"$line"
  case $kind in
    nixos) attr="nixosConfigurations.$name.config.system.build.toplevel.drvPath" ;;
    home) attr="homeConfigurations.\"$name\".activationPackage.drvPath" ;;
    package) continue ;;
  esac
  note "evaluating $name"
  # Pure, like a real build, so an eval that only works impurely still fails here
  if nix eval --no-write-lock-file --option warn-dirty false --raw "$repo#$attr" >"$out/$name.eval.log" 2>&1; then
    report eval ok "$name"
  else
    report eval FAIL "$name"
  fi
done

if $build; then
  for line in "${selected[@]}"; do
    read -r kind name system <<<"$line"
    # An output that failed to evaluate has no known system, so try to build it and let that report the failure
    [[ $system == x86_64-linux || $system == unknown ]] || continue
    # The package diff compares against this machine, so it only means something for its own outputs
    diff=never
    grep -qxF "$name" <<<"$local_outputs" && diff=auto
    case $kind in
      nixos) cmd=(nh os build "$repo" -H "$name" --diff "$diff" --out-link "$out/result-$name") ;;
      home) cmd=(nh home build "$repo" -c "$name" --diff "$diff" --out-link "$out/result-$name") ;;
      package) cmd=(nix build --no-link "$repo#packages.$system.$name") ;;
    esac
    note "building $name (waiting for other builds first)"
    if flock "$(build_lock)" "${cmd[@]}" >"$out/$name.build.log" 2>&1; then
      report build ok "$name"
    else
      report build FAIL "$name"
    fi
  done
fi

# Out-links would keep every build alive as a GC root
rm -f "$out"/result-*

echo
if [[ ${#failed[@]} -eq 0 ]]; then
  echo "all passed"
  if $build; then echo "package diffs for this machine: $out/<name>.build.log"; fi
else
  echo "failed:"
  printf -- "- %s\n" "${failed[@]}"
  echo "see $out/<name>.eval.log and $out/<name>.build.log"
  exit 1
fi

#!/usr/bin/env bash
# Prints which flake inputs move between two lock files, with dates and compare links
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "$0")/common.sh"

[[ $# -eq 2 ]] || die "usage: lock-diff.sh <old flake.lock> <new flake.lock>"
old=$(realpath "$1")
new=$(realpath "$2")

day() {
  if [[ $1 == - ]]; then echo "-"; else date -u -d "@$1" +%F; fi
}

rows=$(nix eval --impure --raw --expr "import $lib_dir/lock-diff.nix { old = $old; new = $new; }")

unchanged=()
moved=0
printf '%s\n' "| input | kind | from | to | days | compare |" "|---|---|---|---|---|---|"
while IFS=$'\t' read -r status scope key type src orev nrev ots nts; do
  [[ -z $status ]] && continue
  if [[ $status == same ]]; then
    [[ $scope == direct ]] && unchanged+=("$key")
    continue
  fi
  moved=$((moved + 1))
  link="-"
  if [[ $type == github && $status == changed ]]; then
    link="https://github.com/$src/compare/${orev:0:12}...${nrev:0:12}"
  fi
  days="-"
  if [[ $ots != - && $nts != - ]]; then
    days=$(((nts - ots) / 86400))
  fi
  from="${orev:0:10} $(day "$ots")"
  to="${nrev:0:10} $(day "$nts")"
  [[ $status == added ]] && from="(new)"
  [[ $status == removed ]] && to="(removed)"
  echo "| $key | $scope | $from | $to | $days | $link |"
done <<<"$rows"

echo
echo "moved: $moved"
echo "unchanged direct inputs: ${unchanged[*]:-none}"
finish 0 "printed the input table"

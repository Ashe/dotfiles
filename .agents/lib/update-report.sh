#!/usr/bin/env bash
# Previews a flake update in one pass: which inputs move, which packages change version, and home-manager news, option and module changes
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "$0")/common.sh"

usage="usage: update-report.sh [-C repo] [--inputs a,b] | update-report.sh [-C repo] [--old <flake.lock> | --old-rev <rev>] --new <flake.lock>  (exit 0 report printed, 2 usage or tool error)"
dir=$PWD
inputs=""
old=""
old_rev=""
new=""
while [[ $# -gt 0 ]]; do
  case $1 in
    -C) dir=$2; shift 2 ;;
    --inputs) inputs=$2; shift 2 ;;
    --old) old=$(realpath -e "$2") || die "no such lock file: $2"; shift 2 ;;
    --old-rev) old_rev=$2; shift 2 ;;
    --new) new=$(realpath -e "$2") || die "no such lock file: $2"; shift 2 ;;
    *) die "$usage" ;;
  esac
done
[[ -n $old && -n $old_rev ]] && die "--old and --old-rev don't mix"
[[ -n $new && -n $inputs ]] && die "--inputs only applies when this resolves the candidate lock itself"
[[ -z $new && ( -n $old || -n $old_rev ) ]] && die "--old and --old-rev need --new"
use_repo "$dir"
out=$(run_dir update-report)
mkdir -p "$out/old" "$out/new"
note "raw results: $out"

hashes=""
if [[ -z $new ]]; then
  # flake.lock must stay byte-identical, so the candidate goes into the run dir and the hash is checked after
  before=$(sha256sum "$repo/flake.lock")
  cp -- "$repo/flake.lock" "$out/flake.lock.orig"
  IFS=, read -ra names <<<"$inputs"
  note "resolving a candidate lock"
  rc=0
  (cd "$repo" && nix flake update "${names[@]}" --output-lock-file "$out/flake.lock") 2>&1 | { grep -v '^fetching ' || true; } >&2 || rc=$?
  if [[ $(sha256sum "$repo/flake.lock") != "$before" ]]; then
    cp -- "$out/flake.lock.orig" "$repo/flake.lock"
    die "flake.lock changed while resolving the candidate, so it was put back"
  fi
  # nix may skip writing a lock that matches the current one, which means nothing moved
  [[ -s $out/flake.lock || $rc -ne 0 ]] || cp -- "$out/flake.lock.orig" "$out/flake.lock"
  [[ -s $out/flake.lock ]] || die "nix flake update failed and wrote no candidate lock"
  new=$out/flake.lock
  hashes="; flake.nix $(sha256sum "$repo/flake.nix" | cut -c1-64); flake.lock $(cut -c1-64 <<<"$before")"
elif [[ -n $old_rev ]]; then
  jj -R "$repo" file show -r "$old_rev" root:flake.lock >"$out/old.lock" || die "can't read flake.lock at $old_rev"
  old=$out/old.lock
fi
old_file=${old:-$repo/flake.lock}

day() {
  if [[ $1 == - ]]; then echo "-"; else date -u -d "@$1" +%F; fi
}

# Inputs that move, with dates and compare links
inputs_table() {
  local unchanged=() moved=0 status scope key type src orev nrev ots nts link days from to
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
}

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
    note "evaluating $name ($side lock)"
    # A configuration that fails to evaluate is reported in the output instead of stopping the run
    if nix_eval "$lock" --json "$repo#$attr" --apply "import $lib_dir/update-facts.nix { }" \
      >"$out/$side/$name.json" 2>"$out/$side/$name.err"; then
      continue
    fi
    rm -f "$out/$side/$name.json"
    # tryEval can't catch everything, so retry each half alone and keep whichever evaluates
    for part in packages modules; do
      note "  retrying $part only"
      nix_eval "$lock" --json "$repo#$attr" --apply "import $lib_dir/update-facts.nix { part = \"$part\"; }" \
        >"$out/$side/$name.$part.json" 2>"$out/$side/$name.$part.err" || {
        rm -f "$out/$side/$name.$part.json"
        note "  $part failed, see $out/$side/$name.$part.err"
        continue
      }
    done
  done
done <<<"$listing"

# Everything that can fail runs first, so a failure never leaves a partial report
rows=$(nix eval --impure --raw --expr "import $lib_dir/update-inputs.nix { old = $old_file; new = $new; }") || die "couldn't compare the locks"
inputs_md=$(inputs_table)
list=$(printf '"%s" ' "${configs[@]}")
merge="import $lib_dir/update-merge.nix { dir = \"$out\"; configs = [ $list ]; }"
packages_md=$(nix eval --impure --raw --expr "($merge).packagesReport") || die "couldn't merge the package results"
modules_md=$(nix eval --impure --raw --expr "($merge).modulesReport") || die "couldn't merge the module results"
printf '## Inputs\n\n%s\n\n## Packages\n\n%s\n\n## Modules\n\n%s\n' "$inputs_md" "$packages_md" "$modules_md" >"$out/report.md"
cat "$out/report.md"
finish 0 "report in $out/report.md; candidate lock $new$hashes"

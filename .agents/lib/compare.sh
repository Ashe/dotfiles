#!/usr/bin/env bash
# Compares evaluated values or whole derivation closures between two revisions, ignoring what changes with every commit
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "$0")/common.sh"

usage="usage: compare.sh [-C repo] --from <rev> [--to <rev>] [--apply <nix function>] <attr>... | compare.sh [-C repo] --from <rev> [--to <rev>] --toplevel <config>...  (exit 0 same, 1 differs, 2 usage or tool error)"
dir=$PWD
from=""
to="@"
apply=""
toplevel=false
targets=()
while [[ $# -gt 0 ]]; do
  case $1 in
    -C) dir=$2; shift 2 ;;
    --from) from=$2; shift 2 ;;
    --to) to=$2; shift 2 ;;
    --apply) apply=$2; shift 2 ;;
    --toplevel) toplevel=true; shift ;;
    -*) die "$usage" ;;
    *) targets+=("$1"); shift ;;
  esac
done
[[ -n $from && ${#targets[@]} -gt 0 ]] || die "$usage"
$toplevel && [[ -n $apply ]] && die "--apply only works on attrs"
use_repo "$dir"
gitdir=$(jj -R "$repo" git root) || die "can't find the git repo behind $repo"
out=$(run_dir compare)
# Closures leave hundreds of megabytes behind, so keep only the diffs the output points at
printf -v cleanup 'rm -f -- %q/*.json %q/*.txt %q/*.err && rmdir %q 2>/dev/null' "$out" "$out" "$out" "$out"
on_exit "$cleanup"

# Sets commit, since die inside $(...) would only end the subshell
commit_of() {
  local ids
  ids=$(jj -R "$repo" log --ignore-working-copy --no-graph -r "$1" -T 'commit_id ++ "\n"') || die "can't resolve $1"
  [[ $(wc -l <<<"$ids") -eq 1 && -n $ids ]] || die "$1 must name exactly one revision"
  commit=$ids
}
commit_of "$from"
old=$commit
commit_of "$to"
new=$commit
note "comparing ${old:0:12} ($from) with ${new:0:12} ($to)"
if [[ -n $(jj -R "$repo" diff --ignore-working-copy --from "$old" --to "$new" --summary flake.lock) ]]; then
  note "warning: flake.lock differs between them, so input changes will show too"
fi

url() {
  echo "git+file://$gitdir?rev=$1&allRefs=1"
}
flake() {
  echo "builtins.getFlake \"$(url "$1")\""
}

differs=()
if ! $toplevel; then
  for attr in "${targets[@]}"; do
    for side in old new; do
      rev=$old
      [[ $side == new ]] && rev=$new
      nix eval --impure --raw --option warn-dirty false --expr "import $lib_dir/compare-attr.nix {
        flake = $(flake "$rev");
        select = f: f.$attr;
        apply = ${apply:-null};
      }" >"$out/$side.txt" 2>"$out/$side.err" || {
        cat "$out/$side.err" >&2
        die "couldn't evaluate $attr at $side revision"
      }
    done
    if diff -u --label "$attr ($from)" --label "$attr ($to)" "$out/old.txt" "$out/new.txt"; then
      echo "same: $attr"
    else
      differs+=("$attr")
    fi
  done
  [[ ${#differs[@]} -eq 0 ]] || finish 1 "differs: ${differs[*]}"
  finish 0 "same: ${targets[*]}"
fi

for name in "${targets[@]}"; do
  # Only the attr names at the newer revision are read, so this stays fast and ignores the working copy
  kind=""
  for set in nixos home; do
    [[ -n $(nix eval --raw --option warn-dirty false "$(url "$new")#${set}Configurations" --apply "c: if c ? \"$name\" then \"yes\" else \"\"") ]] && kind=$set && break
  done
  case $kind in
    nixos) attr="nixosConfigurations.$name.config.system.build.toplevel.drvPath" ;;
    home) attr="homeConfigurations.\"$name\".activationPackage.drvPath" ;;
    *) die "not a configuration: $name" ;;
  esac
  for side in old new; do
    rev=$old
    [[ $side == new ]] && rev=$new
    note "evaluating $name at $side revision"
    drv=$(nix eval --raw --option warn-dirty false "$(url "$rev")#$attr") || die "couldn't evaluate $name"
    nix derivation show -r "$drv" >"$out/$side.json" || die "couldn't read the closure of $name"
    note "normalising its closure"
    nix eval --impure --raw --expr "import $lib_dir/compare-drvs.nix {
      file = \"$out/$side.json\";
      flake = $(flake "$rev");
    }" >"$out/$name.$side.txt" || die "couldn't normalise the closure of $name"
  done
  if diff -u --label "$name ($from)" --label "$name ($to)" "$out/$name.old.txt" "$out/$name.new.txt" >"$out/$name.diff"; then
    echo "same: $name"
    rm -f "$out/$name.diff"
    continue
  fi
  differs+=("$name")
  # Every line starts with the derivation's name, so the changed ones are the names on either side of the diff
  changed=$(grep -E '^[-+][^-+]' "$out/$name.diff" | cut -c2- | cut -d' ' -f1 | sort -u)
  echo "differs: $name, derivations that changed: $(paste -sd' ' <<<"$changed")"
  head -n 200 "$out/$name.diff"
  if [[ $(wc -l <"$out/$name.diff") -gt 200 ]]; then
    echo "... full diff: $out/$name.diff"
  else
    rm -f "$out/$name.diff"
  fi
done
[[ ${#differs[@]} -eq 0 ]] || finish 1 "differs: ${differs[*]}"
finish 0 "same: ${targets[*]}"

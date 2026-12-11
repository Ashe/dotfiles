#!/usr/bin/env bash
# Checks the flake, evaluates every configuration and lists what would build locally, or with --build only evaluates and builds the outputs named
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "$0")/common.sh"

usage="usage: verify.sh [-C repo] [--only name[,name...]] [--build name|local|all[,...]]  (exit 0 all passed, 1 something failed, 2 usage or tool error)"
dir=$PWD
only=""
build=""
while [[ $# -gt 0 ]]; do
  case $1 in
    -C) dir=$2; shift 2 ;;
    --only) only=",$2,"; shift 2 ;;
    --build) build="${build:+$build,}$2"; shift 2 ;;
    *) die "$usage" ;;
  esac
done
[[ -n $build ]] && refuse_if_wrapped
use_repo "$dir"
out=$(run_dir verify)
note "logs: $out"
# Out-links would keep every build alive as a GC root
printf -v cleanup 'rm -f -- %q/result-*' "$out"
on_exit "$cleanup"
# A flake that doesn't evaluate at all is a failed check, not a broken script
listing=$("$lib_dir/outputs.sh" -C "$repo") || finish 1 "FAIL the flake's outputs don't evaluate, see the error above"
local_outputs=$("$lib_dir/outputs.sh" -C "$repo" --local | awk '{print $2}') || finish 1 "FAIL this machine's outputs don't evaluate, see the error above"
failed=()
report() {
  printf '%-6s %-5s %s\n' "$1" "$2" "$3"
  [[ $2 == ok ]] || failed+=("$1 $3")
}

mapfile -t outputs <<<"$listing"
declare -A system_of=() kind_of=()
selected=()
for line in "${outputs[@]}"; do
  read -r kind name system <<<"$line"
  system_of[$name]=$system
  kind_of[$name]=$kind
  [[ -z $only || $only == *",$name,"* ]] && selected+=("$name")
done
[[ ${#selected[@]} -gt 0 ]] || die "no outputs match --only"

# Resolve --build into names up front so a typo stops the run before anything slow
declare -A wanted=()
to_build=()
if [[ -n $build ]]; then
  IFS=, read -ra items <<<"$build"
  for item in "${items[@]}"; do
    case $item in
      "") continue ;;
      # An output that fails to evaluate has no known system, so keep it and let its eval report the failure
      all) for name in "${selected[@]}"; do [[ ${system_of[$name]} == x86_64-linux || ${system_of[$name]} == unknown ]] && wanted[$name]=1; done ;;
      local) for name in "${selected[@]}"; do grep -qxF "$name" <<<"$local_outputs" && wanted[$name]=1; done ;;
      *)
        [[ -n ${system_of[$item]+x} ]] || die "unknown output for --build: $item"
        [[ -z $only || $only == *",$item,"* ]] || die "--build $item is outside --only"
        wanted[$item]=1
        ;;
    esac
  done
  for name in "${selected[@]}"; do
    [[ -n ${wanted[$name]+x} ]] && to_build+=("$name")
  done
  [[ ${#to_build[@]} -gt 0 ]] || die "--build $build matches nothing in this selection"
  # A build run only needs the eval of what it builds, since a run without --build did the checks
  selected=("${to_build[@]}")
fi
checks=true
[[ -n $build ]] && checks=false

# Flake check covers every output, so a narrowed run skips it
if $checks && [[ -z $only ]]; then
  note "running nix flake check"
  if nix flake check --no-build --no-write-lock-file --option warn-dirty false "$repo" >"$out/flake-check.log" 2>&1; then
    report check ok flake
  else
    report check FAIL flake
  fi
fi

evaluated=()
for name in "${selected[@]}"; do
  system=${system_of[$name]}
  case ${kind_of[$name]} in
    nixos) attr="nixosConfigurations.$name.config.system.build.toplevel.drvPath" ;;
    home) attr="homeConfigurations.\"$name\".activationPackage.drvPath" ;;
    package) attr="packages.$system.$name.drvPath" ;;
  esac
  note "evaluating $name"
  # Pure, like a real build, so an eval that only works impurely still fails here
  if nix eval --no-write-lock-file --option warn-dirty false --raw "$repo#$attr" >"$out/$name.drv" 2>"$out/$name.eval.log"; then
    report eval ok "$name"
    evaluated+=("$name")
  else
    report eval FAIL "$name"
  fi
done

# What isn't in a binary cache or this store would be built here, which hints at Hydra failures or source builds
cache_note() {
  printf '%-6s %-5s %s\n' cache "$1" "$2"
}
cache_logs=false
if $checks; then
  for name in "${evaluated[@]}"; do
    note "checking the cache for $name"
    drv=$(<"$out/$name.drv")
    if ! nix build --dry-run "$drv^*" >"$out/$name.dry-run.log" 2>&1; then
      cache_note "?" "$name: dry run failed, see $out/$name.dry-run.log"
      continue
    fi
    awk '/will be fetched/ { exit } /^ +\/nix\/store\/.*\.drv$/ { print $1 }' "$out/$name.dry-run.log" >"$out/$name.to-build"
    if [[ ! -s $out/$name.to-build ]]; then
      cache_note ok "$name: nothing to build here"
      continue
    fi
    json=$out/$name.derivations.json
    # Paths go through the environment because names like ashe@tomoe aren't valid Nix path literals
    export CACHE_CHECK_LIB=$lib_dir/cache-check.nix CACHE_CHECK_FILE=$json
    check='import (builtins.getEnv "CACHE_CHECK_LIB") { file = builtins.getEnv "CACHE_CHECK_FILE"; full = FULL; }'
    if nix derivation show --stdin <"$out/$name.to-build" >"$json" 2>"$out/$name.cache.err" \
      && summary=$(nix eval --impure --raw --expr "${check/FULL/false}" 2>>"$out/$name.cache.err") \
      && nix eval --impure --raw --expr "${check/FULL/true}" >"$out/$name.cache.log" 2>>"$out/$name.cache.err"; then
      cache_note note "$name: $summary"
      cache_logs=true
    else
      cache_note "?" "$name: couldn't summarise, see $out/$name.cache.err"
    fi
  done
fi

# The lock's waiting notes go to the terminal while the build itself goes to its log
# shellcheck disable=SC2329 # called through with_build_lock
logged() {
  "${@:2}" >"$1" 2>&1
}

built_local=false
for name in "${to_build[@]}"; do
  if [[ ${system_of[$name]} != x86_64-linux && ${system_of[$name]} != unknown ]]; then
    note "skipping the build of $name: it's ${system_of[$name]}, not x86_64-linux"
    continue
  fi
  if [[ " ${evaluated[*]} " != *" $name "* ]]; then
    note "skipping the build of $name: it didn't evaluate"
    continue
  fi
  # The package diff compares against this machine, so it only means something for its own outputs
  diff=never
  if grep -qxF "$name" <<<"$local_outputs"; then
    diff=auto
    built_local=true
  fi
  case ${kind_of[$name]} in
    nixos) cmd=(nh os build "$repo" -H "$name" --diff "$diff" --out-link "$out/result-$name") ;;
    home) cmd=(nh home build "$repo" -c "$name" --diff "$diff" --out-link "$out/result-$name") ;;
    package) cmd=(nix build --no-link "$repo#packages.${system_of[$name]}.$name") ;;
  esac
  note "building $name (waiting for other builds first)"
  if with_build_lock logged "$out/$name.build.log" "${cmd[@]}"; then
    report build ok "$name"
  else
    report build FAIL "$name"
  fi
done

echo
if [[ ${#failed[@]} -eq 0 ]]; then
  if $built_local; then echo "package diffs for this machine: $out/<name>.build.log"; fi
  if $cache_logs; then echo "everything that would build here, without glue: $out/<name>.cache.log"; fi
  finish 0 "all passed; logs: $out"
fi
echo "failed:"
printf -- "- %s\n" "${failed[@]}"
echo "see $out/flake-check.log, $out/<name>.eval.log and $out/<name>.build.log"
finish 1 "FAIL $(printf '%s, ' "${failed[@]}" | sed 's/, $//'); logs: $out"

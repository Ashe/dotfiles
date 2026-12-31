#!/usr/bin/env bash
# Adds, generates or removes one key of a host's secrets without ever printing a value
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "$0")/common.sh"

usage="usage: secret.sh [-C repo] <host> add <key> <file> [--replace] | generate <key> [--replace] | remove <key>  (add deletes <file>, exit 0 done, 1 refused, 2 usage or tool error)"
dir=$PWD
replace=""
args=()
while [[ $# -gt 0 ]]; do
  case $1 in
    -C) [[ $# -ge 2 ]] || die "$usage"; dir=$2; shift 2 ;;
    --replace) replace=1; shift ;;
    -*) die "$usage" ;;
    *) args+=("$1"); shift ;;
  esac
done
host=${args[0]:-}
action=${args[1]:-}
key=${args[2]:-}
file=""
if [[ $action == add && ${#args[@]} -eq 4 ]]; then
  file=$(realpath -m -- "${args[3]}")
  # Registered before anything can fail, so the pasted value never outlives the command
  printf -v cleanup 'rm -f -- %q' "$file"
  on_exit "$cleanup"
elif [[ ! $action =~ ^(generate|remove)$ || ${#args[@]} -ne 3 ]]; then
  die "$usage"
fi

use_repo "$dir"
# sops finds .sops.yaml and matches its rules from the current directory
cd "$repo"
[[ $host =~ ^[a-z0-9-]+$ && -d nixos/configurations/$host ]] || die "no such host: $host"
[[ $key =~ ^[a-z0-9]+(-[a-z0-9]+)*$ ]] || die "the key must be lowercase kebab-case"
secrets=secrets/$host/secrets.yaml

tool() {
  nix run --inputs-from "$repo" "nixpkgs#$1" -- "${@:2}"
}

exists=""
if [[ -f $secrets ]] && grep -q "^$key:" "$secrets"; then exists=1; fi

if [[ $action == remove ]]; then
  [[ -n $exists ]] || finish 1 "$secrets has no $key, so nothing changed"
  tool sops unset "$secrets" "[\"$key\"]"
  finish 0 "removed $key from $secrets"
fi

[[ -z $exists || -n $replace ]] || finish 1 "$secrets already has $key, so nothing changed (--replace overwrites it)"

# Checked before sops runs, since an empty value would be stored without an error
if [[ $action == add ]]; then
  [[ -f $file && -s $file ]] || die "the file with the value is missing or empty"
  json=$(tool jq -Rs 'rtrimstr("\n")' "$file")
else
  json=\"$(head -c 32 /dev/urandom | od -An -v -tx1 | tr -d ' \n')\"
  [[ ${#json} -eq 66 ]] || die "couldn't generate a value"
fi
[[ $json == \"?*\" ]] || die "the value is empty"

if [[ -f $secrets ]]; then
  tool sops set --value-stdin "$secrets" "[\"$key\"]" <<<"$json"
else
  # Encrypted before it is moved into place, so a failure leaves no file behind
  tmp=$(mktemp -d)
  printf -v cleanup 'rm -rf -- %q' "$tmp"
  on_exit "$cleanup"
  printf '{"%s": %s}' "$key" "$json" |
    tool sops encrypt --filename-override "$secrets" --input-type json --output-type yaml --output "$tmp/secrets.yaml"
  mkdir -p "secrets/$host"
  mv "$tmp/secrets.yaml" "$secrets"
fi
verb=added
[[ -z $exists ]] || verb=replaced
finish 0 "$verb $key in $secrets"

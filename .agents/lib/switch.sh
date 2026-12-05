#!/usr/bin/env bash
# Switches this machine's system or home configuration, feeding sudo a password file that it then deletes
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "$0")/common.sh"

usage="usage: switch.sh [-C repo] os -H <host> [--password-file <file>] | switch.sh [-C repo] home -c <name>"

# Find the password file before anything can fail, so the cleanup below always knows about it
password_file=""
args=("$@")
for i in "${!args[@]}"; do
  [[ ${args[$i]} == --password-file ]] && password_file=${args[$((i + 1))]:-}
done
secret=""
cleanup() {
  [[ -n $password_file ]] && rm -f -- "$password_file"
  [[ -n $secret ]] && rm -f -- "$secret"
  return 0
}
# The harness's secret file must not outlive this command, whatever happens
trap cleanup EXIT

dir=$PWD
target=""
name=""
while [[ $# -gt 0 ]]; do
  case $1 in
    -C) dir=$2; shift 2 ;;
    os | home) target=$1; shift ;;
    -H | -c) name=$2; shift 2 ;;
    --password-file) shift 2 ;;
    *) die "$usage" ;;
  esac
done
[[ -n $target && -n $name ]] || die "$usage"
use_repo "$dir"

if [[ $target == home ]]; then
  flock "$(build_lock)" nh home switch "$repo" -c "$name"
  exit
fi

if [[ -n $password_file ]]; then
  [[ -n ${XDG_RUNTIME_DIR:-} ]] || die "XDG_RUNTIME_DIR is unset, so there's nowhere safe to keep the password"
  secret=$(mktemp -p "$XDG_RUNTIME_DIR" dotfiles-sudo.XXXXXX)
  chmod 600 "$secret"
  cat -- "$password_file" >"$secret"
  rm -f -- "$password_file"
  flock "$(build_lock)" env NH_SUDO_ASKPASS="$lib_dir/sudo-askpass.sh" DOTFILES_SUDO_FILE="$secret" \
    nh os switch "$repo" -H "$name"
elif sudo -n true 2>/dev/null; then
  flock "$(build_lock)" nh os switch "$repo" -H "$name"
else
  die "sudo needs a password: pass --password-file, or run this yourself: nh os switch $repo -H $name"
fi

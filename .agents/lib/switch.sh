#!/usr/bin/env bash
# Switches this machine's system or home configuration, feeding sudo a password file that it then deletes
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "$0")/common.sh"

usage="usage: switch.sh [-C repo] os -H <host> [--password-file <file>] | switch.sh [-C repo] home -c <name>  (exit 0 switched, 1 the switch failed or sudo needs a password, 2 usage or tool error)"

# The harness's secret file must not outlive this command, whatever happens
take_password_file "$@"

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
refuse_if_wrapped
use_repo "$dir"

rc=0
if [[ $target == home ]]; then
  with_build_lock nh home switch "$repo" -c "$name" || rc=$?
  [[ $rc -eq 0 ]] && finish 0 "switched home $name"
  finish 1 "home switch of $name failed with exit $rc"
fi

if [[ -n $password_file ]]; then
  [[ -n ${XDG_RUNTIME_DIR:-} ]] || die "XDG_RUNTIME_DIR is unset, so there's nowhere safe to keep the password"
  secret=$(mktemp -p "$XDG_RUNTIME_DIR" dotfiles-sudo.XXXXXX)
  printf -v cleanup 'rm -f -- %q' "$secret"
  on_exit "$cleanup"
  chmod 600 "$secret"
  cat -- "$password_file" >"$secret"
  rm -f -- "$password_file"
  with_build_lock env NH_SUDO_ASKPASS="$lib_dir/sudo-askpass.sh" DOTFILES_SUDO_FILE="$secret" \
    nh os switch "$repo" -H "$name" || rc=$?
elif sudo -n true 2>/dev/null; then
  with_build_lock nh os switch "$repo" -H "$name" || rc=$?
else
  finish 1 "sudo needs a password: pass --password-file, or run this yourself: nh os switch $repo -H $name"
fi
[[ $rc -eq 0 ]] && finish 0 "switched $name"
finish 1 "system switch of $name failed with exit $rc"

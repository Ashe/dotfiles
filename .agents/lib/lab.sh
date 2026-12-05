#!/usr/bin/env bash
# Brings lab's checkout to origin's main, builds it there and switches it, all over ssh
# Remote bodies are single-quoted on purpose because they expand on lab
# shellcheck disable=SC2016
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "$0")/common.sh"

usage="usage: lab.sh probe | sync <commit> | build | switch --password-file <file> | log <path>"
host=${DOTFILES_LAB:-ashe@lab}

# This machine's ssh config includes a proxy file that agent shells can't read, so skip it
lab() {
  ssh -F /dev/null -o BatchMode=yes -o ConnectTimeout=10 "$host" "$@"
}

remote() {
  lab "bash -c $(printf '%q' "$1") lab-remote $(printf '%q ' "${@:2}")"
}

cmd=${1:-}
shift || true
case $cmd in
  probe)
    lab true && echo "lab reachable"
    ;;

  sync)
    [[ $# -eq 1 ]] || die "$usage"
    remote '
      set -euo pipefail
      cd ~/.dotfiles
      jj st >/dev/null
      if [[ $(jj log -r @ --no-graph -T "empty") != true ]]; then
        echo "lab has uncommitted work in @, not touching it:" >&2
        jj st >&2
        exit 2
      fi
      jj git fetch --remote origin
      jj new main@origin
      got=$(jj log -r @- --no-graph -T commit_id)
      case $got in
        "$1"*) echo "lab is on $got" ;;
        *) echo "lab is on $got, expected $1: is it pushed to origin main?" >&2; exit 3 ;;
      esac
    ' "$1"
    ;;

  build)
    # nh would otherwise leave a result link in the checkout, and a lasting one would pin the build
    remote 'cd ~/.dotfiles && d=$(mktemp -d) && { nh os build . -H lab --out-link "$d/result"; code=$?; rm -rf "$d"; exit $code; }'
    ;;

  switch)
    password_file=""
    [[ ${1:-} == --password-file ]] && password_file=${2:-}
    # The harness's secret file must not outlive this command, whatever happens
    trap '[[ -n $password_file ]] && rm -f -- "$password_file"' EXIT
    [[ -n $password_file && $# -eq 2 ]] || die "$usage"
    # The switch runs detached so a dropped connection can't stop it, and this session follows its log
    remote '
      set -euo pipefail
      [[ -n ${XDG_RUNTIME_DIR:-} ]] || { echo "XDG_RUNTIME_DIR is unset on lab" >&2; exit 1; }
      dir=$(mktemp -d -p "$XDG_RUNTIME_DIR" dotfiles-sudo.XXXXXX)
      chmod 700 "$dir"
      # Until the detached job owns the password, remove it on any failure
      trap "rm -rf \"\$dir\"" ERR
      cat >"$dir/pw"
      printf "#!/bin/sh\nexec cat -- \"\$DOTFILES_SUDO_FILE\"\n" >"$dir/askpass"
      chmod 700 "$dir/askpass"
      mkdir -p ~/.cache/dotfiles-skills
      log=~/.cache/dotfiles-skills/switch-$(date +%Y%m%d-%H%M%S).log
      echo "log: $log"
      : >"$log"
      trap - ERR
      setsid nohup bash -c "
        cd ~/.dotfiles
        NH_SUDO_ASKPASS=\"$dir/askpass\" DOTFILES_SUDO_FILE=\"$dir/pw\" nh os switch . -H lab
        code=\$?
        rm -rf \"$dir\"
        echo \"dotfiles-switch-exit: \$code\"
      " >"$log" 2>&1 </dev/null &
      tail --pid=$! -n +1 -f "$log"
    ' <"$password_file" | tee /dev/stderr | grep "^dotfiles-switch-exit: 0$" >/dev/null
    ;;

  log)
    [[ $# -eq 1 ]] || die "$usage"
    lab "cat $(printf '%q' "$1")"
    ;;

  *)
    die "$usage"
    ;;
esac

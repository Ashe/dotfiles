#!/usr/bin/env bash
# Brings lab's checkout to origin's main, builds it there and switches it, all over ssh
# Remote bodies are single-quoted on purpose because they expand on lab
# shellcheck disable=SC2016
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "$0")/common.sh"

usage="usage: lab.sh probe | sync <commit> | build | switch --password-file <file> | run --password-file <file> <script> [args] | log <path> | health [--since <epoch>] [--baseline <path>] | tls [-C repo]"
host=${DOTFILES_LAB:-ashe@lab}

# This machine's ssh config includes a proxy file that agent shells can't read, so skip it
lab() {
  ssh -F /dev/null -o BatchMode=yes -o ConnectTimeout=10 "$host" "$@"
}

remote() {
  local quoted=""
  # printf with no arguments would still pass one empty argument
  [[ $# -gt 1 ]] && quoted=$(printf '%q ' "${@:2}")
  lab "bash -c $(printf '%q' "$1") lab-remote $quoted"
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
        # Health compares the new system with this one to tell which units the switch changed
        echo \"dotfiles-switch-baseline: \$(readlink -f /run/current-system)\"
        NH_SUDO_ASKPASS=\"$dir/askpass\" DOTFILES_SUDO_FILE=\"$dir/pw\" nh os switch . -H lab
        code=\$?
        rm -rf \"$dir\"
        echo \"dotfiles-switch-exit: \$code\"
      " >"$log" 2>&1 </dev/null &
      tail --pid=$! -n +1 -f "$log"
    ' <"$password_file" | tee /dev/stderr | grep "^dotfiles-switch-exit: 0$" >/dev/null
    ;;

  run)
    password_file=""
    [[ ${1:-} == --password-file ]] && password_file=${2:-}
    # The harness's secret file must not outlive this command, whatever happens
    trap '[[ -n $password_file ]] && rm -f -- "$password_file"' EXIT
    [[ -n $password_file && $# -ge 3 ]] || die "$usage"
    script=$3
    shift 3
    [[ -f $script ]] || die "no such script: $script"
    quoted=""
    [[ $# -gt 0 ]] && quoted=$(printf '%q ' "$@")
    # The script travels as an argument so stdin holds only the password, -k makes sudo always read it, the script gets no stdin, and any failing command fails the batch
    lab "sudo -k -S -p '' bash -c $(printf '%q' "set -euo pipefail; exec </dev/null
$(<"$script")") lab-run $quoted" <"$password_file"
    ;;

  health)
    # Sent as an argument rather than on stdin, so nothing it runs can swallow the rest of the script
    remote "$(<"$lib_dir/lab-health.sh")" "$@"
    ;;

  tls)
    dir=$PWD
    [[ ${1:-} == -C ]] && dir=${2:?}
    use_repo "$dir"
    # Lab runs origin's main, so check the sites that commit defines rather than the working copy's
    rev=$(jj -R "$repo" log --ignore-working-copy --no-graph -r main@origin -T commit_id) || die "no main@origin in $repo"
    lab_config="git+file://$(jj -R "$repo" git root)?rev=$rev&allRefs=1#nixosConfigurations.lab.config"
    domain=$(nix_eval "" --raw "$lab_config.server.domain")
    ca=$(nix_eval "" --raw "$lab_config.caddy.caCertificate" --apply 'p: if p == null then "" else toString p')
    [[ -n $ca ]] || die "lab has no caddy.caCertificate, so there's no CA to check against"
    hosts=$(nix_eval "" --raw "$lab_config.services.caddy.virtualHosts" --apply 'v: builtins.concatStringsSep "\n" (builtins.attrNames v)')
    failures=0
    # Public names would test DNS and the router from here rather than lab
    while read -r vhost; do
      [[ $vhost == *."$domain" ]] || continue
      code=$(curl -s -o /dev/null -w '%{http_code}' --cacert "$ca" --max-time 15 "https://$vhost/") && rc=0 || rc=$?
      case $rc in
        0) [[ $code -lt 500 ]] && result="ok $code" || result="5xx $code" ;;
        6) result="dns: curl exit 6" ;;
        35 | 51 | 53 | 54 | 58 | 59 | 60 | 66 | 77 | 80 | 82 | 83 | 90 | 91) result="tls: curl exit $rc" ;;
        *) result="error: curl exit $rc" ;;
      esac
      [[ $result == ok* ]] || failures=$((failures + 1))
      printf '%-28s %s\n' "$vhost" "$result"
    done < <(sort <<<"$hosts")
    [[ $failures -eq 0 ]]
    ;;

  log)
    [[ $# -eq 1 ]] || die "$usage"
    lab "cat $(printf '%q' "$1")"
    ;;

  *)
    die "$usage"
    ;;
esac

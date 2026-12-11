#!/usr/bin/env bash
# Brings lab's checkout to origin's main, builds it there and switches it, all over ssh
# Remote bodies are single-quoted on purpose because they expand on lab
# shellcheck disable=SC2016
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "$0")/common.sh"

usage="usage: lab.sh probe | sync <commit> | build | switch --password-file <file> | run --password-file <file> <script> [args] | log <path>|latest | health [--since <epoch>] [--baseline <path>] | tls [-C repo]  (exit 0 ok, 1 failed, 2 usage or tool error, sync 3 lab has local work, sync 4 lab is on another commit, switch 3 no exit line so it may still be running)"
host=${DOTFILES_LAB:-ashe@lab}
# The harness's secret file must not outlive this command, whatever happens
take_password_file "$@"
rc=0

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
    lab true || rc=$?
    [[ $rc -eq 0 ]] && finish 0 "lab reachable"
    finish 1 "lab unreachable, ssh exit $rc"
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
        exit 3
      fi
      jj git fetch --remote origin
      jj new main@origin
      got=$(jj log -r @- --no-graph -T commit_id)
      case $got in
        "$1"*) echo "lab is on $got" ;;
        *) echo "lab is on $got, expected $1: is it pushed to origin main?" >&2; exit 4 ;;
      esac
    ' "$1" || rc=$?
    case $rc in
      0) finish 0 "lab synced to $1" ;;
      3) finish 3 "lab has uncommitted work in @, nothing changed" ;;
      4) finish 4 "lab isn't on $1 after syncing: is it pushed to origin main?" ;;
      *) finish 2 "sync failed with exit $rc" ;;
    esac
    ;;

  build)
    # nh would otherwise leave a result link in the checkout, and a lasting one would pin the build
    remote 'cd ~/.dotfiles && d=$(mktemp -d) && { nh os build . -H lab --out-link "$d/result"; code=$?; rm -rf "$d"; exit $code; }' || rc=$?
    [[ $rc -eq 0 ]] && finish 0 "lab built"
    finish 1 "lab build failed with exit $rc"
    ;;

  switch)
    [[ ${1:-} == --password-file && -n $password_file && $# -eq 2 ]] || die "$usage"
    out=$(run_dir lab-switch)/output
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
    ' <"$password_file" | tee "$out" >&2 || rc=$?
    exit_line=$(sed -n 's/^dotfiles-switch-exit: //p' "$out" | tail -n 1)
    log=$(sed -n 's/^log: //p' "$out" | head -n 1)
    baseline=$(sed -n 's/^dotfiles-switch-baseline: //p' "$out" | head -n 1)
    [[ $exit_line == 0 ]] && finish 0 "switched lab; baseline: $baseline; log: $log"
    [[ -n $exit_line ]] && finish 1 "lab's switch failed with exit $exit_line; baseline: $baseline; log: $log"
    [[ $rc -eq 255 && ! -s $out ]] && finish 2 "ssh failed before any output, so the switch most likely never started: check lab.sh log latest before retrying"
    [[ -z $log && $rc -ne 255 ]] && finish 2 "the switch never started on lab, exit $rc"
    finish 3 "no exit line came back, so the switch may still be running: read ${log:-it} with lab.sh log, or lab.sh log latest"
    ;;

  run)
    [[ ${1:-} == --password-file && -n $password_file && $# -ge 3 ]] || die "$usage"
    script=$3
    shift 3
    [[ -f $script ]] || die "no such script: $script"
    quoted=""
    [[ $# -gt 0 ]] && quoted=$(printf '%q ' "$@")
    # The script travels as an argument so stdin holds only the password, -k makes sudo always read it, the script gets no stdin, and any failing command fails the batch
    lab "sudo -k -S -p '' bash -c $(printf '%q' "set -euo pipefail; exec </dev/null
$(<"$script")") lab-run $quoted" <"$password_file" || rc=$?
    [[ $rc -eq 0 ]] && finish 0 "ran $script on lab"
    finish 1 "$script failed on lab with exit $rc"
    ;;

  health)
    # Sent as an argument rather than on stdin, so nothing it runs can swallow the rest of the script
    remote "$(<"$lib_dir/lab-health.sh")" "$@" || rc=$?
    [[ $rc -eq 0 ]] && finish 0 "health report above"
    finish 2 "health check failed with exit $rc"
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
    [[ $failures -eq 0 ]] && finish 0 "every lab site answered"
    finish 1 "$failures lab sites failed"
    ;;

  log)
    [[ $# -eq 1 ]] || die "$usage"
    # latest finds the newest switch log when the result line couldn't name it
    if [[ $1 == latest ]]; then
      lab 'f=$(ls -t ~/.cache/dotfiles-skills/switch-*.log | head -n 1) && echo "log: $f" && cat "$f"' || rc=$?
    else
      lab "cat $(printf '%q' "$1")" || rc=$?
    fi
    [[ $rc -eq 0 ]] && finish 0 "printed $1"
    finish 2 "couldn't read $1 on lab, exit $rc"
    ;;

  *)
    die "$usage"
    ;;
esac

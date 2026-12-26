#!/usr/bin/env bash
# Brings a remote host's checkout to origin's main, builds it there and switches it, all over ssh
# Remote bodies are single-quoted on purpose because they expand on the host
# shellcheck disable=SC2016
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "$0")/common.sh"

usage="usage: remote.sh [-C repo] list | remote.sh [-C repo] <host> probe | sync <commit> | build | switch --password-file <file> | run --password-file <file> <script> [args] | log <path>|latest | health [--baseline <path>] | tls
Remote hosts are the nixosConfigurations at main@origin that run sshd, apart from this machine and those only root can log in to, and DOTFILES_REMOTE_<HOST>=user@address[:port] stands in for the flake when it can't say how to reach one
(exit 0 ok, 1 failed or found problems, 2 usage or tool error, sync 3 the host has local work, sync 4 the host is on another commit, switch 3 no exit line so it may still be running)"
# The harness's secret file must not outlive this command, whatever happens
take_password_file "$@"
rc=0

dir=$lib_dir
if [[ ${1:-} == -C ]]; then
  [[ $# -ge 2 ]] || die "$usage"
  dir=$2
  shift 2
fi
[[ $# -ge 1 ]] || die "$usage"
# Other code reads the list, so even an early error's result line goes to stderr
[[ $1 == list ]] && result_fd=2
main_of "$dir"
# Hosts keep their checkout at the same place under home as this machine does
[[ $main == "$HOME"/* ]] || die "the main checkout $main isn't under $HOME, so there's no matching path on other hosts"
checkout=${main#"$HOME"/}
# Remote hosts deploy origin's main, so that commit says how to reach them rather than the working copy
rev=$(jj -R "$main" --ignore-working-copy log --no-graph -r main@origin -T commit_id 2>/dev/null) || die "no main@origin in $main"
flake="git+file://$main/.git?rev=$rev&allRefs=1"
this=$(hostname -s)
user=${USER:-$(id -un)}
[[ $user =~ ^[a-z_][a-z0-9_-]*$ ]] || die "unexpected user name: $user"

# Sets dest and port for a host, returning 1 with reason set when it isn't a usable remote host and 2 when the flake can't say
target() {
  local h=$1 var line
  var=DOTFILES_REMOTE_$(tr -c 'A-Z0-9\n' '_' <<<"${h^^}")
  if [[ -n ${!var:-} ]]; then
    dest=${!var%:*}
    port=22
    [[ ${!var} == *:* ]] && port=${!var##*:}
    return 0
  fi
  line=$(nix_eval "" --raw "$flake#nixosConfigurations.\"$h\".config" --apply "import $lib_dir/remote-host.nix { name = \"$h\"; user = \"$user\"; }") || return 2
  case $line in
    ok\ *)
      read -r _ dest_user address port <<<"$line"
      dest=$dest_user@$address
      ;;
    error\ *)
      reason=${line#error }
      return 1
      ;;
    *) return 2 ;;
  esac
}

if [[ $1 == list ]]; then
  [[ $# -eq 1 ]] || die "$usage"
  names=$(nix_eval "" --raw "$flake#nixosConfigurations" --apply 'c: builtins.concatStringsSep "\n" (builtins.attrNames c)') || die "can't list nixosConfigurations at main@origin"
  found=()
  failed=()
  while read -r h; do
    [[ -n $h && $h != "$this" ]] || continue
    if [[ ! $h =~ ^[A-Za-z0-9_-]+$ ]]; then
      note "skipped $h: remote.sh only takes host names of letters, digits, - and _"
      failed+=("$h")
      continue
    fi
    got=0
    target "$h" || got=$?
    case $got in
      0)
        # shellcheck disable=SC2088 # the tilde is for the reader, since each host has its own home
        printf '%s %s %s ~/%s\n' "$h" "$dest" "$port" "$checkout"
        found+=("$h")
        ;;
      1)
        case $reason in
          *"has no sshd"*) ;;
          *"only lets root in"*) note "left out $h: $reason" ;;
          *) note "skipped $h: $reason"; failed+=("$h") ;;
        esac
        ;;
      *) note "skipped $h: it doesn't evaluate at main@origin"; failed+=("$h") ;;
    esac
  done <<<"$names"
  [[ ${#failed[@]} -eq 0 ]] || finish 1 "remote hosts: ${found[*]:-none}; couldn't read ${failed[*]}"
  [[ ${#found[@]} -gt 0 ]] || finish 0 "no remote hosts"
  finish 0 "remote hosts: ${found[*]}"
fi

host=$1
shift
[[ $host =~ ^[A-Za-z0-9_-]+$ ]] || die "$usage"
[[ $host != "$this" ]] || die "$host is this machine, so switch it with switch.sh instead"
cmd=${1:-}
shift || true
case $cmd in
  probe | sync | build | switch | run | health | tls | log) ;;
  *) die "$usage" ;;
esac
if [[ $cmd != tls ]]; then
  got=0
  target "$host" || got=$?
  case $got in
    0) ;;
    1) die "$reason" ;;
    *) die "can't read how to reach $host from nixosConfigurations.$host at main@origin" ;;
  esac
fi

# This machine's ssh config includes a proxy file that agent shells can't read, so skip it
on_host() {
  ssh -F /dev/null -o BatchMode=yes -o ConnectTimeout=10 -p "$port" "$dest" "$@"
}

# The body's last line says how it exited, so a dropped connection can never pass for a verdict, and it starts on a fresh line in case the output didn't end with one
remote() {
  local quoted=""
  # printf with no arguments would still pass one empty argument
  [[ $# -gt 1 ]] && quoted=$(printf '%q ' "${@:2}")
  on_host "DOTFILES_CHECKOUT=$(printf '%q' "$checkout") bash -c $(printf '%q' "trap 'printf \"\\ndotfiles-remote-exit: %s\\n\" \$?' EXIT
$1") remote-sh $quoted"
}

# Streams a body's output through a filter, keeps the filtered copy in the run dir and sets code to the exit the host reported, or empty when none came back
remote_logged() {
  local filter=$1
  shift
  { remote "$@" 2>&1 || true; } | "$filter" | tee "$out/output" | { grep -v '^dotfiles-remote-exit: ' || true; }
  code=$(sed -n 's/^dotfiles-remote-exit: //p' "$out/output" | tail -n 1)
}

case $cmd in
  probe)
    [[ $# -eq 0 ]] || die "$usage"
    on_host "test -d ~/$(printf '%q' "$checkout")/.jj" || rc=$?
    case $rc in
      0) finish 0 "$host reachable as $dest, with a checkout at ~/$checkout" ;;
      1) finish 1 "$host reachable, but it has no checkout at ~/$checkout" ;;
      *) finish 1 "$host unreachable, ssh exit $rc" ;;
    esac
    ;;

  sync)
    [[ $# -eq 1 ]] || die "$usage"
    out=$(run_dir "remote-sync-$host")
    remote_logged cat '
      set -euo pipefail
      cd ~/"$DOTFILES_CHECKOUT"
      jj st >/dev/null
      if [[ $(jj log -r @ --no-graph -T "empty") != true ]]; then
        echo "$2 has uncommitted work in @, not touching it:" >&2
        jj st >&2
        exit 3
      fi
      jj git fetch --remote origin
      jj new main@origin
      got=$(jj log -r @- --no-graph -T commit_id)
      case $got in
        "$1"*) echo "$2 is on $got" ;;
        *) echo "$2 is on $got, expected $1: is it merged into origin main?" >&2; exit 4 ;;
      esac
    ' "$1" "$host"
    case $code in
      0) finish 0 "$host synced to $1" ;;
      3) finish 3 "$host has uncommitted work in @, nothing changed" ;;
      4) finish 4 "$host isn't on $1 after syncing: is it merged into origin main?" ;;
      "") finish 2 "sync on $host never reported an exit, so the connection failed" ;;
      *) finish 2 "sync failed on $host with exit $code" ;;
    esac
    ;;

  build)
    [[ $# -eq 0 ]] || die "$usage"
    out=$(run_dir "remote-build-$host")
    # nh would otherwise leave a result link in the checkout, and a lasting one would pin the build
    remote_logged cat 'cd ~/"$DOTFILES_CHECKOUT" && d=$(mktemp -d) && { nh os build . -H "$1" --out-link "$d/result"; code=$?; rm -rf "$d"; exit $code; }' "$host"
    case $code in
      0) finish 0 "$host built" ;;
      "") finish 2 "the build on $host never reported an exit, so the connection failed" ;;
      *) finish 1 "$host build failed with exit $code" ;;
    esac
    ;;

  switch)
    [[ ${1:-} == --password-file && -n $password_file && $# -eq 2 ]] || die "$usage"
    out=$(run_dir "remote-switch-$host")
    # The switch runs detached so a dropped connection can't stop it, and this session follows its log
    remote '
      set -euo pipefail
      [[ -n ${XDG_RUNTIME_DIR:-} ]] || { echo "XDG_RUNTIME_DIR is unset on $2" >&2; exit 1; }
      dir=$(mktemp -d -p "$XDG_RUNTIME_DIR" dotfiles-sudo.XXXXXX)
      chmod 700 "$dir"
      # Until the detached job owns the password, remove it on any failure
      trap "rm -rf \"\$dir\"" ERR
      cat >"$dir/pw"
      printf "%s\n" "$1" >"$dir/askpass"
      chmod 700 "$dir/askpass"
      mkdir -p ~/.cache/dotfiles-agents
      log=~/.cache/dotfiles-agents/switch-$(date +%Y%m%d-%H%M%S).log
      echo "log: $log"
      : >"$log"
      ls -t ~/.cache/dotfiles-agents/switch-*.log | tail -n +21 | xargs -r rm -f -- || true
      trap - ERR
      host=$2
      setsid nohup bash -c "
        cd ~/\"\$DOTFILES_CHECKOUT\"
        # Health compares the new system with this one to tell which units the switch changed
        echo \"dotfiles-switch-baseline: \$(readlink -f /run/current-system)\"
        NH_SUDO_ASKPASS=\"$dir/askpass\" DOTFILES_SUDO_FILE=\"$dir/pw\" nh os switch . -H \"$host\"
        code=\$?
        rm -rf \"$dir\"
        # Health finds this log by the system it switched to, and the output of nh may not end with a newline
        echo
        echo \"dotfiles-switch-new: \$(readlink -f /run/current-system)\"
        echo \"dotfiles-switch-exit: \$code\"
      " >"$log" 2>&1 </dev/null &
      tail --pid=$! -n +1 -f "$log"
    ' "$(<"$lib_dir/sudo-askpass.sh")" "$host" <"$password_file" | redact | tee "$out/output" | { grep -v '^dotfiles-remote-exit: ' || true; } >&2 || rc=$?
    exit_line=$(sed -n 's/^dotfiles-switch-exit: //p' "$out/output" | tail -n 1)
    marker=$(sed -n 's/^dotfiles-remote-exit: //p' "$out/output" | tail -n 1)
    log=$(sed -n 's/^log: //p' "$out/output" | head -n 1)
    baseline=$(sed -n 's/^dotfiles-switch-baseline: //p' "$out/output" | head -n 1)
    [[ $exit_line == 0 ]] && finish 0 "switched $host; baseline: $baseline; log: $log"
    [[ -n $exit_line ]] && finish 1 "$host's switch failed with exit $exit_line; baseline: $baseline; log: $log"
    [[ -z $log && -n $marker ]] && finish 2 "the switch never started on $host, since its setup exited $marker"
    [[ $rc -eq 255 && ! -s $out/output ]] && finish 2 "ssh failed before any output, so the switch most likely never started: check remote.sh $host log latest before retrying"
    finish 3 "no exit line came back, so the switch may still be running: read ${log:-it} with remote.sh $host log, or remote.sh $host log latest"
    ;;

  run)
    [[ ${1:-} == --password-file && -n $password_file && $# -ge 3 ]] || die "$usage"
    script=$3
    shift 3
    [[ -f $script ]] || die "no such script: $script"
    quoted=""
    [[ $# -gt 0 ]] && quoted=$(printf '%q ' "$@")
    # The script travels as an argument so stdin holds only the password, -k makes sudo always read it, the script gets no stdin, and any failing command fails the batch
    on_host "sudo -k -S -p '' bash -c $(printf '%q' "set -euo pipefail; exec </dev/null
$(<"$script")") remote-run $quoted" <"$password_file" || rc=$?
    [[ $rc -eq 0 ]] && finish 0 "ran $script on $host"
    finish 1 "$script failed on $host with exit $rc"
    ;;

  health)
    [[ $# -eq 0 || ($# -eq 2 && $1 == --baseline) ]] || die "$usage"
    out=$(run_dir "remote-health-$host")
    # Sent as an argument rather than on stdin, so nothing it runs can swallow the rest of the script
    remote_logged redact "$(<"$lib_dir/remote-health.sh")" "$@"
    case $code in
      0) finish 0 "$host is healthy" ;;
      1) finish 1 "$host has problems, listed above" ;;
      "") finish 2 "health on $host never reported an exit, so the connection failed" ;;
      *) finish 2 "health check failed on $host with exit $code" ;;
    esac
    ;;

  tls)
    [[ $# -eq 0 ]] || die "$usage"
    config="$flake#nixosConfigurations.\"$host\".config"
    ca=$(nix_eval "" --raw "$config.caddy.caCertificate" --apply 'p: if p == null then "" else toString p') || die "can't read caddy.caCertificate of $host at main@origin"
    [[ -n $ca ]] || finish 0 "skipped, $host has no caddy.caCertificate to check against"
    domain=$(nix_eval "" --raw "$config.server.domain") || die "can't read server.domain of $host at main@origin"
    hosts=$(nix_eval "" --raw "$config.services.caddy.virtualHosts" --apply 'v: builtins.concatStringsSep "\n" (builtins.attrNames v)') || die "can't read the caddy sites of $host at main@origin"
    failures=0
    # Public names would test DNS and the router from here rather than the host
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
    [[ $failures -eq 0 ]] && finish 0 "every $host site answered"
    finish 1 "$failures $host sites failed"
    ;;

  log)
    [[ $# -eq 1 ]] || die "$usage"
    # latest finds the newest switch log when the result line couldn't name it
    if [[ $1 == latest ]]; then
      on_host 'f=$(ls -t ~/.cache/dotfiles-agents/switch-*.log ~/.cache/dotfiles-skills/switch-*.log 2>/dev/null | head -n 1) && [ -n "$f" ] && echo "log: $f" && cat "$f"' | redact || rc=$?
    else
      on_host "cat $(printf '%q' "$1")" | redact || rc=$?
    fi
    [[ $rc -eq 0 ]] && finish 0 "printed $1"
    finish 2 "couldn't read $1 on $host, exit $rc"
    ;;

  *)
    die "$usage"
    ;;
esac

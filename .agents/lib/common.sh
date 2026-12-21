# Shared helpers for the flake skills' scripts, sourced rather than run
# shellcheck shell=bash
# These scripts use flock, /proc and GNU tools, so they only run on Linux
# Use only standard system tools (coreutils, findutils, util-linux, hostname, grep, sed, awk, diffutils, curl, ssh, git, jj, nix, nh, sudo, and systemd's tools on remote hosts), since agent shells lack python3, jq, openssl and dig

# Every script ends through finish, die or an unexpected failure, and _on_exit turns each into one result line
# Exit codes: 0 ok, 1 what was checked failed or was refused, 2 usage or tool error, 3 and up as the script's usage says

# A failure inside $(...) must stop the script too, and errtrace lets _on_exit name the command that failed
set -Eeuo pipefail
shopt -s inherit_errexit

# shellcheck disable=SC2034 # used by the scripts that source this
lib_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

# A script started by another of these scripts leaves the result line to its caller
_nested=${DOTFILES_AGENTS_NESTED:-}
export DOTFILES_AGENTS_NESTED=1
# Scripts whose stdout other code reads set this to 2 so the result line stays out of it
result_fd=1
_handlers=()
_finished=""
_result=""
_died=""
_failed_cmd=""

note() {
  echo "$*" >&2
}

# Usage and tool errors exit 2, and calling it inside $(...) would only end the subshell
die() {
  echo "error: $*" >&2
  # The result line stays one line even when the message is a long usage text
  _died=${*%%$'\n'*}
  exit 2
}

# The only way a script reports its verdict, so the last line always says how it went
finish() {
  _finished=1
  _result=$2
  exit "$1"
}

# Raw EXIT traps would replace each other, so cleanups register here and all run
on_exit() {
  _handlers+=("$1")
}

_on_exit() {
  local rc=$? i
  for ((i = ${#_handlers[@]} - 1; i >= 0; i--)); do
    eval "${_handlers[i]}" || true
  done
  if [[ -n $_finished ]]; then
    [[ -n $_nested ]] || echo "result: $_result" >&"$result_fd"
    exit "$rc"
  fi
  [[ $rc -eq 0 ]] && exit 0
  if [[ -z $_nested ]]; then
    if [[ -n $_died ]]; then
      echo "result: error: $_died" >&"$result_fd"
    elif [[ $rc -eq 130 || $rc -eq 143 ]]; then
      echo "result: error: stopped by a signal" >&"$result_fd"
    else
      echo "result: error: exit $rc from ${_failed_cmd:-an unknown command}" >&"$result_fd"
    fi
  fi
  exit 2
}
trap '_failed_cmd=$BASH_COMMAND' ERR
trap _on_exit EXIT

# Resolve the repo from -C or the current directory, and snapshot it so new files reach the flake
use_repo() {
  local dir=${1:-$PWD}
  repo=$(jj -R "$dir" root 2>/dev/null) || die "not inside a jj repo: $dir"
  jj -R "$repo" st >/dev/null || die "jj st failed in $repo"
}

# Evaluate without ever writing flake.lock, optionally against a candidate lock
nix_eval() {
  local lock=$1 rc=0
  shift
  local args=(--no-write-lock-file --impure --option warn-dirty false)
  [[ -n $lock ]] && args+=(--reference-lock-file "$lock")
  # Filtered in a pipeline rather than a process substitution, which bash never waits for
  { nix eval "${args[@]}" "$@" 2>&1 1>&3 3>&- | { grep -v '^fetching ' || true; } >&2; } 3>&1 || rc=$?
  return "$rc"
}

# One folder per run, pruned after 3 days, and it returns rather than dies since callers run it inside $(...)
run_dir() {
  local base=${XDG_CACHE_HOME:-$HOME/.cache}/dotfiles-agents
  mkdir -p "$base" || { note "error: can't create $base"; return 1; }
  find "$base" -mindepth 1 -maxdepth 1 -type d -mmin +4320 -exec rm -rf -- {} + 2>/dev/null || true
  mktemp -d -p "$base" "$1-$(date +%Y%m%d-%H%M%S)-XXXX" || { note "error: can't create a run dir in $base"; return 1; }
}

# Registered before anything can fail, so the harness's secret file never outlives the command
take_password_file() {
  password_file=""
  local args=("$@") i cmd
  for i in "${!args[@]}"; do
    [[ ${args[i]} == --password-file ]] || continue
    # Every copy of the flag is deleted, while the first is the one used
    [[ -n $password_file ]] || password_file=${args[i + 1]:-}
    if [[ -n ${args[i + 1]:-} ]]; then
      printf -v cmd 'rm -f -- %q' "${args[i + 1]}"
      on_exit "$cmd"
    fi
  done
}

# Only one system or home build at a time, even across workspaces
build_lock() {
  echo "${XDG_RUNTIME_DIR:-/tmp}/dotfiles-build.lock"
}

# Topmost processes with the lock file open, since /proc/locks can name a flock process that already exited
_lock_holders() {
  local lock=$1 fd pid ppid out=""
  local -A open=()
  for fd in /proc/[0-9]*/fd/*; do
    [[ $fd -ef $lock ]] || continue
    pid=${fd#/proc/}
    open[${pid%%/*}]=1
  done
  for pid in "${!open[@]}"; do
    [[ $pid == "$$" || $pid == "$BASHPID" ]] && continue
    ppid=$(awk '/^PPid:/ { print $2 }' "/proc/$pid/status" 2>/dev/null) || continue
    [[ -n ${open[$ppid]+x} ]] && continue
    out+="${out:+, }$pid $(tr '\0' ' ' 2>/dev/null <"/proc/$pid/cmdline" | cut -c1-120 || true)"
  done
  echo "${out:-holder unknown}"
}

# Taking the lock again under a caller that holds it would wait forever
refuse_if_wrapped() {
  local lock fd
  lock=$(build_lock)
  for fd in /proc/self/fd/*; do
    [[ $fd -ef $lock ]] || continue
    # fdinfo lists a lock only when this open file is the one holding it, so checking changes nothing
    if grep -q '^lock:.*FLOCK' "/proc/$BASHPID/fdinfo/${fd##*/}" 2>/dev/null; then
      die "the build lock is held by your own caller: run this script without flock, since it waits for other builds itself"
    fi
  done
}

# Waits for other builds and says who holds the lock, instead of hanging silently
with_build_lock() {
  local lock fd rc=0 got
  lock=$(build_lock)
  exec {fd}>>"$lock"
  while :; do
    got=0
    flock -w 60 "$fd" || got=$?
    [[ $got -eq 0 ]] && break
    # flock on an fd returns 1 only when the wait times out, so anything else is a real failure
    [[ $got -eq 1 ]] || die "flock failed with exit $got on $lock"
    note "waiting for the build lock, which these hold or wait for: $(_lock_holders "$lock")"
  done
  "$@" || rc=$?
  flock -u "$fd"
  exec {fd}>&-
  return "$rc"
}

# Sets main to the checkout that holds the git repo, which every workspace of it shares, so this needs a colocated repo
main_of() {
  local git
  git=$(cd "$1" && jj --ignore-working-copy git root 2>/dev/null) || die "can't find the git repo behind $1"
  [[ $git == */.git ]] || die "$git isn't a colocated .git folder, so there's no main checkout"
  # shellcheck disable=SC2034 # used by the scripts that source this
  main=${git%/.git}
}

# A safety net for credentials in logs read back from other machines, not a guarantee
redact() {
  local word='(password|passwd|passphrase|secret|token|api[_-]?key|access[_-]?key|private[_-]?key|session[_-]?id|cookie)'
  local name="[A-Za-z0-9_.-]*${word}[A-Za-z0-9_-]*"
  # Unit names such as sops-install-secrets start journal lines, so a bare name: value only counts when the name ends in the word
  local bare="[A-Za-z0-9_.-]*${word}"
  local q="\"[^\"]*\"|'[^']*'"
  # Bearer, Basic and token values need a capital or digit, so words such as basic auth stay readable
  sed -E \
    -e 's#([a-zA-Z][a-zA-Z0-9+.-]*://)[^/@[:space:]:"'\'']+:[^/@[:space:]"'\'']+@#\1[redacted]@#g' \
    -e 's#([a-zA-Z][a-zA-Z0-9+.-]*://)[^/@[:space:]:"'\'']{17,}@#\1[redacted]@#g' \
    -e 's#\b([Bb]earer|[Bb]asic|[Tt]oken|BEARER|BASIC|TOKEN)([[:space:]]+)[a-z]*[A-Z0-9._~+/=-][A-Za-z0-9._~+/=-]*#\1\2[redacted]#g' \
    -e 's#("(authorization|proxy-authorization|cookie|set-cookie|x-api-key)"[[:space:]]*:[[:space:]]*\[?[[:space:]]*")[^"]*#\1[redacted]#Ig' \
    -e 's#\b((authorization|proxy-authorization|cookie|set-cookie|x-api-key):[[:space:]]*)[^[:space:]"'\''][^"'\'']*$#\1[redacted]#Ig' \
    -e "s#(\"${name}\"[[:space:]]*:[[:space:]]*)\"[^\"]*\"#\\1\"[redacted]\"#Ig" \
    -e "s#(\\b${name}[[:space:]]*=[[:space:]]*)(${q})#\\1\"[redacted]\"#Ig" \
    -e "s#(\\b${name}[[:space:]]*=[[:space:]]*)[^&[:space:]\"',;]+#\\1[redacted]#Ig" \
    -e "s#(^|[[:space:]{,])(${bare}:[[:space:]]+)(${q})#\\1\\2\"[redacted]\"#Ig" \
    -e "s#(^|[[:space:]{,])(${bare}:[[:space:]]+)[^[:space:]\"',}]+#\\1\\2[redacted]#Ig"
}

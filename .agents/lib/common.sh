# Shared helpers for the flake skills' scripts, sourced rather than run
# shellcheck shell=bash

# shellcheck disable=SC2034 # used by the scripts that source this
lib_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

die() {
  echo "error: $*" >&2
  exit 1
}

note() {
  echo "$*" >&2
}

# Resolve the repo from -C or the current directory, and snapshot it so new files reach the flake
use_repo() {
  local dir=${1:-$PWD}
  repo=$(jj -R "$dir" root 2>/dev/null) || die "not inside a jj repo: $dir"
  jj -R "$repo" st >/dev/null
}

# Evaluate without ever writing flake.lock, optionally against a candidate lock
nix_eval() {
  local lock=$1
  shift
  local args=(--no-write-lock-file --impure --option warn-dirty false)
  [[ -n $lock ]] && args+=(--reference-lock-file "$lock")
  nix eval "${args[@]}" "$@" 2> >(grep -v '^fetching ' >&2)
}

scratch() {
  mktemp -d -p "${TMPDIR:-/tmp}" dotfiles-skills.XXXXXX
}

# Only one system or home build at a time, even across workspaces
build_lock() {
  echo "${XDG_RUNTIME_DIR:-/tmp}/dotfiles-build.lock"
}

#!/usr/bin/env bash
# Creates a throwaway jj workspace on origin's main, and removes it once its work is committed
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "$0")/common.sh"
# Other code reads stdout, so the result line goes to stderr
result_fd=2

usage="usage: workspace.sh new <topic> | remove <path>"
main_checkout=${DOTFILES_MAIN:-$HOME/.dotfiles}
# jj needs a workspace to run from, so use the caller's checkout, or the main one when the caller is the workspace being removed
here=$(jj root 2>/dev/null || echo "$main_checkout")

case ${1:-} in
  new)
    [[ $# -eq 2 ]] || die "$usage"
    names=$(jj -R "$here" workspace list -T 'name ++ "\n"')
    name=$2
    n=2
    while grep -qxF "$name" <<<"$names" || [[ -e $HOME/.dotfiles-$name ]]; do
      name="$2-$n"
      n=$((n + 1))
    done
    path=$HOME/.dotfiles-$name
    jj -R "$here" git fetch --remote origin >&2
    jj -R "$here" workspace add --name "$name" -r main@origin "$path" >&2
    echo "$path"
    finish 0 "created $path"
    ;;

  remove)
    [[ $# -eq 2 ]] || die "$usage"
    path=$(realpath "$2")
    name=${path#"$HOME/.dotfiles-"}
    [[ $path == "$HOME/.dotfiles-"* && $name != */* ]] || die "not a skills workspace: $path"
    jj -R "$path" st >/dev/null
    # Work that isn't described yet would only survive as an anonymous change, so stop instead
    leftover=$(jj -R "$path" log --no-graph -r 'mutable() & ::@ & description(exact:"") & ~empty()' -T 'change_id.short() ++ "\n"')
    [[ -z $leftover ]] || die "undescribed changes in $path: $leftover"
    from=$here
    [[ $from == "$path" ]] && from=$main_checkout
    jj -R "$from" workspace forget "$name"
    rm -rf -- "$path"
    git -C "$main_checkout" worktree prune
    finish 0 "removed $path"
    ;;

  *)
    die "$usage"
    ;;
esac

#!/usr/bin/env bash
# Creates a throwaway jj workspace next to the main checkout, and removes it once its work is described
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "$0")/common.sh"
# Other code reads stdout, so the result line goes to stderr
result_fd=2

usage="usage: workspace.sh new <topic> [--base <rev>] | workspace.sh remove <path>  (exit 0 done, 1 refused, 2 usage or tool error)"

case ${1:-} in
  new)
    shift
    topic=""
    base=main@origin
    while [[ $# -gt 0 ]]; do
      case $1 in
        --base) [[ $# -ge 2 ]] || die "$usage"; base=$2; shift 2 ;;
        -*) die "$usage" ;;
        *) [[ -z $topic ]] || die "$usage"; topic=$1; shift ;;
      esac
    done
    [[ $topic =~ ^[a-z0-9][a-z0-9-]*$ ]] || die "topic must be short kebab-case, such as noctalia-bar: $topic"
    main_of "$lib_dir"
    names=$(jj -R "$main" --ignore-working-copy workspace list -T 'name ++ "\n"')
    name=$topic
    n=2
    while grep -qxF "$name" <<<"$names" || [[ -e $main-$name ]]; do
      name="$topic-$n"
      n=$((n + 1))
    done
    path=$main-$name
    # Only origin's main needs a fetch, and offline work can still start from what jj last saw
    fetched=""
    if [[ $base == main@origin ]]; then
      jj -R "$main" --ignore-working-copy git fetch --remote origin >&2 || fetched=", but fetching origin failed, so main@origin is what jj last saw"
    fi
    # Adding a workspace snapshots the checkout it runs from, so use the caller's own when it belongs to this repo
    here=$main
    caller=$(jj root 2>/dev/null) || caller=""
    if [[ -n $caller && $(cd "$caller" && jj git root 2>/dev/null) == "$main/.git" ]]; then
      here=$caller
    fi
    # Nix only reads a workspace as a git flake when it has a git worktree
    jj -R "$here" workspace add --colocate --name "$name" -r "$base" "$path" >&2 || die "jj workspace add failed"
    echo "$path"
    finish 0 "created $path at $base$fetched"
    ;;

  remove)
    [[ $# -eq 2 ]] || die "$usage"
    path=$(realpath -e "$2") || die "no such folder: $2"
    main_of "$path"
    name=${path#"$main-"}
    [[ $path == "$main-"* && $name != */* ]] || die "not a workspace made by workspace.sh: $path"
    # The folder name could belong to another workspace if one was renamed, so forget only the one that lives here
    root=$(jj -R "$main" --ignore-working-copy workspace root --name "$name" 2>/dev/null) || root=""
    [[ $root -ef $path ]] || finish 1 "workspace $name doesn't live at $path, so nothing was removed"
    # update-stale keeps unsnapshotted edits only in a divergent copy the check below can't see, so the agent runs it
    if ! err=$(jj -R "$path" st 2>&1 >/dev/null); then
      [[ $err == *"working copy is stale"* ]] && finish 1 "$path is stale, so it stays: run jj workspace update-stale there and check its work is described"
      die "jj st failed in $path"
    fi
    # Work that isn't described yet would only survive as an anonymous change, so stop instead
    # Changes under another workspace's working copy, such as the user's unpushed ones, aren't this workspace's to describe
    leftover=$(jj -R "$path" log --no-graph -r 'mutable() & (::@ ~ ::(working_copies() ~ @)) & description(exact:"") & ~empty()' -T 'change_id.short() ++ "\n"')
    [[ -z $leftover ]] || finish 1 "undescribed changes in $path, so it stays: $(paste -sd' ' <<<"$leftover")"
    # A squash or rebase merge leaves the original changes behind, so drop them once their content is on trunk
    own='mutable() & (::@ ~ ::(working_copies() ~ @))'
    landed=""
    kept="it had no changes of its own"
    rc=0
    out=$(bash "$lib_dir/../../home/modules/agents/landed.sh" -R "$path" --ignore-working-copy "$own" 2>&1) || rc=$?
    if ((rc != 0)); then
      kept="its changes stay because their work hasn't landed: ${out%%$'\n'*}"
    elif [[ -n $(jj -R "$path" --ignore-working-copy log --no-graph -r "($own) ~ (empty() & description(exact:\"\"))" -T '"x"') ]]; then
      # Changes a remote branch still holds come back on every fetch, so they stay for whoever deletes that branch
      drop="($own) ~ ::remote_bookmarks()"
      landed=$(jj -R "$path" --ignore-working-copy log --no-graph -r "$drop" -T 'commit_id ++ "\n"' | paste -sd'|')
      if [[ -z $(jj -R "$path" --ignore-working-copy log --no-graph -r "($drop) ~ (empty() & description(exact:\"\"))" -T '"x"') ]]; then
        kept="its changes stay because a remote branch still holds them"
        landed=""
      # Abandoning a change rebases its descendants, which would drop the landed work from under them
      elif [[ -n $(jj -R "$path" --ignore-working-copy log --no-graph -r "(($drop)::) ~ ($drop)" -T '"x"') ]]; then
        kept="its changes stay because others are built on them"
        landed=""
      fi
    fi
    bookmarks=()
    if [[ -n $landed ]]; then
      mapfile -t bookmarks < <(jj -R "$path" --ignore-working-copy bookmark list -r "$landed" -T 'if(remote, "", name ++ "\n")' | sort -u)
    fi
    jj -R "$main" --ignore-working-copy workspace forget "$name" || die "jj workspace forget $name failed"
    rm -rf -- "$path"
    git -C "$main" worktree prune
    [[ -n $landed ]] || finish 0 "removed $path, and $kept"
    forgot=""
    for bookmark in "${bookmarks[@]}"; do
      [[ -n $bookmark ]] || continue
      jj -R "$main" --ignore-working-copy bookmark forget "$bookmark" >&2 || die "jj bookmark forget $bookmark failed"
      forgot+=" $bookmark"
    done
    # Forgetting the workspace already abandoned its working copy if it was empty
    jj -R "$main" --ignore-working-copy abandon -r "($landed) & ::visible_heads()" >&2 || die "jj abandon of the landed changes failed"
    finish 0 "removed $path and abandoned its changes, whose work has landed on trunk${forgot:+, and forgot bookmarks$forgot}"
    ;;

  *)
    die "$usage"
    ;;
esac

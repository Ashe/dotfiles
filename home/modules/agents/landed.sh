#!/usr/bin/env bash
# Tells whether a jj repo's work has landed on trunk, also after a squash or rebase merge rewrote its changes
set -euo pipefail

usage="usage: agents-landed [-R <path>] [--ignore-working-copy] [--into <revset>] [<revset>]  (exit 0 landed or nothing to land, 1 not landed, 2 usage or tool error)"
die() {
  echo "error: $*" >&2
  exit 2
}

repo=.
into='trunk()'
work='::@ ~ ::(working_copies() ~ @)'
quiet=()
set_work=false
while [[ $# -gt 0 ]]; do
  case $1 in
    -R) [[ $# -ge 2 ]] || die "$usage"; repo=$2; shift 2 ;;
    --ignore-working-copy) quiet=(--ignore-working-copy); shift ;;
    --into) [[ $# -ge 2 ]] || die "$usage"; into=$2; shift 2 ;;
    -h | --help) echo "$usage"; exit 0 ;;
    -*) die "$usage" ;;
    *) ! $set_work || die "$usage"; work=$1; set_work=true; shift ;;
  esac
done

# jj reads and prints paths against the working directory, so run from the repo's root
cd "$repo" || die "no such folder: $repo"
cd "$(jj --ignore-working-copy root)" || die "not a jj repo: $repo"
jjq() {
  jj "${quiet[@]}" --no-pager --color never "$@"
}
gitdir=$(jjq git root) || die "not a jj repo with a git backend: $repo"
git() {
  command git --git-dir="$gitdir" "$@"
}

# jj's root commit isn't a git object, and git knows the empty tree without storing it
tree_of() {
  if [[ $1 =~ ^0+$ ]]; then
    echo 4b825dc642cb6eb9a060e54bf8d69288fbee4904
  else
    git rev-parse "$1^{tree}"
  fi
}

# Whether applying the diff from base to tip onto a commit changes nothing, which a conflict counts as doing
contains() {
  local base=$1 tip=$2 onto=$3 merged want
  merged=$(git merge-tree --write-tree --no-messages --merge-base="$(tree_of "$base")" "$(tree_of "$onto")" "$(tree_of "$tip")" 2>/dev/null) || return 1
  want=$(tree_of "$onto")
  [[ ${merged%%$'\n'*} == "$want" ]]
}

# Quote a path for a fileset string, escaping what jj's string literals treat specially
fileset_path() {
  local path=${1//\\/\\\\}
  path=${path//\"/\\\"}
  printf 'root-file:"%s"' "$path"
}

rest="($work) ~ ::($into)"
own=$(jjq log --no-graph -r "($rest) ~ (empty() & description(exact:\"\"))" -T 'change_id.short() ++ "\n"') || die "jj couldn't evaluate the work: $work"
[[ -n $own ]] || exit 0

landed=true
while IFS= read -r head; do
  [[ -n $head ]] || continue
  stack="($rest) & ::$head"
  name=$(jjq log --no-graph -r "$head" -T 'change_id.short()')
  bases=$(jjq log --no-graph -r "heads(::$head ~ ($rest))" -T 'commit_id ++ "\n"')
  if [[ $(grep -c . <<<"$bases") -ne 1 ]]; then
    echo "can't tell: the work ending at $name doesn't sit on a single commit"
    landed=false
    continue
  fi
  base=$bases

  # A described change with no net effect is still work someone meant to do
  if [[ $(tree_of "$base") == "$(tree_of "$head")" ]]; then
    if [[ -n $(jjq log --no-graph -r "($stack) ~ description(exact:\"\")" -T '"x"') ]]; then
      echo "not landed: the work ending at $name changes nothing but is described, so it is either work not started or changes emptied by a rebase onto trunk"
      landed=false
    fi
    continue
  fi

  # A later trunk commit can edit the same lines again, so also look for the commit that brought the work in
  found=false
  if contains "$base" "$head" "$(jjq log --no-graph -r "latest($into)" -T 'commit_id')"; then
    found=true
  else
    paths=()
    while IFS= read -r path; do
      [[ -n $path ]] && paths+=("$(fileset_path "$path")")
    done < <(jjq diff --from "$base" --to "$head" --name-only)
    if ((${#paths[@]})); then
      fileset=$(printf '%s|' "${paths[@]}")
      while IFS= read -r commit; do
        [[ -n $commit ]] || continue
        if contains "$base" "$head" "$commit"; then
          found=true
          break
        fi
      done < <(jjq log --no-graph -n 50 -r "(::($into) ~ ::$base) & files(${fileset%|})" -T 'commit_id ++ "\n"')
    fi
  fi
  if ! $found; then
    echo "not landed: the work ending at $name ($(jjq log --no-graph -r "$stack" -T 'change_id.short() ++ " "' | sed 's/ $//'))"
    landed=false
  fi
done < <(jjq log --no-graph -r "heads($rest)" -T 'commit_id ++ "\n"')

$landed

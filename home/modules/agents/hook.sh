# Harness-neutral checks for coding agents, with a thin adapter per harness

# Exit 0 allows and exit 2 blocks or reports, so checks use 3 internally to tell a block from a failing tool
block=3
# A Stop check that reports without blocking, so the agent isn't sent back to fix it
warn=4

usage() {
  echo "usage: agents-hook bash <cwd> <command> | edit <cwd> <file> | watch <session> <cwd> <file> | stop <session> <again> | claude" >&2
  exit 1
}

# Print the root of the jj repo holding a directory, or fail
jj_root() {
  [[ -d $1 ]] || return 1
  (cd "$1" && jj --ignore-working-copy root 2>/dev/null)
}

# Make a path absolute against a base directory, expanding ~ and variables we know
resolve() {
  local path=$1 base=$2 name
  while [[ $path =~ \$\{?([A-Za-z_][A-Za-z0-9_]*)\}? ]]; do
    name=${BASH_REMATCH[1]}
    [[ -v "vars[$name]" ]] || return 1
    path=${path/"${BASH_REMATCH[0]}"/"${vars[$name]}"}
  done

  # Command substitutions and unknown variables can't be resolved, so callers fall back
  [[ $path != *'$'* ]] || return 1
  case $path in
    \~) path=$HOME ;;
    \~/*) path=$HOME/${path#\~/} ;;
    /*) ;;
    *) path=$base/$path ;;
  esac
  realpath -m -- "$path"
}

# Split a command into simple commands with gawk, which stays linear on long commands
split_command() {
  LC_ALL=C gawk -f "$AGENTS_HOOK_SPLIT" <<<"$1"
}

# Check a shell command before it runs
check_bash() {
  local cwd=$1 cmd=$2

  # Most commands touch neither git nor nix, so skip the parsing for them
  grep -qE '(^|[^[:alnum:]_.-])(git|nix|nh|nixos-rebuild|home-manager)([^[:alnum:]_.-]|$)' <<<"$cmd" || return 0

  declare -gA vars=([HOME]=$HOME)
  local dir=$cwd line program sub arg path root flake gitdir
  local -i j
  local -a words snapshot=() blocked=()
  local -A seen=()
  local segments
  segments=$(split_command "$cmd")

  while IFS= read -r line; do
    IFS=$'\x1f' read -r -a words <<<"$line"
    ((${#words[@]})) || continue

    # Leading assignments and wrappers come before the program
    while ((${#words[@]})); do
      case ${words[0]} in
        export | sudo | env | command | exec | time | nohup) words=("${words[@]:1}") ;;
        [A-Za-z_]*=*)
          vars[${words[0]%%=*}]=${words[0]#*=}
          words=("${words[@]:1}")
          ;;
        *) break ;;
      esac
    done
    ((${#words[@]})) || continue
    program=${words[0]##*/}
    words=("${words[@]:1}")

    case $program in
      cd | pushd)
        while [[ ${words[0]:-} == -[LPe@]* ]]; do words=("${words[@]:1}"); done
        if ((${#words[@]} == 0)); then
          dir=$HOME
        elif [[ ${words[0]} == - ]]; then
          dir=$cwd
        else
          dir=$(resolve "${words[0]}" "$dir") || dir=$cwd
        fi
        ;;
      git)
        gitdir=$dir
        while ((${#words[@]})); do
          case ${words[0]} in
            -C)
              gitdir=$(resolve "${words[1]:-.}" "$gitdir") || gitdir=$dir
              words=("${words[@]:2}")
              ;;
            -c) words=("${words[@]:2}") ;;
            -*) words=("${words[@]:1}") ;;
            *) break ;;
          esac
        done
        sub=${words[0]:-}
        [[ $sub == worktree && ${words[1]:-} == add ]] && sub="worktree add"
        case $sub in
          commit | add | checkout | stash | "worktree add")
            if root=$(jj_root "$gitdir"); then
              blocked+=("git $sub in $root")
            fi
            ;;
        esac
        ;;
      nix | nh | nixos-rebuild | home-manager)
        snapshot+=("$dir")
        for ((j = 0; j < ${#words[@]}; j++)); do
          arg=${words[j]}
          case $arg in
            --flake=*) flake=${arg#--flake=} ;;
            --flake | -f)
              flake=${words[j + 1]:-}
              ((j++)) || true
              ;;
            -*) continue ;;
            *) flake=$arg ;;
          esac
          flake=${flake%%#*}
          flake=${flake%%\?*}
          flake=${flake#path:}
          flake=${flake#git+file://}
          [[ -n $flake ]] || continue
          path=$(resolve "$flake" "$dir") || continue
          [[ -d $path ]] && snapshot+=("$path")
        done
        ;;
    esac
  done <<<"$segments"

  if ((${#blocked[@]})); then
    {
      echo "Blocked ${blocked[*]}: this is a jj repo, so use jj instead of mutating git."
      echo "jj snapshots the working copy itself, so there's nothing to add or stash."
      echo "Use jj commit or jj describe -m to commit, jj new or jj edit to switch changes, jj restore to discard edits and jj workspace add for another checkout."
    } >&2
    exit "$block"
  fi

  # Snapshot each jj repo the nix command reads, so the flake sees new files
  for path in "${snapshot[@]}"; do
    root=$(jj_root "$path") || continue
    [[ -v "seen[$root]" ]] && continue
    seen[$root]=1
    local err
    if ! err=$(jj -R "$root" status 2>&1 >/dev/null); then
      {
        echo "Blocked: jj status failed in $root, so the flake might not see new files."
        echo "$err"
        echo "Fix the workspace (for example jj workspace update-stale) and run the command again."
      } >&2
      exit "$block"
    fi
  done
  return 0
}

# Format a Nix file after an edit, unless it was unformatted before
check_edit() {
  local cwd=$1 file=$2 dir root rel name baseline=new
  [[ $file == *.nix ]] || return 0
  [[ $file == /* ]] || file=$cwd/$file
  [[ -f $file ]] || return 0
  dir=$(dirname -- "$file")
  name=$(basename -- "$file")

  if root=$(jj_root "$dir"); then
    rel=$(realpath -m --relative-to="$root" -- "$file")
    rel=${rel//\\/\\\\}
    rel=${rel//\"/\\\"}
    local listed
    listed=$(jj -R "$root" --ignore-working-copy file list -r @- "root:\"$rel\"" 2>/dev/null) || return 0
    if [[ -n $listed ]]; then
      baseline=$(jj -R "$root" --ignore-working-copy file show -r @- "root:\"$rel\"" 2>/dev/null) || return 0
    fi
  elif git -C "$dir" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    if git -C "$dir" cat-file -e "HEAD:./$name" 2>/dev/null; then
      baseline=$(git -C "$dir" show "HEAD:./$name" 2>/dev/null) || return 0
    fi
  fi

  if [[ $baseline != new ]] && ! nixfmt --check - <<<"$baseline" >/dev/null 2>&1; then
    return 0
  fi

  local err
  if ! err=$(nixfmt -- "$file" 2>&1); then
    {
      echo "nixfmt couldn't format $file:"
      echo "$err"
    } >&2
    exit "$block"
  fi
  return 0
}

# Where a session's watched repos live, or fail for a session id that isn't a plain name
state_file() {
  local base=${XDG_RUNTIME_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}}/agents-hook
  [[ $1 =~ ^[A-Za-z0-9_][A-Za-z0-9_.-]*$ ]] || return 1
  mkdir -p "$base" || return 1
  echo "$base/$1"
}

# Print the nearest folder holding .jj, which also works for a file that doesn't exist yet
find_repo() {
  local path=$1
  while [[ $path == /* ]]; do
    if [[ -d $path/.jj ]]; then
      echo "$path"
      return 0
    fi
    [[ $path != / ]] || return 1
    path=${path%/*}
    path=${path:-/}
  done
  return 1
}

# Only repos the module lists may run their check, since it is code from the repo
checkable() {
  local pattern
  [[ -x $1/.agents/check ]] || return 1
  while IFS= read -r pattern; do
    [[ -n $pattern ]] || continue
    # shellcheck disable=SC2254 # the patterns are globs
    case $1 in $pattern) return 0 ;; esac
  done <<<"${AGENTS_HOOK_CHECK_REPOS:-}"
  return 1
}

# Before an edit, remember the repo's commit so the Stop hook knows whether the session changed it
watch_edit() {
  local session=$1 file=$3 state root commit seen
  [[ $file == /* ]] || file=$2/$file
  file=$(realpath -m -- "$file") || return 0
  root=$(find_repo "$file") || return 0
  checkable "$root" || return 0
  state=$(state_file "$session") || return 0
  if [[ -f $state ]]; then
    while IFS=$'\t' read -r seen _; do
      [[ $seen != "$root" ]] || return 0
    done <"$state"
  fi
  commit=$(jj -R "$root" log --no-graph -r @ -T commit_id 2>/dev/null) || return 0
  printf '%s\t%s\t%s\n' "$root" "$commit" "$commit" >>"$state" || true
  return 0
}

# Run .agents/check in each repo the session edited since its last check, printing what failed
check_stop() {
  local session=$1 again=$2 state root start checked current changed out rc result=0
  local -a lines=() from=()
  local -A seen=()
  state=$(state_file "$session") || return 0
  [[ -f $state ]] || return 0
  find "${state%/*}" -maxdepth 1 -type f -mtime +2 -delete 2>/dev/null || true

  while IFS=$'\t' read -r root start checked; do
    # Parallel edits can watch a repo twice, and the first line holds the earliest commit
    [[ -n $root && ! -v "seen[$root]" ]] || continue
    seen[$root]=1
    # A removed workspace or one the module doesn't list is dropped
    checkable "$root" || continue

    if ! current=$(jj -R "$root" log --no-graph -r @ -T commit_id 2>&1); then
      printf 'Skipped .agents/check in %s: jj could not read the working copy.\n%s\n\n' "$root" "$current"
      ((result == block)) || result=$warn
      lines+=("$root"$'\t'"$start"$'\t'"$checked")
      continue
    fi
    if [[ $current == "$checked" ]] \
      || { changed=$(jj -R "$root" --ignore-working-copy diff --from "$checked" --to "$current" --name-only 2>/dev/null) && [[ -z $changed ]]; }; then
      lines+=("$root"$'\t'"$start"$'\t'"$current")
      continue
    fi

    # Checking from the session's first commit keeps files it left unformatted from counting as unformatted before
    from=()
    if jj -R "$root" --ignore-working-copy log --no-graph -r "$start" -T '""' >/dev/null 2>&1; then
      from=(--from "$start")
    fi
    rc=0
    out=$(cd "$root" && timeout 540 ./.agents/check "${from[@]}" 2>&1) || rc=$?
    out=$(tail -n 60 <<<"$out")
    if ((rc == 0)); then
      lines+=("$root"$'\t'"$start"$'\t'"$current")
      continue
    fi
    if ((rc == 1)) && [[ $again != true ]]; then
      printf '.agents/check failed in %s after this session'\''s changes:\n%s\n' "$root" "$out"
      echo "Fix what your changes broke. If a failure comes from changes you didn't make, leave it alone and say so instead."
      echo
      result=$block
      lines+=("$root"$'\t'"$start"$'\t'"$checked")
      continue
    fi

    # Reported once per state, so a failure the agent can't fix never loops
    if ((rc == 1)); then
      printf '.agents/check still fails in %s after a retry:\n%s\n\n' "$root" "$out"
    else
      printf '.agents/check could not run in %s (exit %s):\n%s\n\n' "$root" "$rc" "$out"
    fi
    ((result == block)) || result=$warn
    lines+=("$root"$'\t'"$start"$'\t'"$current")
  done <"$state"

  if ((${#lines[@]})); then
    printf '%s\n' "${lines[@]}" >"$state.tmp" && mv -f -- "$state.tmp" "$state"
  else
    rm -f -- "$state"
  fi
  return "$result"
}

# Claude Code: read the hook JSON and pass the exit code through
claude() {
  local input event tool cwd session value rc=0
  input=$(cat)
  event=$(jq -r '.hook_event_name // ""' <<<"$input")
  tool=$(jq -r '.tool_name // ""' <<<"$input")
  cwd=$(jq -r '.cwd // ""' <<<"$input")
  session=$(jq -r '.session_id // ""' <<<"$input")
  [[ -n $cwd ]] || cwd=$PWD
  case $event:$tool in
    PreToolUse:Bash)
      value=$(jq -r '.tool_input.command // ""' <<<"$input")
      check_bash "$cwd" "$value"
      ;;
    PreToolUse:Edit | PreToolUse:MultiEdit | PreToolUse:Write | PreToolUse:NotebookEdit)
      value=$(jq -r '.tool_input.file_path // .tool_input.notebook_path // ""' <<<"$input")
      [[ -n $value ]] || return 0
      watch_edit "$session" "$cwd" "$value"
      ;;
    PostToolUse:Edit | PostToolUse:MultiEdit | PostToolUse:Write)
      value=$(jq -r '.tool_input.file_path // ""' <<<"$input")
      [[ -n $value ]] || return 0
      check_edit "$cwd" "$value"
      ;;
    Stop:*)
      value=$(jq -r '.stop_hook_active // false' <<<"$input")
      value=$(check_stop "$session" "$value") || rc=$?
      case $rc in
        0) ;;
        "$block")
          echo "$value" >&2
          exit "$block"
          ;;
        # Claude Code shows a systemMessage to the user without sending the agent back
        "$warn") jq -n --arg message "$value" '{systemMessage: $message}' ;;
        *) return "$rc" ;;
      esac
      ;;
  esac
}

case ${1:-}:$# in
  bash:3 | edit:3 | watch:4 | stop:3 | claude:1) ;;
  *) usage ;;
esac

# Run the check with errexit, then map its exit code for the harness
set +e
(
  set -e
  case $1 in
    bash) check_bash "$2" "$3" ;;
    edit) check_edit "$2" "$3" ;;
    watch) watch_edit "$2" "$3" "$4" ;;
    stop) check_stop "$2" "$3" >&2 ;;
    claude) claude ;;
  esac
)
status=$?
case $status in
  0) exit 0 ;;
  "$block") exit 2 ;;
  "$warn") exit 1 ;;
  *)
    echo "agents-hook: internal error (exit $status), check skipped" >&2
    exit 1
    ;;
esac

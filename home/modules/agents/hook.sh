# Harness-neutral checks for coding agents, with a thin adapter per harness

# Exit 0 allows and exit 2 blocks or reports, so checks use 3 internally to tell a block from a failing tool
block=3

usage() {
  echo "usage: agents-hook bash <cwd> <command> | edit <cwd> <file> | claude" >&2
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

# Claude Code: read the hook JSON and pass the exit code through
claude() {
  local input tool cwd value
  input=$(cat)
  tool=$(jq -r '.tool_name // ""' <<<"$input")
  cwd=$(jq -r '.cwd // ""' <<<"$input")
  [[ -n $cwd ]] || cwd=$PWD
  case $tool in
    Bash)
      value=$(jq -r '.tool_input.command // ""' <<<"$input")
      check_bash "$cwd" "$value"
      ;;
    Edit | MultiEdit | Write)
      value=$(jq -r '.tool_input.file_path // ""' <<<"$input")
      [[ -n $value ]] || return 0
      check_edit "$cwd" "$value"
      ;;
  esac
}

case ${1:-}:$# in
  bash:3 | edit:3 | claude:1) ;;
  *) usage ;;
esac

# Run the check with errexit, then map its exit code for the harness
set +e
(
  set -e
  case $1 in
    bash) check_bash "$2" "$3" ;;
    edit) check_edit "$2" "$3" ;;
    claude) claude ;;
  esac
)
status=$?
case $status in
  0) exit 0 ;;
  "$block") exit 2 ;;
  *)
    echo "agents-hook: internal error (exit $status), check skipped" >&2
    exit 1
    ;;
esac

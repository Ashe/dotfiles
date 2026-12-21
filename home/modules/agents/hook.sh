# Harness-neutral checks for coding agents, with a thin adapter per harness

# Exit 0 allows and exit 2 blocks or reports, so checks use other codes internally to tell those from a failing tool
block=3
# A Stop check that reports without blocking, so the agent isn't sent back to fix it
warn=4

usage() {
  echo "usage: agents-hook bash <cwd> <command> | edit <cwd> <file> | write <cwd> <file> | read <cwd> <path> | watch <session> <cwd> <file> | nudge-edit <session> <cwd> <file> | nudge-bash <session> <cwd> <command> | stop <session> <again> [<cwd>] | claude | codex" >&2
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

# Print the branches protected in the repo at protect_root, or in every listed repo when it's unknown
protected_branches() {
  local repo branch
  while IFS=$'\t' read -r repo branch; do
    [[ -n $branch ]] || continue
    # shellcheck disable=SC2254 # the repos are globs
    if [[ -z ${protect_root:-} ]]; then
      echo "$branch"
    else
      case $protect_root in $repo) echo "$branch" ;; esac
    fi
  done <<<"${AGENTS_HOOK_PROTECTED_BRANCHES-$'*\tmain'}"
}

# Set protect_root to the repo a git or jj command changes, left empty on another host or when it can't be told
find_protect_root() {
  protect_root=""
  [[ $remote == false && -z ${vars[GIT_DIR]:-} ]] || return 0
  protect_root=$(find_root "$1") || protect_root=""
}

# True when a protected branch matches a value, compared as a glob unless another kind is named
matches_protected() {
  local kind=$1 value=$2 branch
  while IFS= read -r branch; do
    [[ -n $branch ]] || continue
    # shellcheck disable=SC2053 # the value is a glob
    case $kind in
      exact) [[ $branch == "$value" ]] ;;
      glob) [[ $branch == $value ]] ;;
      substring) [[ $branch == *"$value"* ]] ;;
      regex) [[ $branch =~ $value ]] ;;
    esac && return 0
  done < <(protected_branches)
  return 1
}

# True when a jj string pattern could match a protected bookmark, where a bare name is a glob
jj_pattern_protected() {
  local part kind value hit
  local -a parts
  # Pattern expressions combine names with operators, so any part that matches counts
  IFS=' ' read -r -a parts <<<"${1//[|&~()]/ }"
  for part in "${parts[@]}"; do
    kind=glob
    value=$part
    if [[ $part =~ ^([a-z-]+):(.*)$ ]]; then
      kind=${BASH_REMATCH[1]}
      value=${BASH_REMATCH[2]}
    fi
    hit=1
    case $kind in
      exact | glob | substring | regex) if matches_protected "$kind" "$value"; then hit=0; fi ;;
      exact-i | glob-i | substring-i | regex-i)
        shopt -s nocasematch
        if matches_protected "${kind%-i}" "$value"; then hit=0; fi
        shopt -u nocasematch
        ;;
      # An unknown kind might be a newer pattern kind, so it counts
      *) hit=0 ;;
    esac
    ((hit)) || return 0
  done
  return 1
}

# True for decrypted secrets and the keys that decrypt them, on any host
secret_location() {
  case $1 in
    /run/secrets | /run/secrets/* | /run/secrets.d | /run/secrets.d/*) return 0 ;;
    /run/secrets-for-users | /run/secrets-for-users/* | /run/secrets-for-users.d | /run/secrets-for-users.d/*) return 0 ;;
    /var/lib/sops-nix | /var/lib/sops-nix/* | */sops/age | */sops/age/* | /etc/ssh/ssh_host_*_key) return 0 ;;
  esac
  [[ -n ${SOPS_AGE_KEY_FILE:-} && $1 == "$SOPS_AGE_KEY_FILE" ]]
}

# True when a search under a folder would reach decrypted secrets or keys on this machine
reaches_secrets() {
  local root=$1 place
  for place in /run/secrets /run/secrets.d /run/secrets-for-users /var/lib/sops-nix "${XDG_CONFIG_HOME:-$HOME/.config}/sops/age" ${SOPS_AGE_KEY_FILE:+"$SOPS_AGE_KEY_FILE"}; do
    [[ -e $place ]] || continue
    [[ $root == / || $place == "$root" || $place == "$root"/* ]] && return 0
  done
  return 1
}

# True when a shell word names decrypted secrets or keys, also when it can't be resolved
secret_word() {
  local word=$1 path
  local named='((^|[=:])(/run/secrets|/var/lib/sops-nix)|/sops/age(/|$)|(^|[=:])/etc/ssh/ssh_host_[[:alnum:]]+_key($|[^.[:alnum:]]))'
  local maybe='secrets|sops|ssh_host|^~|[$]'
  [[ $word =~ $named ]] && return 0
  [[ $remote == false ]] || return 1
  # Only words that could reach a secret are resolved, which keeps long commands fast
  [[ "$dir/$word" =~ $maybe ]] || return 1
  path=$(resolve "$word" "$dir") || return 1
  secret_location "$path"
}

# Print the nearest folder holding .jj or .git, which also works for a file that doesn't exist yet
find_root() {
  local path=$1
  while [[ $path == /* ]]; do
    if [[ -e $path/.jj || -e $path/.git ]]; then
      echo "$path"
      return 0
    fi
    [[ $path != / ]] || return 1
    path=${path%/*}
    path=${path:-/}
  done
  return 1
}

# True for a file that holds or configures secrets: a repo's top-level secrets folder, .sops.yaml or a sops-encrypted file
secret_file() {
  local path=$1 root
  secret_location "$path" && return 0
  [[ ${path##*/} != .sops.yaml ]] || return 0
  if root=$(find_root "$path"); then
    case ${path#"$root"/} in
      secrets | secrets/*) return 0 ;;
    esac
  fi
  # sops marks every encrypted value this way, whatever the file's format
  [[ -f $path ]] && grep -qsE 'ENC\[AES256_GCM,data:' -- "$path"
}

# Collect the words of a command that could name a file, leaving out messages, search patterns and printed text
path_words() {
  local word skip=false pattern=true
  checked=("$raw")
  case $program in
    echo | printf) return 0 ;;
  esac
  for word in "${args[@]}"; do
    if $skip; then
      skip=false
      continue
    fi
    case $program in
      git | jj)
        case $word in
          -m | --message | -o | --push-option)
            skip=true
            continue
            ;;
          -m?* | --message=* | --push-option=*) continue ;;
        esac
        ;;
      grep | egrep | rg | ag)
        case $word in
          -e | --regexp | -[!-]*e)
            skip=true
            pattern=false
            continue
            ;;
          -e?* | --regexp=*)
            pattern=false
            continue
            ;;
          -f | --file | --file=*) pattern=false ;;
        esac
        ;;
    esac
    checked+=("$word")
  done
  # Without -e or -f, a search's first word is its pattern
  if [[ $program == grep || $program == egrep || $program == rg || $program == ag ]] && $pattern; then
    for word in "${!checked[@]}"; do
      if ((word > 0)) && [[ ${checked[word]} != -* ]]; then
        unset 'checked[word]'
        break
      fi
    done
  fi
  return 0
}

# Drop a wrapper and its options from words, given the options that take a value
skip_options() {
  local valued=" $1 "
  words=("${words[@]:1}")
  while [[ ${words[0]:-} == -?* ]]; do
    if [[ ${words[0]} == -- ]]; then
      words=("${words[@]:1}")
      return 0
    fi
    if [[ $valued == *" ${words[0]} "* ]]; then
      words=("${words[@]:2}")
    else
      words=("${words[@]:1}")
    fi
  done
}

# Scan a command string that another command runs, such as bash -c or ssh
nested_commands() {
  scan_commands "$dir" "$1" $((depth + 1)) "$2"
}

# Scan the words of a command that another command runs, such as nix shell -c
nested_words() {
  local depth=$((depth + 1)) dir=$dir
  ((depth <= 4)) || return 0
  scan_words "$@"
}

# Scan each simple command of a shell string, run here or on another host
scan_commands() {
  local dir=$1 remote=$2 depth=$3 line segments
  local -a words
  ((depth <= 4)) || return 0
  segments=$(split_command "$4")
  while IFS= read -r line; do
    IFS=$'\x1f' read -r -a words <<<"$line"
    ((${#words[@]})) || continue
    scan_words "${words[@]}"
  done <<<"$segments"
}

# Check one simple command, already split into words, noting what it needs in the caller's lists
scan_words() {
  local -a words=() args=() targets=() checked=()
  local program raw word path i redirect='^([0-9]*|&)>>?\|?(.*)$' pending=false

  # Redirections write to the word after them, or to the rest of their own word
  for word in "$@"; do
    if $pending; then
      targets+=("$word")
      pending=false
    elif [[ $word =~ $redirect ]]; then
      if [[ -z ${BASH_REMATCH[2]} ]]; then
        pending=true
      elif [[ ${BASH_REMATCH[2]} != '&'* ]]; then
        targets+=("${BASH_REMATCH[2]}")
      fi
    elif [[ $word == '<'?* && $word != '<<<'* ]]; then
      words+=("${word#<}")
    elif [[ $word != '<' ]]; then
      words+=("$word")
    fi
  done

  # Leading assignments and wrappers come before the program
  while ((${#words[@]})); do
    case ${words[0]} in
      export | command | exec | time | nohup | builtin | if | then | elif | else | do | while | until | '!' | '{') words=("${words[@]:1}") ;;
      sudo) skip_options "-u -g -p -C -D -r -t -T -U --user --group --prompt --close-from --chdir --role --type --command-timeout --other-user" ;;
      doas) skip_options "-u -C" ;;
      env) skip_options "-u -C --unset --chdir" ;;
      nice) skip_options "-n --adjustment" ;;
      ionice) skip_options "-c -n -p -P -u --class --classdata" ;;
      stdbuf) skip_options "-i -o -e" ;;
      xargs) skip_options "-a -d -E -I -L -n -P -s --arg-file --delimiter --eof --replace --max-lines --max-args --max-procs --max-chars" ;;
      timeout)
        skip_options "-s -k --signal --kill-after"
        words=("${words[@]:1}")
        ;;
      [A-Za-z_]*=*)
        vars[${words[0]%%=*}]=${words[0]#*=}
        words=("${words[@]:1}")
        ;;
      *) break ;;
    esac
  done
  ((${#words[@]})) || return 0
  raw=${words[0]}
  program=${raw##*/}
  args=("${words[@]:1}")

  if [[ ${changes_only:-} != true ]]; then
    path_words
    for word in "${checked[@]}" "${targets[@]}"; do
      if secret_word "$word"; then
        secret+=("$program reaches decrypted secrets or the keys that decrypt them ($word)")
        break
      fi
    done
  fi

  # Programs that change the files they're given
  case $program in
    rm | rmdir | unlink | shred | truncate | touch | tee | chmod | chown | chgrp | mv | mkdir)
      for word in "${args[@]}"; do
        [[ $word == -* ]] || targets+=("$word")
      done
      ;;
    cp | install | ln | rsync)
      for word in "${args[@]}"; do
        [[ $word == -* ]] || path=$word
      done
      [[ -z ${path:-} ]] || targets+=("$path")
      ;;
    sed | perl)
      for word in "${args[@]}"; do
        if [[ $word == --in-place* || ($word == -[!-]* && $word == *i*) ]]; then
          for path in "${args[@]}"; do
            [[ $path == -* ]] || targets+=("$path")
          done
          break
        fi
      done
      ;;
    dd)
      for word in "${args[@]}"; do
        [[ $word != of=* ]] || targets+=("${word#of=}")
      done
      ;;
  esac

  # Looking for changes only needs the commands that move into a folder or run others
  if [[ ${changes_only:-} == true ]]; then
    record_changes
    case $program in
      cd | pushd | bash | sh | zsh | dash | ksh | eval) ;;
      *) return 0 ;;
    esac
  fi
  if [[ $remote == false ]]; then
    for word in "${targets[@]}"; do
      path=$(resolve "$word" "$dir") || continue
      if secret_file "$path"; then
        secret+=("$program writes $word, which holds or configures secrets")
      fi
    done
  fi

  case $program in
    cd | pushd)
      [[ $remote == false ]] || return 0
      while [[ ${args[0]:-} == -[LPe@]* ]]; do args=("${args[@]:1}"); done
      if ((${#args[@]} == 0)); then
        dir=$HOME
      elif [[ ${args[0]} == - ]]; then
        dir=$cwd
      else
        dir=$(resolve "${args[0]}" "$dir") || dir=$cwd
      fi
      ;;
    git) git_command ;;
    jj) jj_command ;;
    nix) nix_command ;;
    nh | nixos-rebuild | nixos-rebuild-ng | home-manager) note_flakes ;;
    sops) secret+=("sops, which decrypts, edits or re-keys secrets") ;;
    caddy-ca) secret+=("caddy-ca, which writes secrets") ;;
    ssh-to-age)
      for word in "${args[@]}"; do
        [[ $word != -private-key ]] || secret+=("ssh-to-age -private-key, which reads a private key")
      done
      ;;
    age | rage)
      for word in "${args[@]}"; do
        if [[ $word == --decrypt || ($word == -[!-]* && $word == *d*) ]]; then
          secret+=("$program --decrypt, which decrypts secrets")
          break
        fi
      done
      ;;
    bash | sh | zsh | dash | ksh)
      for ((i = 0; i < ${#args[@]}; i++)); do
        word=${args[i]}
        case $word in
          -o | +o) i=$((i + 1)) ;;
          --*) ;;
          -*c*)
            nested_commands "$remote" "${args[i + 1]:-}"
            break
            ;;
          -* | +*) ;;
          *) break ;;
        esac
      done
      ;;
    eval) nested_commands "$remote" "${args[*]}" ;;
    ssh) ssh_command ;;
    grep | egrep | rg | ag) search_command ;;
  esac
  return 0
}

# Note the paths a local command changes, for the first-change nudge
record_changes() {
  local word path sub=""
  [[ $remote == false ]] || return 0
  for word in "${targets[@]}"; do
    path=$(resolve "$word" "$dir") || continue
    changes+=("$path")
  done
  for word in "${args[@]}"; do
    if [[ $word != -* ]]; then
      sub=$word
      break
    fi
  done
  # Discarding work changes files without naming them
  case $program:$sub in
    jj:abandon | jj:restore | git:restore) changes+=("$dir") ;;
    git:checkout) [[ " ${args[*]} " != *" -- "* ]] || changes+=("$dir") ;;
  esac
  return 0
}

# Check a recursive search, which reads every file under its folders
search_command() {
  local word path recursive=false searched=false
  [[ $remote == false ]] || return 0
  [[ $program == grep || $program == egrep ]] || recursive=true
  for word in "${args[@]}"; do
    if [[ $word == --recursive || $word == --dereference-recursive || ($word == -[!-]* && $word == *[rR]*) ]]; then
      recursive=true
    fi
  done
  $recursive || return 0
  for word in "${args[@]}"; do
    [[ $word != -* ]] || continue
    path=$(resolve "$word" "$dir") || continue
    [[ -d $path ]] || continue
    searched=true
    if reaches_secrets "$path"; then
      secret+=("$program -r $word, which searches decrypted secrets or the keys that decrypt them")
      return 0
    fi
  done
  # With no folder named, the search starts where the command runs
  if ! $searched && reaches_secrets "$dir"; then
    secret+=("$program -r in $dir, which searches decrypted secrets or the keys that decrypt them")
  fi
  return 0
}

# Note the jj repos a nix-reading command uses, so they are snapshotted before it runs
note_flakes() {
  local arg flake path
  [[ $remote == false ]] || return 0
  snapshot+=("$dir")
  for ((i = 0; i < ${#args[@]}; i++)); do
    arg=${args[i]}
    case $arg in
      --flake=*) flake=${arg#--flake=} ;;
      --flake | -f)
        flake=${args[i + 1]:-}
        i=$((i + 1))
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
  return 0
}

# Check a git command: mutating git in a jj repo, and pushes to a protected branch
git_command() {
  local gitdir=$dir sub root elsewhere=false
  while ((${#args[@]})); do
    case ${args[0]} in
      -C)
        gitdir=$(resolve "${args[1]:-.}" "$gitdir") || gitdir=$dir
        args=("${args[@]:2}")
        ;;
      -c) args=("${args[@]:2}") ;;
      --git-dir | --work-tree)
        elsewhere=true
        args=("${args[@]:2}")
        ;;
      --git-dir=* | --work-tree=*)
        elsewhere=true
        args=("${args[@]:1}")
        ;;
      -*) args=("${args[@]:1}") ;;
      *) break ;;
    esac
  done
  [[ $remote == false ]] || gitdir=""
  find_protect_root "$gitdir"
  ! $elsewhere || protect_root=""
  sub=${args[0]:-}
  [[ $sub == worktree && ${args[1]:-} == add ]] && sub="worktree add"
  case $sub in
    commit | add | checkout | stash | "worktree add")
      if [[ -n $gitdir ]] && root=$(jj_root "$gitdir"); then
        blocked+=("git $sub in $root")
      fi
      ;;
    push) git_push "$gitdir" "${args[@]:1}" ;;
  esac
  return 0
}

# Check a git push for refspecs that would change a protected branch
git_push() {
  local gitdir=$1 arg src dst current delete=false
  local -a positional=()
  shift
  while (($#)); do
    arg=$1
    shift
    case $arg in
      --)
        positional+=("$@")
        break
        ;;
      --all | --mirror | --branches)
        protected+=("git push $arg, which pushes every branch, protected ones included")
        return 0
        ;;
      --dry-run | -n) return 0 ;;
      -d | --delete) delete=true ;;
      -o | --push-option | --repo | --receive-pack | --exec) (($# == 0)) || shift ;;
      -*) ;;
      *) positional+=("$arg") ;;
    esac
  done

  # The first word names the remote and the rest are refspecs
  if ((${#positional[@]} < 2)); then
    [[ -n $gitdir ]] || return 0
    current=$(git -C "$gitdir" symbolic-ref --quiet --short HEAD 2>/dev/null) || return 0
    if matches_protected exact "$current"; then
      protected+=("git push from $current with no refspec, which pushes a protected branch")
    fi
    return 0
  fi
  for arg in "${positional[@]:1}"; do
    arg=${arg#+}
    if [[ $arg == *:* ]] && ! $delete; then
      src=${arg%%:*}
      dst=${arg#*:}
    else
      src=$arg
      dst=$arg
    fi
    [[ -n $dst ]] || dst=$src
    if [[ $dst == HEAD || $dst == @ ]]; then
      [[ -n $gitdir ]] || continue
      dst=$(git -C "$gitdir" symbolic-ref --quiet --short HEAD 2>/dev/null) || continue
    fi
    dst=${dst#refs/heads/}
    if matches_protected glob "$dst"; then
      protected+=("git push to $dst, a protected branch")
    fi
  done
  return 0
}

# Check a jj command for pushes, bookmark moves and rewrites that could change a protected branch
jj_command() {
  local jjdir=$dir word cmd sub k name value root
  local valued=" -R --repository --at-op --at-operation --config --config-file --color -r --revision --revisions -b --bookmark -c --change --remote --named -t --to --from --tag -T --template -o --option --onto -m --message -f -A --insert-after -B --insert-before --into --changes-in --tool "
  local -a pos=() onames=() ovalues=() flags=() names=()
  i=0
  while ((i < ${#args[@]})); do
    word=${args[i]}
    if [[ $word == -- ]]; then
      pos+=("${args[@]:i+1}")
      break
    elif [[ $word == --*=* ]]; then
      onames+=("${word%%=*}")
      ovalues+=("${word#*=}")
    elif [[ $valued == *" $word "* ]]; then
      onames+=("$word")
      ovalues+=("${args[i + 1]:-}")
      i=$((i + 1))
    elif [[ $word == -[RrbctTomfAB]?* ]]; then
      onames+=("${word:0:2}")
      ovalues+=("${word:2}")
    elif [[ $word == -* ]]; then
      flags+=("$word")
    else
      pos+=("$word")
    fi
    i=$((i + 1))
  done

  for k in "${!onames[@]}"; do
    case ${onames[k]} in
      -R | --repository) jjdir=$(resolve "${ovalues[k]}" "$dir") || jjdir=$dir ;;
    esac
  done
  find_protect_root "$jjdir"
  if [[ -n $(protected_branches) ]]; then
    for word in "${flags[@]}"; do
      [[ $word != --ignore-immutable ]] || protected+=("jj --ignore-immutable, which rewrites commits already on a protected branch")
    done
  fi

  cmd=${pos[0]:-}
  sub=${pos[1]:-}
  names=("${pos[@]:2}")
  [[ $cmd != b ]] || cmd=bookmark
  jj_editor
  case $cmd:$sub in
    bookmark:a | bookmark:advance)
      if ((${#names[@]} == 0)); then
        protected+=("jj bookmark advance with no names, which can move a protected bookmark")
      fi
      ;;
    bookmark:m | bookmark:move)
      for k in "${!onames[@]}"; do
        [[ ${onames[k]} != --from ]] || protected+=("jj bookmark move --from, which can move a protected bookmark")
      done
      ;;
  esac
  case $cmd:$sub in
    bookmark:a | bookmark:advance | bookmark:m | bookmark:move | bookmark:s | bookmark:set | bookmark:c | bookmark:create | bookmark:d | bookmark:delete | bookmark:f | bookmark:forget | bookmark:r | bookmark:rename)
      for name in "${names[@]}"; do
        if jj_pattern_protected "$name"; then
          protected+=("jj bookmark $sub $name, which changes a protected bookmark")
          break
        fi
      done
      ;;
    git:push) jj_push ;;
  esac
  return 0
}

# Check a jj command for an editor or diff tool it would open, which hangs an agent's shell
jj_editor() {
  local message=false tool="" opts=" ${flags[*]} " why=""
  for k in "${!onames[@]}"; do
    case ${onames[k]} in
      -m | --message) message=true ;;
      --tool) tool=${ovalues[k]} ;;
    esac
  done
  case $cmd in
    describe | desc)
      [[ $message == true || $opts == *" --stdin "* ]] || why="without -m"
      ;;
    commit | ci) $message || why="without -m" ;;
    squash)
      [[ $message == true || $opts == *" -u "* || $opts == *" --use-destination-message "* ]] || why="without -m or -u"
      ;;
    split)
      if ! $message; then
        why="without -m"
      elif ((${#pos[@]} < 2)); then
        why="without filesets"
      fi
      ;;
    diffedit)
      editor+=("jj diffedit")
      return 0
      ;;
    resolve)
      [[ $opts == *" -l "* || $opts == *" --list "* || $tool == :* ]] || why="without --list or a builtin --tool such as :ours"
      [[ -z $why ]] || editor+=("jj resolve $why")
      return 0
      ;;
    config) [[ $sub != e && $sub != edit ]] || why="edit" ;;
  esac
  if [[ -z $why ]]; then
    if [[ $opts == *" -i "* || $opts == *" --interactive "* || $opts == *" --editor "* ]]; then
      why="with -i or --editor"
    elif [[ -n $tool ]]; then
      why="with --tool"
    fi
  fi
  [[ -z $why ]] || editor+=("jj $cmd $why")
}

# Check a jj git push, which can push a protected bookmark that differs from the remote's
jj_push() {
  local explicit=false revisions=false remote_name line
  local -a remotes=()
  for word in "${flags[@]}"; do
    case $word in
      --all | --tracked)
        protected+=("jj git push $word, which can push a protected bookmark")
        return 0
        ;;
      --deleted) revisions=true ;;
      --dry-run) return 0 ;;
    esac
  done
  for k in "${!onames[@]}"; do
    value=${ovalues[k]}
    case ${onames[k]} in
      -b | --bookmark)
        explicit=true
        if jj_pattern_protected "$value"; then
          protected+=("jj git push --bookmark $value, which pushes a protected bookmark")
        fi
        ;;
      -c | --change) explicit=true ;;
      --named)
        explicit=true
        if matches_protected exact "${value%%=*}"; then
          protected+=("jj git push --named $value, which pushes a protected bookmark")
        fi
        ;;
      -r | --revision | --revisions) revisions=true ;;
      --remote) remotes+=("$value") ;;
    esac
  done
  if $explicit && ! $revisions; then
    return 0
  fi

  # Without explicit names the push picks bookmarks itself, which is only safe while the protected ones match the remote
  if [[ $remote == true ]]; then
    protected+=("jj git push without --bookmark on another host, where the protected bookmarks can't be checked")
    return 0
  fi
  root=$(jj_root "$jjdir") || return 0
  if ((${#remotes[@]} == 0)); then
    remote_name=$(jj -R "$root" --ignore-working-copy config get git.push 2>/dev/null) || remote_name=origin
    remotes=("$remote_name")
  fi
  for remote_name in "${remotes[@]}"; do
    if line=$(protected_unsynced "$root" "$remote_name"); then
      protected+=("jj git push without --bookmark or --change while $line, so the push could move it")
    fi
  done
  return 0
}

# Print a protected bookmark whose local target differs from a remote's, or fail when they all match
protected_unsynced() {
  local root=$1 remote_name=$2 out branch name ref target
  local -A here=() there=()
  # Tabs collapse when read, so no field is ever empty
  if ! out=$(jj -R "$root" --ignore-working-copy bookmark list --all-remotes -T 'name ++ "\t" ++ if(remote, remote, "@") ++ "\t" ++ if(conflict, "conflict", if(normal_target, normal_target.commit_id(), "absent")) ++ "\n"' 2>/dev/null); then
    echo "jj couldn't list the bookmarks"
    return 0
  fi
  while IFS=$'\t' read -r name ref target; do
    [[ -n $name ]] || continue
    if [[ $ref == @ ]]; then
      here[$name]=$target
    elif [[ $ref == "$remote_name" ]]; then
      there[$name]=$target
    fi
  done <<<"$out"
  while IFS= read -r branch; do
    [[ -n $branch ]] || continue
    if [[ ${here[$branch]:-} != "${there[$branch]:-}" ]]; then
      echo "$branch differs from $branch@$remote_name"
      return 0
    fi
  done < <(protected_branches)
  return 1
}

# Check a nix command: what it reads and programs it runs
nix_command() {
  local word attr installable
  local one=" -I --include --inputs-from --reference-lock-file --output-lock-file --update-input --expr --file -f --profile --priority --store --eval-store --log-format --max-jobs -j --cores --builders --system --keep -k --unset -u --out-link -o --apply --template -t --extra-experimental-features --experimental-features --extra-substituters --substituters --extra-trusted-public-keys --trusted-public-keys --extra-platforms "
  local two=" --option --override-input --arg --argstr --arg-from-file "
  local -a pos=() after=()
  note_flakes
  i=0
  while ((i < ${#args[@]})); do
    word=${args[i]}
    case $word in
      --)
        after=("${args[@]:i+1}")
        break
        ;;
      -c | --command)
        if [[ ${pos[0]:-} == shell || ${pos[0]:-} == develop ]]; then
          after=("${args[@]:i+1}")
          break
        fi
        ;;
    esac
    if [[ $two == *" $word "* ]]; then
      i=$((i + 3))
    elif [[ $one == *" $word "* ]]; then
      i=$((i + 2))
    else
      [[ $word == -* ]] || pos+=("$word")
      i=$((i + 1))
    fi
  done

  case ${pos[0]:-} in
    run | shell | develop)
      for installable in "${pos[@]:1}"; do
        [[ $installable == *'#'* ]] || continue
        attr=${installable#*#}
        attr=${attr%%^*}
        attr=${attr##*.}
        case $attr in
          sops) secret+=("nix ${pos[0]} $installable, which runs sops") ;;
          caddy-ca) secret+=("nix ${pos[0]} $installable, which writes secrets") ;;
        esac
        [[ ${pos[0]} != run ]] || break
      done
      if [[ ${pos[0]} == run ]]; then
        installable=${pos[1]:-}
        attr=${installable#*#}
        attr=${attr%%^*}
        attr=${attr##*.}
        if [[ $installable == *'#'* && -n $attr ]]; then
          nested_words "$attr" "${pos[@]:2}" "${after[@]}"
        fi
      elif ((${#after[@]})); then
        nested_words "${after[@]}"
      fi
      ;;
  esac
  return 0
}

# Check the command ssh runs on another host
ssh_command() {
  local valued=" -B -b -c -D -E -e -F -I -i -J -L -l -m -O -o -P -p -Q -R -S -W -w "
  i=0
  while ((i < ${#args[@]})); do
    word=${args[i]}
    if [[ $word == -- ]]; then
      i=$((i + 1))
      break
    elif [[ $valued == *" $word "* ]]; then
      i=$((i + 2))
    elif [[ $word == -* ]]; then
      i=$((i + 1))
    else
      break
    fi
  done
  # The first word left is the host and the rest is the command
  ((${#args[@]} > i + 1)) || return 0
  local -a rest=("${args[@]:i+1}")
  nested_commands true "${rest[*]}"
}

# Check a shell command before it runs
check_bash() {
  local cwd=$1 cmd=$2 root path err
  local -a snapshot=() blocked=() secret=() protected=() editor=()
  local -A seen=()

  # Most commands touch no guarded tool or path, so skip the parsing for them
  grep -qE '(^|[^[:alnum:]_.-])(git|jj|nix|nh|nixos-rebuild|nixos-rebuild-ng|home-manager|sops|caddy-ca|ssh-to-age|age|rage|bash|sh|zsh|dash|ksh|eval|ssh|grep|egrep|rg|ag)([^[:alnum:]_.-]|$)|secrets|sops|ssh_host' <<<"$cmd" || return 0

  declare -gA vars=([HOME]=$HOME)
  scan_commands "$cwd" false 0 "$cmd"

  if ((${#secret[@]})); then
    {
      echo "Only the user reads or changes secrets, so agents never decrypt, print or write them, or read the keys that decrypt them."
      printf 'Blocked: %s.\n' "${secret[@]}"
      echo "Tell the user which secret is needed instead."
    } >&2
  fi
  if ((${#protected[@]})); then
    {
      echo "Changes reach a protected branch only through a pull request, so agents never push to one, move it or rewrite its commits."
      printf 'Blocked: %s.\n' "${protected[@]}"
      echo "Open a pull request instead."
    } >&2
  fi
  if ((${#blocked[@]})); then
    {
      echo "This is a jj repo, where mutating git commands fight jj's working copy."
      printf 'Blocked: %s.\n' "${blocked[@]}"
      echo "jj snapshots the working copy itself, so there's nothing to add or stash."
      echo "Use jj commit or jj describe -m to commit, jj new or jj edit to switch changes, jj restore to discard edits and jj workspace add for another checkout."
    } >&2
  fi
  if ((${#editor[@]})); then
    {
      echo "That command would open an editor or diff tool, which hangs the agent's shell."
      printf 'Blocked: %s.\n' "${editor[@]}"
      echo "Pass -m (or -u to jj squash), name the files for jj split, and leave out -i, --editor and --tool."
    } >&2
  fi
  if ((${#secret[@]} + ${#protected[@]} + ${#blocked[@]} + ${#editor[@]})); then
    exit "$block"
  fi

  # Snapshot each jj repo the nix command reads, so the flake sees new files
  for path in "${snapshot[@]}"; do
    root=$(jj_root "$path") || continue
    [[ -v "seen[$root]" ]] && continue
    seen[$root]=1
    if ! err=$(jj -R "$root" status 2>&1 >/dev/null); then
      {
        echo "The flake might not see new files, since jj status failed in $root."
        echo "$err"
        echo "Fix the workspace (for example jj workspace update-stale) and run the command again."
      } >&2
      exit "$block"
    fi
  done
  return 0
}

# Check a file edit before it runs, so secrets are never written
check_write() {
  local file=$2 path
  [[ $file == /* ]] || file=$1/$file
  path=$(realpath -m -- "$file") || return 0
  if secret_file "$path"; then
    {
      echo "Only the user edits secrets, so agents never write files that hold or configure them."
      echo "Blocked: $file."
      echo "Tell the user which keys and values are needed instead."
    } >&2
    exit "$block"
  fi
  return 0
}

# Check a read or search before it runs, so decrypted secrets and their keys stay unread
check_read() {
  local path=$2
  declare -gA vars=([HOME]=$HOME)
  path=$(resolve "$path" "$1") || path=$2
  if secret_location "$path" || secret_location "$2" || reaches_secrets "$path"; then
    {
      echo "Only the user reads secrets, so agents never read decrypted secrets or the keys that decrypt them."
      echo "Blocked: $2, which holds or reaches them."
    } >&2
    exit "$block"
  fi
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

# Print the workspaces and bookmarks left behind in the repo holding a folder, when the module lists that repo
tidy_report() {
  local root main repo name commit path work own kept listed=false
  local -a keep=()
  root=$(jj_root "$1") || return 0
  main=$(jj -R "$root" --ignore-working-copy workspace root --name default 2>/dev/null) || return 0
  while IFS= read -r repo; do
    [[ -n $repo && $repo -ef $main ]] && listed=true
  done <<<"${AGENTS_HOOK_TIDY_REPOS:-}"
  $listed || return 0

  while IFS=$'\t' read -r name commit; do
    [[ -n $name && $name != default ]] || continue
    path=$(jj -R "$main" --ignore-working-copy workspace root --name "$name" 2>/dev/null) || path=""
    if [[ -z $path || ! -d $path ]]; then
      echo "- workspace $name: its folder ${path:-(unknown)} is gone, so forget it with jj workspace forget $name"
      continue
    fi
    # A workspace still in use either holds work of its own or changed within the hour
    if [[ -n $(jj -R "$main" --ignore-working-copy log --no-graph -r "$commit & committer_date(after:\"1 hour ago\")" -T '"x"' 2>/dev/null) ]]; then
      continue
    fi
    work="::$commit ~ ::(trunk() | (working_copies() ~ $commit))"
    own=$(jj -R "$main" --ignore-working-copy log --no-graph -r "($work) ~ (empty() & description(exact:\"\"))" -T '"x"' 2>/dev/null) || continue
    if [[ -z $own ]]; then
      echo "- workspace $name at $path: no work of its own and idle for over an hour, so remove it once no session runs there"
    # Squash and rebase merges land the work without its changes, so only its content shows it landed
    elif agents-landed -R "$main" --ignore-working-copy "$work" >/dev/null 2>&1; then
      echo "- workspace $name at $path: its work has landed on trunk and it has been idle for over an hour, so remove it once no session runs there"
    fi
  done < <(jj -R "$main" --ignore-working-copy workspace list -T 'name ++ "\t" ++ target.commit_id() ++ "\n"' 2>/dev/null)

  mapfile -t keep <<<"${AGENTS_HOOK_KEEP_BOOKMARKS-main}"
  while IFS=$'\t' read -r name commit; do
    [[ -n $name ]] || continue
    for kept in "${keep[@]}"; do
      [[ $name != "$kept" ]] || continue 2
    done
    # A conflicted bookmark has no single target, so it can't be checked
    if [[ -n $commit ]] && agents-landed -R "$main" --ignore-working-copy "::$commit" >/dev/null 2>&1; then
      echo "- bookmark $name: its work has landed on trunk, so forget it with jj bookmark forget $name"
    else
      echo "- bookmark $name: forget it with jj bookmark forget $name once its work has landed"
    fi
  done < <(jj -R "$main" --ignore-working-copy bookmark list -T 'if(remote, "", name ++ "\t" ++ if(normal_target, normal_target.commit_id(), "") ++ "\n")' 2>/dev/null | sort -u)
}

# Print leftovers in the session's repo when they changed since the session last saw them, failing when there's nothing new
tidy_stop() {
  local state=$1 cwd=$2 report last=""
  [[ -n $cwd ]] || return 1
  report=$(tidy_report "$cwd")
  [[ ! -f $state.tidy ]] || last=$(<"$state.tidy")
  if [[ -z $report ]]; then
    rm -f -- "$state.tidy"
    return 1
  fi
  [[ $report != "$last" ]] || return 1
  printf '%s\n' "$report" >"$state.tidy" || true
  printf 'Workspaces and bookmarks left behind in this repo:\n%s\n\n' "$report"
}

# Run .agents/check in each repo the session edited since its last check, printing what failed
check_stop() {
  local session=$1 again=$2 cwd=${3:-} state root start checked current changed out rc result=0
  local -a lines=() from=()
  local -A seen=()
  state=$(state_file "$session") || return 0
  find "${state%/*}" -maxdepth 1 -type f -mtime +2 -delete 2>/dev/null || true
  if [[ ! -f $state ]]; then
    if tidy_stop "$state" "$cwd"; then
      return "$warn"
    fi
    return 0
  fi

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

  # Leftovers are for the user, so a failure that sends the agent back leaves them for the next turn
  if ((result != block)) && tidy_stop "$state" "$cwd"; then
    result=$warn
  fi
  return "$result"
}

# Print, once per session, a pointer to how the user likes changes made, when a path is in a repo the module lists
nudge_path() {
  local session=$1 root pattern state shown guide listed=false
  root=$(find_root "$2") || return 1
  while IFS= read -r pattern; do
    [[ -n $pattern ]] || continue
    # shellcheck disable=SC2254 # the patterns are globs
    case $root in $pattern) listed=true ;; esac
  done <<<"${AGENTS_HOOK_NUDGE_REPOS:-}"
  $listed || return 1
  state=$(state_file "$session") || return 1
  # Creating the marker fails when it exists, so parallel tool calls nudge once
  (set -C && : >"$state.nudged") 2>/dev/null || return 1

  shown=${root/#"$HOME"/\~}
  guide="The change skill holds the user's definition of done for changing code, so read it"
  if [[ -f $root/CONTRIBUTING.md ]]; then
    guide="The change skill holds the user's definition of done for changing code, and $shown/CONTRIBUTING.md says how this repo takes changes, so read both"
  fi
  echo "This session has started changing files in $shown. $guide before going further. If other sessions use this checkout too, keep your work separate from theirs, starting with this first change, unless the user said otherwise."
}

# Print the first-change nudge for a file an edit tool is about to change
nudge_edit() {
  local session=$1 file=$3
  [[ $file == /* ]] || file=$2/$file
  file=$(realpath -m -- "$file") || return 0
  nudge_path "$session" "$file" || true
}

# Print the first-change nudge for a shell command that changes files, which detection needn't catch every time
nudge_bash() {
  local session=$1 cwd=$2 cmd=$3 state path changes_only=true
  local -a changes=() snapshot=() blocked=() secret=() protected=() editor=()
  state=$(state_file "$session") || return 0
  [[ ! -e $state.nudged ]] || return 0
  grep -qE '(^|[^[:alnum:]_.-])(rm|rmdir|unlink|shred|truncate|touch|tee|chmod|chown|chgrp|mv|mkdir|cp|install|ln|rsync|sed|perl|dd|jj|git)([^[:alnum:]_.-]|$)|>' <<<"$cmd" || return 0
  declare -gA vars=([HOME]=$HOME)
  scan_commands "$cwd" false 0 "$cmd"
  for path in "${changes[@]}"; do
    if nudge_path "$session" "$path"; then
      return 0
    fi
  done
  return 0
}

# Add context for the model to a PreToolUse call without deciding it, so the user's permission rules still apply
context() {
  [[ -z $1 ]] || jq -n --arg context "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse", additionalContext: $context}}'
}

# Run a PreToolUse check, keeping its stdout from the harness, which reads stdout as JSON
pre() {
  local reason rc=0
  reason=$("$@" 2>&1 >/dev/null) || rc=$?
  ((rc)) || return 0
  [[ -z $reason ]] || printf '%s\n' "$reason" >&2
  exit "$rc"
}

# Claude Code: read the hook JSON and pass the exit code through
claude() {
  local input event tool cwd session agent value rc=0
  input=$(cat)
  event=$(jq -r '.hook_event_name // ""' <<<"$input")
  tool=$(jq -r '.tool_name // ""' <<<"$input")
  cwd=$(jq -r '.cwd // ""' <<<"$input")
  session=$(jq -r '.session_id // ""' <<<"$input")
  # Subagents share the session id but not its context, so each gets its own nudge
  agent=$(jq -r '.agent_id // ""' <<<"$input")
  [[ -n $cwd ]] || cwd=$PWD
  case $event:$tool in
    PreToolUse:Bash | PreToolUse:Monitor)
      value=$(jq -r '.tool_input.command // ""' <<<"$input")
      [[ -n $value ]] || return 0
      pre check_bash "$cwd" "$value"
      context "$(nudge_bash "$session${agent:+.$agent}" "$cwd" "$value")"
      ;;
    PreToolUse:Edit | PreToolUse:MultiEdit | PreToolUse:Write | PreToolUse:NotebookEdit)
      value=$(jq -r '.tool_input.file_path // .tool_input.notebook_path // ""' <<<"$input")
      [[ -n $value ]] || return 0
      pre check_write "$cwd" "$value"
      watch_edit "$session" "$cwd" "$value"
      context "$(nudge_edit "$session${agent:+.$agent}" "$cwd" "$value")"
      ;;
    PreToolUse:Read | PreToolUse:Grep)
      value=$(jq -r '.tool_input.file_path // .tool_input.path // ""' <<<"$input")
      [[ -n $value ]] || value=$cwd
      pre check_read "$cwd" "$value"
      ;;
    PostToolUse:Edit | PostToolUse:MultiEdit | PostToolUse:Write)
      value=$(jq -r '.tool_input.file_path // ""' <<<"$input")
      [[ -n $value ]] || return 0
      check_edit "$cwd" "$value"
      ;;
    Stop:*)
      value=$(jq -r '.stop_hook_active // false' <<<"$input")
      value=$(check_stop "$session" "$value" "$cwd") || rc=$?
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

# Print the files an apply_patch body adds, updates, deletes or moves to
patch_files() {
  local line
  while IFS= read -r line; do
    case $line in
      '*** Add File: '* | '*** Update File: '* | '*** Delete File: '*) echo "${line#*File: }" ;;
      '*** Move to: '*) echo "${line#'*** Move to: '}" ;;
    esac
  done <<<"$1"
}

# Codex: read the hook JSON, which follows Claude Code's, where shell commands and apply_patch bodies arrive as tool_input.command
codex() {
  local input event tool cwd session value file nudge="" rc=0
  local -a files=()
  input=$(cat)
  event=$(jq -r '.hook_event_name // ""' <<<"$input")
  tool=$(jq -r '.tool_name // ""' <<<"$input")
  cwd=$(jq -r '.cwd // ""' <<<"$input")
  session=$(jq -r '.session_id // ""' <<<"$input")
  value=$(jq -r '.tool_input.command // ""' <<<"$input")
  [[ -n $cwd ]] || cwd=$PWD
  [[ $tool != apply_patch ]] || mapfile -t files < <(patch_files "$value")
  case $event:$tool in
    PreToolUse:Bash)
      [[ -n $value ]] || return 0
      pre check_bash "$cwd" "$value"
      context "$(nudge_bash "$session" "$cwd" "$value")"
      ;;
    PreToolUse:apply_patch)
      for file in "${files[@]}"; do
        pre check_write "$cwd" "$file"
      done
      for file in "${files[@]}"; do
        watch_edit "$session" "$cwd" "$file"
        [[ -n $nudge ]] || nudge=$(nudge_edit "$session" "$cwd" "$file")
      done
      context "$nudge"
      ;;
    PostToolUse:apply_patch)
      for file in "${files[@]}"; do
        check_edit "$cwd" "$file"
      done
      ;;
    Stop:*)
      value=$(jq -r '.stop_hook_active // false' <<<"$input")
      value=$(check_stop "$session" "$value" "$cwd") || rc=$?
      case $rc in
        0) ;;
        # A blocked Stop sends the reason back to the agent as a new prompt
        "$block") jq -n --arg reason "$value" '{decision: "block", reason: $reason}' ;;
        "$warn") jq -n --arg message "$value" '{systemMessage: $message}' ;;
        *) return "$rc" ;;
      esac
      ;;
  esac
}

case ${1:-}:$# in
  bash:3 | edit:3 | write:3 | read:3 | watch:4 | nudge-edit:4 | nudge-bash:4 | stop:3 | stop:4 | claude:1 | codex:1) ;;
  *) usage ;;
esac

# Run the check with errexit, then map its exit code for the harness
set +e
(
  set -e
  case $1 in
    bash) check_bash "$2" "$3" ;;
    edit) check_edit "$2" "$3" ;;
    write) check_write "$2" "$3" ;;
    read) check_read "$2" "$3" ;;
    watch) watch_edit "$2" "$3" "$4" ;;
    nudge-edit) nudge_edit "$2" "$3" "$4" ;;
    nudge-bash) nudge_bash "$2" "$3" "$4" ;;
    stop) check_stop "$2" "$3" "${4:-}" >&2 ;;
    claude) claude ;;
    codex) codex ;;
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

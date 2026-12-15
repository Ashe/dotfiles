#!/usr/bin/env bash
# Finds the repo's waiting markers and checks whether what each one waits for has happened
# Nix expressions are single-quoted on purpose because Nix interpolates them, not bash
# shellcheck disable=SC2016
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "$0")/common.sh"

usage="usage: upstream-patrol.sh [-C repo] [-r revision]  (revision defaults to @, exit 0 every wait goes on, 1 a wait is over or a marker is bad, 2 usage or tool error, 3 some couldn't be checked)"
dir=$PWD
target=@
while [[ $# -gt 0 ]]; do
  case $1 in
    -C) [[ $# -ge 2 ]] || die "$usage"; dir=$2; shift 2 ;;
    -r) [[ $# -ge 2 ]] || die "$usage"; target=$2; shift 2 ;;
    *) die "$usage" ;;
  esac
done
use_repo "$dir"
# jj reads and prints paths relative to the current directory, so the root keeps them repo-relative
cd "$repo"
run=$(run_dir upstream-patrol) || die "no run dir"

# Resolved once after the snapshot, so every read below sees the same commit
commit=$(jj -R "$repo" --ignore-working-copy log --no-graph -r "exactly($target, 1)" -T 'commit_id' 2>"$run/revision.err") ||
  die "can't resolve $target to one revision: $(grep -m1 'Error' "$run/revision.err" || echo "see $run/revision.err")"
note "checking $target ($(jj -R "$repo" --ignore-working-copy log --no-graph -r "$commit" -T 'commit_id.short() ++ " " ++ description.first_line()'))"

# Built in pieces so this file never holds a marker of its own
prefix="# Wait""ing: "
self_files='root:".agents/lib/upstream-patrol.sh" | root:".agents/lib/upstream-patrol.nix"'

candidates=$run/candidates
jj -R "$repo" --ignore-working-copy file search -r "$commit" -n -p 'regex-i:#[[:space:]]*wait''ing:' \
  "(root-glob:\"**/*.nix\" | root-glob:\"**/*.sh\") ~ ($self_files)" >"$candidates" ||
  die "jj file search failed in $repo"
jj -R "$repo" --ignore-working-copy file show -r "$commit" flake.lock >"$run/flake.lock" ||
  die "can't read flake.lock at $target"

where=() cond=() action=() status=() detail=()
nix_queries=""

set_result() {
  status[$1]=$2
  detail[$1]=$3
}

# Reads a value out of a saved JSON file, with the file and any argument passed through the environment
json() {
  PATROL_JSON=$1 PATROL_ARG=${3:-} nix eval --impure --raw --expr "
    let
      j = builtins.fromJSON (builtins.readFile (builtins.getEnv \"PATROL_JSON\"));
      arg = builtins.getEnv \"PATROL_ARG\";
      clean = s: builtins.replaceStrings [ \"\n\" \"\t\" \"\r\" ] [ \" \" \" \" \" \" ] (toString s);
    in $2"
}

token=${GITHUB_TOKEN:-}
# gh isn't a dependency, its token is only borrowed when it happens to be installed
if [[ -z $token ]] && command -v gh >/dev/null; then
  token=$(gh auth token 2>/dev/null || true)
fi

# Prints the HTTP status, or 000 when curl couldn't reach GitHub, and keeps the token off the command line
github() {
  local path=$1 out=$2 code
  code=$(
    {
      echo 'header = "Accept: application/vnd.github+json"'
      [[ -n $token ]] && echo "header = \"Authorization: Bearer $token\""
      true
    } | curl -sL --max-time 60 --config - -D "$out.headers" -o "$out" -w '%{http_code}' \
      "https://api.github.com/$path" 2>/dev/null
  ) || code=000
  echo "${code:-000}"
}

# Only the first lookup of a marker can show the marker itself is wrong
http_problem() {
  local code=$1 out=$2 first=$3
  if [[ $first == yes && ($code == 404 || $code == 410) ]]; then
    echo "bad|GitHub returned $code, so the issue, PR or release doesn't exist"
  elif [[ $code == 000 ]]; then
    echo "unknown|couldn't reach GitHub"
  elif grep -qi '^x-ratelimit-remaining: 0' "$out.headers" 2>/dev/null; then
    echo "unknown|GitHub's rate limit ran out, set GITHUB_TOKEN to raise it"
  else
    echo "unknown|GitHub returned $code"
  fi
}

# Root nixpkgs input, since flake.lock holds other inputs' nixpkgs nodes too
lock_info=$(PATROL_JSON=$run/flake.lock nix eval --impure --raw --expr '
  let
    l = builtins.fromJSON (builtins.readFile (builtins.getEnv "PATROL_JSON"));
    n = l.nodes.${l.nodes.root.inputs.nixpkgs};
  in
  if n.locked.type == "github" then
    "${n.locked.owner} ${n.locked.repo} ${n.original.ref or "HEAD"} ${n.locked.rev} ${n.locked.narHash}"
  else
    "unsupported ${n.locked.type}"
') || die "can't read the nixpkgs input from flake.lock"
read -r np_owner np_repo np_ref np_rev np_hash <<<"$lock_info"
np_head="" np_problem=""
if [[ $np_owner == unsupported ]]; then
  np_problem="the nixpkgs input isn't a github input, so it can't be checked"
fi

nixpkgs_head() {
  [[ -n $np_head || -n $np_problem ]] && return 0
  local ref=refs/heads/$np_ref
  [[ $np_ref == HEAD ]] && ref=HEAD
  np_head=$(git ls-remote "https://github.com/$np_owner/$np_repo" "$ref" 2>/dev/null | awk '{ print $1 }') || true
  [[ -n $np_head ]] || np_problem="couldn't look up the head of $np_ref"
}

is_nixpkgs() {
  [[ ${1,,} == "${np_owner,,}/${np_repo,,}" ]]
}

check_issue() {
  local i=$1 owner=$2 repo=$3 num=$4 out=$run/issue-$1.json code problem info kind state reason merged title
  code=$(github "repos/$owner/$repo/issues/$num" "$out")
  if [[ $code != 200 ]]; then
    problem=$(http_problem "$code" "$out" yes)
    set_result "$i" "${problem%%|*}" "${problem#*|}"
    return
  fi
  info=$(json "$out" '"${if j ? pull_request then "pr" else "issue"}\t${j.state}\t${if j.state_reason or null == null then "-" else clean j.state_reason}\t${if j.pull_request.merged_at or null == null then "-" else clean j.pull_request.merged_at}\t${clean j.title}"') || {
    set_result "$i" unknown "couldn't read GitHub's reply"
    return
  }
  # Tabs are whitespace to read, so empty fields come as - to keep the columns in place
  IFS=$'\t' read -r kind state reason merged title <<<"$info"
  [[ $reason == - ]] && reason=""
  [[ $merged == - ]] && merged=""
  if [[ $kind == issue ]]; then
    if [[ $state == closed ]]; then
      set_result "$i" over "issue \"$title\" was closed${reason:+ as $reason}"
    else
      set_result "$i" waiting "issue \"$title\" is still open"
    fi
  elif [[ -n $merged ]]; then
    if is_nixpkgs "$owner/$repo"; then
      check_nixpkgs_pr "$i" "$num" "$title" "$merged"
    else
      set_result "$i" over "PR \"$title\" was merged on ${merged%%T*}"
    fi
  elif [[ $state == closed ]]; then
    set_result "$i" over "PR \"$title\" was closed without being merged"
  else
    set_result "$i" waiting "PR \"$title\" is still open"
  fi
}

# Prints yes when the commit is in the rev, no when it isn't, and a problem line otherwise
contains() {
  local sha=$1 rev=$2 out=$3 code
  # From the rev to the commit, since the other way round the reply carries a diff of up to a megabyte
  code=$(github "repos/$np_owner/$np_repo/compare/$rev...$sha?per_page=1" "$out")
  if [[ $code != 200 ]]; then
    http_problem "$code" "$out" no
    return
  fi
  case $(json "$out" 'j.status' || echo error) in
    behind | identical) echo yes ;;
    ahead | diverged) echo no ;;
    *) echo "unknown|couldn't read GitHub's compare reply" ;;
  esac
}

check_nixpkgs_pr() {
  local i=$1 num=$2 title=$3 merged=$4 out=$run/pull-$1.json code problem sha in_head in_lock
  nixpkgs_head
  if [[ -n $np_problem ]]; then
    set_result "$i" unknown "PR \"$title\" was merged, but $np_problem"
    return
  fi
  code=$(github "repos/$np_owner/$np_repo/pulls/$num" "$out")
  if [[ $code != 200 ]]; then
    problem=$(http_problem "$code" "$out" no)
    set_result "$i" "${problem%%|*}" "${problem#*|}"
    return
  fi
  sha=$(json "$out" 'clean (j.merge_commit_sha or "")') || sha=""
  if [[ ! $sha =~ ^[0-9a-f]{40}$ ]]; then
    set_result "$i" unknown "PR \"$title\" was merged, but GitHub gave no merge commit"
    return
  fi
  in_head=$(contains "$sha" "$np_head" "$run/head-$i.json")
  if [[ $in_head != yes && $in_head != no ]]; then
    set_result "$i" unknown "PR \"$title\" was merged, but ${in_head#*|}"
    return
  fi
  if [[ $in_head == no ]]; then
    set_result "$i" waiting "PR \"$title\" was merged on ${merged%%T*} but hasn't reached $np_ref yet"
    return
  fi
  in_lock=$(contains "$sha" "$np_rev" "$run/lock-$i.json")
  case $in_lock in
    yes) set_result "$i" over "PR \"$title\" is in $np_ref and in the lock" ;;
    no) set_result "$i" over "PR \"$title\" is in $np_ref but not in the lock yet, so it needs a flake update" ;;
    *) set_result "$i" over "PR \"$title\" is in $np_ref, and whether the lock has it is unknown: ${in_lock#*|}" ;;
  esac
}

check_release() {
  local i=$1 owner=$2 repo=$3 want=$4 out=$run/release-$1.json code problem info tag cmp
  code=$(github "repos/$owner/$repo/releases/latest" "$out")
  if [[ $code != 200 ]]; then
    problem=$(http_problem "$code" "$out" yes)
    [[ $code == 404 ]] && problem="bad|$owner/$repo has no releases on GitHub, so pick another condition"
    set_result "$i" "${problem%%|*}" "${problem#*|}"
    return
  fi
  info=$(json "$out" '
    let
      strip = v: if builtins.match "v[0-9].*" v != null then builtins.substring 1 (-1) v else v;
    in
    "${clean j.tag_name}\t${toString (builtins.compareVersions (strip j.tag_name) (strip arg))}"' "$want") || {
    set_result "$i" unknown "couldn't read GitHub's reply"
    return
  }
  IFS=$'\t' read -r tag cmp <<<"$info"
  if [[ $cmp -ge 0 ]]; then
    set_result "$i" over "the latest release is $tag"
  else
    set_result "$i" waiting "the latest release is $tag"
  fi
}

today=$(date +%F)
name='[A-Za-z0-9_.-]+'
attr='[A-Za-z0-9_+-]+(\.[A-Za-z0-9_+-]+)*'
version='[^[:space:],]+'
n=0
while IFS= read -r line; do
  [[ -n $line ]] || continue
  file=${line%%:*}
  rest=${line#*:}
  lineno=${rest%%:*}
  text=${rest#*:}
  i=$n
  n=$((n + 1))
  where[i]="$file:$lineno"
  body=${text#*"$prefix"}
  cond[i]=${body%%, then *}
  action[i]=${body#*, then }

  if [[ ! $text =~ ^[[:space:]]*"$prefix" ]]; then
    cond[i]=$text action[i]=""
    set_result "$i" bad "not a marker line: it must be its own line starting with \`$prefix\`, with that spelling"
    continue
  fi
  if [[ $body != *", then "* || -z ${action[i]} || ${cond[i]} == "" ]]; then
    action[i]=""
    set_result "$i" bad "missing \`, then <action>\` after the condition"
    continue
  fi
  if [[ $text == *. ]]; then
    set_result "$i" bad "ends with a full stop"
    continue
  fi

  c=${cond[i]}
  if [[ $c =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]; then
    if [[ $(date -d "$c" +%F 2>/dev/null || true) != "$c" ]]; then
      set_result "$i" bad "$c isn't a real date"
    elif [[ $today > $c || $today == "$c" ]]; then
      set_result "$i" over "$c has come"
    else
      set_result "$i" waiting "$c hasn't come yet"
    fi
  elif [[ $c =~ ^($name)/($name)#([0-9]+)$ ]]; then
    check_issue "$i" "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" "${BASH_REMATCH[3]}"
  elif [[ $c =~ ^nixpkgs#($attr)$ ]]; then
    nix_queries+="$i"$'\t'"${BASH_REMATCH[1]}"$'\t'$'\n'
  elif [[ $c =~ ^nixpkgs#($attr)\ \>=\ ($version)$ ]]; then
    nix_queries+="$i"$'\t'"${BASH_REMATCH[1]}"$'\t'"${BASH_REMATCH[3]}"$'\n'
  elif [[ $c =~ ^($name)/($name)\ \>=\ ($version)$ ]]; then
    check_release "$i" "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" "${BASH_REMATCH[3]}"
  else
    set_result "$i" bad "unknown condition \`$c\`"
  fi
done <"$candidates"

# Every nixpkgs marker shares one eval, so nixpkgs is only imported twice
if [[ -n $nix_queries ]]; then
  nixpkgs_head
  if [[ -z $np_problem ]]; then
    note "checking nixpkgs markers against $np_ref and the lock"
    export PATROL_LIB=$lib_dir/upstream-patrol.nix PATROL_QUERIES=$nix_queries PATROL_BRANCH=$np_ref
    export PATROL_HEAD=https://github.com/$np_owner/$np_repo/archive/$np_head.tar.gz
    export PATROL_LOCK=https://github.com/$np_owner/$np_repo/archive/$np_rev.tar.gz PATROL_HASH=$np_hash
    # The head is the locked rev right after an update, and the hash then saves downloading it again
    PATROL_HEAD_HASH=""
    [[ $np_head == "$np_rev" ]] && PATROL_HEAD_HASH=$np_hash
    export PATROL_HEAD_HASH
    eval_nixpkgs() {
      PATROL_QUERIES=$1 nix eval --impure --raw --expr '
        let e = builtins.getEnv; in
        import (e "PATROL_LIB") {
          headUrl = e "PATROL_HEAD";
          headHash = e "PATROL_HEAD_HASH";
          lockUrl = e "PATROL_LOCK";
          lockHash = e "PATROL_HASH";
          branch = e "PATROL_BRANCH";
          queries = e "PATROL_QUERIES";
        }' 2>"$run/nixpkgs.err"
    }
    first_error() {
      # Lix puts the message on the last error line, after the trace
      local msg
      msg=$(grep -E 'error: .+' "$run/nixpkgs.err" | tail -n 1 | sed 's/^[[:space:]]*//' || true)
      echo "${msg:-see $run/nixpkgs.err}"
    }
    if results=$(eval_nixpkgs "$nix_queries"); then
      while IFS=$'\t' read -r i s d; do
        [[ -n $i ]] && set_result "$i" "$s" "$d"
      done <<<"$results"
    elif ! eval_nixpkgs $'probe\tlib\t\n' >/dev/null; then
      np_problem="evaluating nixpkgs failed: $(first_error)"
    else
      # nixpkgs itself evaluates, so one attribute broke the batch and each marker is checked alone to find it
      while IFS= read -r query; do
        [[ -n $query ]] || continue
        if results=$(eval_nixpkgs "$query"$'\n'); then
          IFS=$'\t' read -r i s d <<<"$results"
          set_result "$i" "$s" "$d"
        else
          set_result "${query%%$'\t'*}" unknown "evaluating this attribute failed: $(first_error)"
        fi
      done <<<"$nix_queries"
    fi
  fi
  if [[ -n $np_problem ]]; then
    while IFS=$'\t' read -r i _; do
      [[ -n $i ]] && set_result "$i" unknown "$np_problem"
    done <<<"$nix_queries"
  fi
fi

declare -A count=([over]=0 [bad]=0 [unknown]=0 [waiting]=0)
for s in over bad unknown waiting; do
  for ((i = 0; i < n; i++)); do
    [[ ${status[i]:-unknown} == "$s" ]] || continue
    count[$s]=$((count[$s] + 1))
    line="- **$s** \`${where[i]}\` \`${cond[i]}\`: ${detail[i]:-not checked}"
    [[ -n ${action[i]} ]] && line+=". Then: ${action[i]}"
    echo "$line"
  done
done
api_calls=$(find "$run" -name "*.headers" | wc -l)
note "$api_calls GitHub API calls${token:+ with a token}, run dir $run"

summary="$n markers: ${count[over]} over, ${count[bad]} bad, ${count[unknown]} unknown, ${count[waiting]} waiting"
if ((count[over] + count[bad] > 0)); then
  finish 1 "$summary"
elif ((count[unknown] > 0)); then
  finish 3 "$summary"
fi
finish 0 "$summary"

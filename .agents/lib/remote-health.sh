#!/usr/bin/env bash
# Runs on a remote host without root and reports failed units, changed oneshots that haven't run since a switch, and auth errors in the journal
set -uo pipefail

baseline=""
baseline_from="the --baseline argument"
while [[ $# -gt 0 ]]; do
  case $1 in
    --baseline) [[ $# -ge 2 ]] || exit 2; baseline=$2; shift 2 ;;
    *) echo "usage: remote-health.sh [--baseline <system path>]  (exit 0 healthy, 1 problems listed, 2 usage error)" >&2; exit 2 ;;
  esac
done

current=$(readlink -f /run/current-system)
# The link changes when a switch activates, so it dates the last switch
since=$(stat -c %Y /run/current-system)
if [[ -z $baseline ]]; then
  # A switch log whose new system is the running one names the system that switch replaced, skipping later switches that changed nothing
  while read -r log; do
    grep -qxF "dotfiles-switch-new: $current" "$log" || continue
    found_baseline=$(sed -n 's/^dotfiles-switch-baseline: //p' "$log" | head -n 1)
    if [[ -n $found_baseline && $found_baseline != "$current" ]]; then
      baseline=$found_baseline
      baseline_from="the switch logged in $log"
      break
    fi
  done < <(ls -t ~/.cache/dotfiles-agents/switch-*.log ~/.cache/dotfiles-skills/switch-*.log 2>/dev/null)
fi
if [[ -z $baseline ]]; then
  baseline_from="the previous generation"
  # Generations can have gaps or be rolled back, so take the newest one below the current that isn't the current system
  current_gen=""
  gens=$(find /nix/var/nix/profiles -maxdepth 1 -name 'system-*-link' -printf '%f\n' | sed 's/^system-\([0-9]*\)-link$/\1/' | sort -n)
  for n in $gens; do
    [[ $(readlink -f "/nix/var/nix/profiles/system-$n-link") == "$current" ]] && current_gen=$n
  done
  while read -r n; do
    [[ -n $current_gen && $n -ge $current_gen ]] && continue
    target=$(readlink -f "/nix/var/nix/profiles/system-$n-link")
    if [[ $target != "$current" ]]; then
      baseline=$target
      break
    fi
  done < <(sort -rn <<<"$gens")
fi

problems=0
state=$(systemctl is-system-running 2>&1)
[[ $state == running ]] || problems=1
echo "## $(</proc/sys/kernel/hostname) health since $(date -d "@$since" '+%F %T %Z')"
echo
echo "system: $state"
echo
echo "### Failed units"
failed=$(systemctl --failed --no-legend --plain --no-pager)
echo "${failed:-none}"
[[ -z $failed ]] || problems=1

echo
echo "### Changed oneshots that haven't run since then"
units_dir=etc/systemd/system
changed=()
if [[ -z $baseline ]]; then
  echo "skipped: no earlier generation to compare with"
elif [[ ! -d $baseline/$units_dir ]]; then
  echo "skipped: $baseline is gone, probably garbage-collected"
elif [[ $baseline == "$current" ]]; then
  echo "skipped: the system didn't change"
else
  echo "comparing with $baseline, from $baseline_from"
  # Raw contents, as switch-to-configuration compares them, because a config edit often only changes a store hash
  unit_text() {
    cat "$1" "$1.d"/*.conf 2>/dev/null
  }
  for f in "$current/$units_dir"/*.service; do
    unit=${f##*/}
    [[ $unit == *@.service ]] && continue
    old=$baseline/$units_dir/$unit
    if [[ ! -e $old ]] || ! cmp -s <(unit_text "$f") <(unit_text "$old"); then
      changed+=("$unit")
    fi
  done

  # Same-named paths with a new hash were rebuilt, often from changed config, while new names are mostly new package versions
  describe() {
    local unit=$1 new old old_paths new_paths moved rebuilt added other
    new=$(unit_text "$current/$units_dir/$unit")
    if [[ ! -e $baseline/$units_dir/$unit ]]; then
      echo "new unit"
      return
    fi
    old=$(unit_text "$baseline/$units_dir/$unit")
    store_paths() { grep -oE '/nix/store/[0-9a-z]{32}-[^/[:space:]"'\'';:]+' | sort -u; }
    old_paths=$(store_paths <<<"$old")
    new_paths=$(store_paths <<<"$new")
    names() { cut -c45- | sort -u; }
    moved=$(comm -13 <(echo "$old_paths") <(echo "$new_paths") | names)
    rebuilt=$(comm -12 <(echo "$moved") <(names <<<"$old_paths") | paste -sd, - | sed 's/,/, /g')
    added=$(comm -23 <(echo "$moved") <(names <<<"$old_paths") | paste -sd, - | sed 's/,/, /g')
    strip() { sed -E 's#/nix/store/[0-9a-z]{32}-#/nix/store/#g'; }
    other=$(diff <(strip <<<"$old") <(strip <<<"$new") | grep -c '^[<>]')
    echo "rebuilt: ${rebuilt:-none}; new versions or names: ${added:-none}; lines changed apart from hashes: $other"
  }

  found=false
  if [[ ${#changed[@]} -gt 0 ]]; then
    while IFS='|' read -r id type state load exit_ts triggered; do
      [[ $load == loaded && $type == oneshot ]] || continue
      [[ $state == inactive || $state == failed ]] || continue
      ts=${exit_ts#@}
      # On-demand units such as sleep or kexec never run unless asked, so a never-run unit only counts when something active wants it and its conditions passed
      if [[ -z $ts && -z $triggered ]]; then
        wanted=false
        for by in $(systemctl show -p WantedBy,RequiredBy --value -- "$id"); do
          systemctl is-active --quiet -- "$by" && wanted=true
        done
        $wanted || continue
        # ConditionResult reads no until the unit is first started, so only trust it once the conditions were checked
        if [[ -n $(systemctl show -p ConditionTimestamp --value -- "$id") && $(systemctl show -p ConditionResult --value -- "$id") == no ]]; then
          continue
        fi
      fi
      if [[ -z $ts ]]; then
        when="never ran"
      elif [[ $ts -lt $since ]]; then
        when="last ran $(date -d "@$ts" '+%F %T')"
      else
        continue
      fi
      found=true
      problems=1
      timer=""
      for trigger in $triggered; do
        [[ $trigger == *.timer ]] || continue
        next=$(systemctl list-timers --all --no-legend --no-pager -- "$trigger" | awk '$1 != "-" { print $1, $2, $3, $4 }')
        timer+=", $trigger next fires ${next:-never}"
      done
      echo "- $id ($state, $when$timer): $(describe "$id")"
    done < <(
      systemctl show --timestamp=unix -p Id,Type,ActiveState,LoadState,ExecMainExitTimestamp,TriggeredBy -- "${changed[@]}" |
        awk -F= '
          /^$/ { if (id != "") print id "|" type "|" state "|" load "|" ts "|" trig; id = type = state = load = ts = trig = ""; next }
          $1 == "Id" { id = $2 } $1 == "Type" { type = $2 } $1 == "ActiveState" { state = $2 }
          $1 == "LoadState" { load = $2 } $1 == "ExecMainExitTimestamp" { ts = $2 } $1 == "TriggeredBy" { trig = $2 }
          END { if (id != "") print id "|" type "|" state "|" load "|" ts "|" trig }
        '
    )
  fi
  $found || echo "none"
  echo "not detected: a oneshot whose unit file is unchanged but whose secret or template content changed, unless its module sets restartUnits"
fi

echo
echo "### Auth errors in the journal"
pattern='unauthori[sz]ed|forbidden|permission denied|authentication fail|invalid (api )?key|(^|[^[0-9])40[13]([^]0-9]|$)'
unit_args=()
for unit in "${changed[@]}"; do
  unit_args+=(-u "$unit")
done
journal_err=$(mktemp)
{
  journalctl -q --no-pager -o with-unit --since "@$since" -p warning
  # Services log most errors on stdout at info level, so read every priority for the units that changed
  [[ ${#unit_args[@]} -gt 0 ]] && journalctl -q --no-pager -o with-unit --since "@$since" "${unit_args[@]}"
} 2>"$journal_err" | grep -iE "$pattern" | awk '!seen[$0]++' |
  awk '
    # The unit or identifier is the first field after the host that ends with a colon
    { unit = ""; for (i = 5; i <= NF; i++) if ($i ~ /:$/) { unit = $i; break } sub(/(\[[0-9]+\])?:$/, "", unit) }
    # Access logs and rejected ssh logins are routine, while caddy errors still show
    unit ~ /^sshd/ || /"logger":"http\.log\.access/ { next }
    { count[unit]++; total++ }
    count[unit] <= 5 && shown < 50 { print; shown++ }
    END { if (total == 0) print "none"; else if (total > shown) print "... " total - shown " more lines not shown" }
  '
if [[ -s $journal_err ]]; then
  echo "journalctl said:"
  cat "$journal_err"
fi
rm -f "$journal_err"

# Auth errors are listed but not counted, since a few routine ones follow most switches
exit "$problems"

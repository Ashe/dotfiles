# Reads a Nix (-v lang=nix) or shell file and prints "FAIL|warn<TAB>line<TAB>reason" for comment lines in -v added that break the comment rule, for .agents/check
# Lines inside Nix '' strings and shell heredocs are another file's text, such as a config or a script, so they only ever warn
function excerpt(s) {
  return length(s) > 60 ? substr(s, 1, 60) "…" : s
}

function problem(level, n, reason, s) {
  print level "\t" n "\t" reason ": " excerpt(s)
}

function flush() {
  if (run >= 2 && runadded) problem("warn", runstart, "comment runs over " run " lines", runfirst)
  run = 0
  runadded = 0
}

# Toggles instr at each '' that opens or closes a Nix string, ignoring '' inside "..." and after a # outside strings
function scan_nix(s,    i, c, quoted, len) {
  quoted = 0
  len = length(s)
  for (i = 1; i <= len; i++) {
    c = substr(s, i, 1)
    if (instr) {
      if (substr(s, i, 2) == "''") {
        c = substr(s, i + 2, 1)
        if (c == "'" || c == "$" || c == "\\") {
          i += 2
        } else {
          instr = 0
          i++
        }
      }
    } else if (quoted) {
      if (c == "\\") i++
      else if (c == "\"") quoted = 0
    } else if (c == "\"") {
      quoted = 1
    } else if (c == "#") {
      return
    } else if (substr(s, i, 2) == "''") {
      instr = 1
      i++
    }
  }
}

BEGIN {
  count = split(added, list, " ")
  for (i = 1; i <= count; i++) isadded[list[i]] = 1
}

{
  line = $0
  sub(/\r$/, "", line)
  stripped = line
  sub(/^[ \t]+/, "", stripped)
  embedded = (lang == "nix" && instr) || heredoc != ""
  iscomment = substr(stripped, 1, 1) == "#"

  if (heredoc != "") {
    if (stripped == heredoc) heredoc = ""
  } else if (lang == "nix") {
    if (instr || !iscomment) scan_nix(line)
  } else if (!iscomment && line !~ /\(\(/ \
    && match(line, /(^|[^<])<<-?[ \t]*['"\\]?[A-Za-z_][A-Za-z0-9_]*['"]?([ \t;)|&>]|$)/)) {
    # An arithmetic shift such as $((1 << n)) would open a heredoc nothing closes
    heredoc = substr(line, RSTART, RLENGTH)
    sub(/^[^<]*<<-?[ \t]*['"\\]?/, "", heredoc)
    sub(/['"]?[ \t;)|&>]*$/, "", heredoc)
  }

  if (!iscomment) {
    flush()
    next
  }
  body = stripped
  sub(/^#+[ \t]*/, "", body)
  sub(/[ \t]+$/, "", body)
  # Shebangs, linter directives and bare # aren't prose, and markers may sit inside a comment block
  if (substr(stripped, 1, 2) == "#!" || body == "" || body ~ /^shellcheck /) next
  marker = body ~ /^Waiting:/
  if (!marker) {
    if (run == 0) {
      runstart = NR
      runfirst = stripped
    }
    run++
    if (NR in isadded) runadded = 1
  }
  if (!(NR in isadded)) next
  if (body ~ /(^|[^.])\.$/) problem(embedded ? "warn" : "FAIL", NR, "ends in a full stop", stripped)
  if (!marker && index(body, ";")) problem("warn", NR, "has a semicolon", stripped)
}

END {
  flush()
}

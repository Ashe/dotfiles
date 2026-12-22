# Reads a Markdown file and prints "FAIL<TAB>line<TAB>reason" for each wrapped paragraph or list item that touches a line in -v added, for .agents/check
function excerpt(s) {
  sub(/^[ \t]+/, "", s)
  return length(s) > 60 ? substr(s, 1, 60) "…" : s
}

function classify(s) {
  if (s ~ /^[ \t]*$/) return "blank"
  if (s ~ /^ ? ? ?#+([ \t]|$)/) return "heading"
  if (s ~ /^[ \t]*\|/) return "table"
  if (s ~ /^[ \t]*</) return "html"
  if (s ~ /^[ \t]*[-=_*]([ \t]*[-=_*])([ \t]*[-=_*])+[ \t]*$/) return "rule"
  if (s ~ /^ ? ? ?\[[^]]+\]:/) return "linkdef"
  if (s ~ /^[ \t]*([-*+]|[0-9]+[.)])([ \t]|$)/) return "item"
  if (s ~ /^[ \t]*>/) return "quote"
  if ((prev == "blank" || prev == "code") && s ~ /^(    |\t)/) return "code"
  return "text"
}

BEGIN {
  count = split(added, list, " ")
  for (i = 1; i <= count; i++) isadded[list[i]] = 1
  prev = "blank"
}

{
  line = $0
  sub(/\r$/, "", line)
  stripped = line
  sub(/^[ \t]+/, "", stripped)
}

NR == 1 && line == "---" {
  front = 1
  next
}

front {
  if (line == "---" || line == "...") front = 0
  next
}

fence {
  if (substr(stripped, 1, 3) == fence) {
    fence = ""
    prev = "blank"
  }
  next
}

substr(stripped, 1, 3) == "```" || substr(stripped, 1, 3) == "~~~" {
  fence = substr(stripped, 1, 3)
  next
}

comment {
  if (index(line, "-->")) comment = 0
  prev = "blank"
  next
}

{
  type = classify(line)
  if (type == "html" && stripped ~ /^<!--/ && !index(line, "-->")) comment = 1
  # Two trailing spaces, a backslash or <br> end a line on purpose
  if (type == "text" && (prev == "text" || prev == "item") && (NR in isadded || (NR - 1) in isadded) \
    && prevline !~ /(  |\\|<br ?\/?>)$/) {
    print "FAIL\t" NR "\tcontinues the " (prev == "item" ? "list item" : "paragraph") " above: " excerpt(line)
  }
  # Later lines of a wrapped list item stay part of it
  if (type == "text" && prev == "item") type = "item"
  prev = type
  prevline = line
}

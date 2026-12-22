# Reads a jj diff --git --context 0 and prints "path<TAB>line" for each added line, for .agents/check
# Moving or re-indenting a block shows its old lines as added, so a line whose trimmed text the diff also removes isn't new
function trim(s) {
  sub(/^[ \t]+/, "", s)
  sub(/[ \t\r]+$/, "", s)
  return s
}

# Counting each hunk down keeps a removed line that starts with "-- " from reading as a file header
old > 0 || new > 0 {
  tag = substr($0, 1, 1)
  text = trim(substr($0, 2))
  if (tag == "-") {
    old--
    removed[text] = 1
  } else if (tag == "+") {
    if (path != "") {
      count++
      paths[count] = path
      lines[count] = line
      texts[count] = text
    }
    line++
    new--
  } else if (tag == " ") {
    old--
    new--
    line++
  }
  next
}

/^\+\+\+ / {
  path = substr($0, 5)
  if (path == "/dev/null") {
    path = ""
  } else if (substr(path, 1, 2) == "b/") {
    path = substr(path, 3)
  } else {
    # git quotes paths with unusual characters, which only a full unquoting would read right
    print "skipping quoted path " path > "/dev/stderr"
    path = ""
  }
  next
}

/^@@ / {
  split($2, o, ",")
  split($3, n, ",")
  old = (2 in o) ? o[2] + 0 : 1
  new = (2 in n) ? n[2] + 0 : 1
  line = substr(n[1], 2) + 0
  next
}

END {
  for (i = 1; i <= count; i++) {
    if (texts[i] == "" || !(texts[i] in removed)) print paths[i] "\t" lines[i]
  }
}

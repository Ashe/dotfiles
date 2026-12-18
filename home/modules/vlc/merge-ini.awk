# Sets the SPEC file's tab separated section, key and value lines in FILE and keeps every other line as VLC wrote it

BEGIN { FS = "\t" }

FILENAME == ARGV[1] {
  if (!($1 in known)) { order[++sectionCount] = $1; known[$1] = 1 }
  wanted++
  section[wanted] = $1
  key[wanted] = $2
  value[wanted] = $3
  next
}

function sectionName(line,  name) {
  name = line
  sub(/^\[/, "", name)
  sub(/\].*$/, "", name)
  return name
}

function flush(name,  i) {
  for (i = 1; i <= wanted; i++)
    if (section[i] == name && !(i in written)) {
      print key[i] "=" value[i]
      written[i] = 1
    }
  present[name] = 1
}

/^\[/ {
  if (inSection) flush(current)
  current = sectionName($0)
  inSection = 1
  print
  next
}

inSection {
  for (i = 1; i <= wanted; i++)
    if (section[i] == current && index($0, key[i] "=") == 1) {
      if (!(i in written)) {
        print key[i] "=" value[i]
        written[i] = 1
      }
      next
    }
}

{ print }

END {
  if (inSection) flush(current)
  for (j = 1; j <= sectionCount; j++)
    if (!(order[j] in present)) {
      print ""
      print "[" order[j] "]"
      flush(order[j])
    }
}

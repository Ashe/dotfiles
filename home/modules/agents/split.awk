# Split a shell command into one simple command per line with words separated by \x1f, skipping heredoc bodies since they are data
BEGIN {
  RS = "^$"
  SEP = sprintf("%c", 31)
}

# Quoted newlines become spaces so a word never splits the command it belongs to
function flush() {
  gsub(/\n/, " ", word)
  if (word != "" || quoted) printf "%s%s", word, SEP
  word = ""
  quoted = 0
}

# A backslash keeps the next character, or joins the lines when it ends one
function escape() {
  if (ch[i + 1] == "\n") i++
  else word = word ch[++i]
}

# Skip a heredoc body that starts at index i, returning the last index it covers, or i - 1 without a closing line
function skip_heredoc(i,    j, line, first) {
  first = i
  while (i <= n) {
    j = i
    while (j <= n && ch[j] != "\n") j++
    line = substr(input, i, j - i)
    sub(/^\t+/, "", line)
    if (line == delim) return j
    i = j + 1
  }
  return first - 1
}

{
  input = $0
  n = split(input, ch, "")
  word = ""
  quoted = 0
  quote = ""
  delim = ""
  for (i = 1; i <= n; i++) {
    c = ch[i]
    if (quote != "") {
      if (c == quote) quote = ""
      else if (quote == "\"" && c == "\\") escape()
      else word = word c
      continue
    }
    if (c == "'" || c == "\"") {
      quote = c
      quoted = 1
    } else if (c == "\\") escape()
    else if (c == " " || c == "\t") flush()
    else if (index(";&|()`\n", c)) {
      flush()
      printf "\n"
      if (c == "\n" && delim != "") {
        i = skip_heredoc(i + 1)
        delim = ""
      }
    } else if (c == "<" && ch[i + 1] == "<" && ch[i + 2] == "<") {
      word = word "<<<"
      i += 2
    } else if (c == "<" && ch[i + 1] == "<") {
      flush()
      i += 2
      if (ch[i] == "-") i++
      while (ch[i] == " " || ch[i] == "\t") i++
      delim = ""
      while (i <= n && !index(" \t\n;&|()<>", ch[i])) {
        if (!index("'\"\\", ch[i])) delim = delim ch[i]
        i++
      }
      i--
    } else word = word c
  }
  flush()
  printf "\n"
}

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

# Return the index of the quote closing an ANSI-C string whose body starts at i, where a backslash keeps the next character
function skip_ansi(i) {
  for (; i <= n; i++) {
    if (ch[i] == "\\") i++
    else if (ch[i] == "'") return i
  }
  return n
}

# Return the index of the backtick closing a substitution whose body starts at i
function skip_backtick(i) {
  for (; i <= n; i++) {
    if (ch[i] == "\\") i++
    else if (ch[i] == "`") return i
  }
  return n
}

# Return the index of the double quote closing a string whose body starts at i
function skip_double(i) {
  for (; i <= n; i++) {
    if (ch[i] == "\\") i++
    else if (ch[i] == "\"") return i
    else if (ch[i] == "$" && ch[i + 1] == "(") i = skip_subst(i + 2)
    else if (ch[i] == "`") i = skip_backtick(i + 1)
  }
  return n
}

# Return the index of the paren closing a $( substitution whose body starts at i, so quotes inside it can't end the string around it
function skip_subst(i,    depth) {
  depth = 1
  for (; i <= n; i++) {
    if (ch[i] == "\\") i++
    else if (ch[i] == "'") {
      i++
      while (i <= n && ch[i] != "'") i++
    } else if (ch[i] == "$" && ch[i + 1] == "'") i = skip_ansi(i + 2)
    else if (ch[i] == "\"") i = skip_double(i + 1)
    else if (ch[i] == "`") i = skip_backtick(i + 1)
    else if (ch[i] == "(") depth++
    else if (ch[i] == ")" && --depth == 0) return i
  }
  return n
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
    if (quote == "$") {
      if (c == "'") quote = ""
      else if (c == "\\") escape()
      else word = word c
      continue
    }
    if (quote != "") {
      if (c == quote) quote = ""
      else if (quote == "\"" && c == "\\") escape()
      else if (quote == "\"" && (c == "`" || (c == "$" && ch[i + 1] == "("))) {
        j = c == "`" ? skip_backtick(i + 1) : skip_subst(i + 2)
        word = word substr(input, i, j - i + 1)
        i = j
      } else word = word c
      continue
    }
    if (c == "#" && word == "" && !quoted) {
      while (i < n && ch[i + 1] != "\n") i++
    } else if (c == "$" && ch[i + 1] == "'") {
      quote = "$"
      quoted = 1
      i++
    } else if (c == "'" || c == "\"") {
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

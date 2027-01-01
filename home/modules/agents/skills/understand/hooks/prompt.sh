#!/usr/bin/env bash
set -euo pipefail

# Typing a skill explicitly already chooses how to start
prompt=$(cat)
typed='^[[:space:]]*(/[A-Za-z0-9:_-]+|\$[a-z0-9:_-]+)([[:space:]]|$)'
[[ ! $prompt =~ $typed ]] || exit 0
echo "[understand hook] If this message asks for a change and the problem is not agreed yet, follow the understand skill before you plan or edit. Skip it for questions and for follow-ups to something already agreed."

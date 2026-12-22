---
name: typed-secrets
description: Use a password, token, PIN or other secret that only the user can type without it ever showing up - ask through the harness's secret prompt, read it only inside the command that uses it, and delete it there. Use whenever a command needs a secret from the user, such as sudo or a login.
---

# typed-secrets

Some commands need a secret only the user has, such as a sudo password, a token or a pairing code. The secret must never show up in the conversation, a log, a command line or a file that outlives the command that uses it.

## Ask

- Ask through your harness's secret prompt, never in chat. In T3 Code that's `request_secret`, with `delivery: "file"` when a shell command needs it. It saves the secret to a file and never deletes it.
- Check first whether you need it at all: `sudo -n <cmd>` says whether sudo needs a password.

## Use

- Read the file only inside the command that uses it, and delete it in that same command, even when the command fails: `trap 'rm -f "$file"' EXIT` at the start, or `rm -f` after it whatever the exit code.
- Pass it on stdin or as a file, never as an argument or an environment variable on the command line, which other processes and logs can see. sudo reads it as `sudo -S -p '' <cmd> < "$file"`, so give the command's own input as a file argument.
- Never print a secret, echo it, put it in a commit, a pull request, a log or chat, or copy it anywhere except a temporary file under `$XDG_RUNTIME_DIR`, which stays in memory, that the same command also deletes.
- When a repo's script takes the secret as a file, such as `--password-file`, pass the file and let the script delete it.
- If the command failed because the secret was wrong, ask again rather than retrying with the old file.

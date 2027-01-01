---
name: switch
description: Switch this machine to the dotfiles' current configuration (nh os switch and nh home switch), and optionally home servers such as lab over ssh. Use when the user runs this skill, asks to switch in words, or a skill they ran hands over to it. Never use it on your own initiative, since it changes live machines.
---

# switch

Follow this whenever the user asks to switch, by running this skill or in words, or when a skill they ran hands over to it. That counts as the user asking to switch the machines they named, or this machine when they named none, as `AGENTS.md` allows. If your harness won't invoke this skill for you, read this file and follow it. Only one switch runs at a time.

Scripts live in `.agents/lib/` of the checkout you started in. Call that `$LIB`. The repo to switch from (`$REPO`) is the workspace a caller handed over, otherwise the one the dev section below picks. Pass it with `-C`. Shell variables and `cd` may not carry over between your commands, so substitute literal paths for `$LIB`, `$REPO`, `$WS` and the like.

## Targets

By default, this machine's outputs: `$LIB/outputs.sh -C "$REPO" --local`, which gives the NixOS config named after the host plus the home config `$USER@<host>`. Add a remote host (one that `$LIB/remote.sh list` names, lab today) only when asked, and only if `$LIB/remote.sh <host> probe` succeeds. When the user names only remote hosts, leave this machine out, but still run step 1 of This machine first, since it fetches and asks when `@` has changes that won't be deployed. `suzuka`, the VPS, is a target only when asked, and goes by its [own section](#suzuka). No other machine is a target.

## Passwords

`nh os switch` needs sudo. Ask for the password right before each system switch, separately for each machine. Never print it or put it in chat.

- If `sudo -n true` works, no password is needed.
- If your harness can save a secret the user types to a file without showing it (T3 Code: `request_secret` with `delivery: "file"`), ask for it that way and pass the file with `--password-file`. The scripts delete that file whether they succeed or fail.
- Always end a command that takes `--password-file` with `; rm -f -- <file>`, so the secret goes even if the script never starts.
- `remote.sh <host> switch` always needs `--password-file`, since remote hosts have no passwordless sudo.
- Other privileged steps on a remote host go into one script per batch, run with `$LIB/remote.sh <host> run --password-file <file> <script> [args]`, so each batch asks once. Write the script outside the repo (your scratchpad or a `mktemp` file) so jj never snapshots it, and delete it afterwards. It runs as root with no stdin under `set -euo pipefail`, and its text and args show in the host's process list and sudo log, so never put a secret in either. Only put changes in it that the user asked for, and keep everything else read-only. In-terminal fallback: the whole batch in one `ssh -F /dev/null -p <port> -t <user@address> 'sudo bash -c "<commands>"'`, with the address and port from `remote.sh list`, so the user types the password once.
- Never keep a copy of the password to save a prompt: it's gone after the command that used it, so a later batch asks again.
- Always also offer "I'll run it in my terminal": then give the exact command (below) and wait for the user to say it's done.

## This machine

1. In `$REPO`, run `jj st`, then `jj git fetch --remote origin` so a pull request that already merged counts. If the fetch fails (a broken network is a common reason to switch), say so and go on with what jj last saw. Then settle `$REPO` as the dev section below says. If `@` has changes, or `@-` is on neither origin's `main` nor `dev` (`jj log -r '@- & (::main@origin | ::dev)'` is empty, without `dev` when there's none), say what would be switched and ask before going on. When `$REPO` isn't the main checkout and this machine is a target, also list the main checkout's unpushed changes that `$REPO` lacks: run `jj -R ~/.dotfiles st` so its latest edits count, then `jj -R "$REPO" log -r '::default@ ~ ::@ ~ ::main@origin ~ empty()'` (`default` is the main checkout's workspace). The running system may have them, so if there are any, ask whether to switch anyway, which drops them from this machine until a later switch includes them, or stop. Skip that question when a caller already asked it, unless the list has grown since.
2. Build first, with no sudo: `$LIB/verify.sh -C "$REPO" --build <names>`, naming only the outputs that will switch (the host, the home config or both, comma-separated). It waits for any other build by itself, so never wrap it in `flock`. It can be long, so run it in the background if your harness kills long commands. Show the package diff from the `<name>.build.log` files in the run dir its `result:` line names. If either build fails, stop before switching anything, so a broken home config never leaves the system switched.
3. Switch the system: `$LIB/switch.sh -C "$REPO" os -H <host> --password-file <file>`. In-terminal fallback: `nh os switch <REPO> -H <host>`.
4. Switch the home config: `$LIB/switch.sh -C "$REPO" home -c <user@host>` (no sudo).

## dev

`dev` holds finished work that isn't on `main` yet, as `docs/agent-workspaces.md` describes, and it's what this machine switches to unless the user named something else.

- When work on it has merged since, bring it up to date first, as that doc says.
- `$REPO` is your own workspace or the current checkout when its `@` is empty and its `@-` is `dev`, otherwise one from `$LIB/workspace.sh new switch --base dev`, removed once switching is done or stopped. With no `dev`, it's the same with `main@origin` and no `--base`.
- Finished work of this conversation that isn't on `dev` goes there first. Unfinished work is switched to only when the user asks for it.
- Say which changes `dev` adds to `main`, so the user knows what they're trying. After the switch, a problem is fixed on `dev` and switched again.

## Remote hosts

1. Remote hosts check out origin's `main` and nothing else, so the commit (`$REPO`'s `@-`, or the one a caller handed over) has to be exactly `main@origin`. Run `jj git fetch --remote origin` first, and stop the remote part if it fails. If the commit is `main@origin`, go on without asking. Otherwise show what the host would miss (`jj log -r 'main@origin..<commit>'`, work that reaches it only once it's on origin's `main`, and has no pull request unless the user asked for one) and what it would get that the commit lacks (`jj log -r '<commit>..main@origin'`), then ask whether to deploy `main@origin` instead or skip the host. Use its id from then on. Never push or move `main` to make them match.
2. `$LIB/remote.sh <host> sync <commit id>`. It stops without changing anything, with exit 3, if the host's `@` has uncommitted work. Report that to the user and leave it. Exit 4 means the host didn't end up on the commit after fetching.
3. `$LIB/remote.sh <host> build`: builds on the host with no sudo. It can be long, so run it in the background and poll. If a caller handed over unsettled risks for the host, show them with the build result and ask whether to switch now or later. Later leaves the host built but not switched.
4. `$LIB/remote.sh <host> switch --password-file <file>`. The switch runs detached on the host and this follows its log, so a dropped connection doesn't stop it. If it exits 2 or 3 without a `dotfiles-switch-exit:` line, the switch may have started: read `$LIB/remote.sh <host> log latest` (or the path its `result:` line names) and never start another switch until that log shows a `dotfiles-switch-exit:` line. In-terminal fallback: `ssh -F /dev/null -p <port> -t <user@address> 'cd <checkout> && nh os switch . -H <host>'`, with all four from `remote.sh list`.
5. **Health:** once the switch has finished, whatever its exit code, run `$LIB/remote.sh <host> health`. It compares with the system that switch replaced, which it finds from the switch's log, or with the previous generation after the in-terminal fallback. If the connection dropped, first wait until `$LIB/remote.sh <host> log latest` shows a `dotfiles-switch-exit:` line. Then run `$LIB/remote.sh -C "$REPO" <host> tls`. Neither needs a password. Health lists failed units, oneshots whose unit file changed but that haven't run since the switch (switch-to-configuration doesn't re-run them, so timer-driven ones stay on the old config until the timer fires), and auth errors in the journal, and exits 1 when it lists a failed unit or stale oneshot. tls checks every site under the host's `server.domain` that origin's `main` defines against its caddy CA, from this machine, and is skipped for a host with no CA.
6. **Stale oneshots:** if health lists any, say which look like real config changes (a rebuilt path that isn't a package, such as a config file or the unit's own script) and which look like package churn. Ask whether to start the ones that matter, one option per unit, at most four, never one "start all", and let the user name others. Start the chosen ones with one `remote.sh <host> run` script that runs `systemctl start <units>`.

## suzuka

`suzuka` is a small VPS that forwards public web traffic to lab. It keeps no checkout and can't reach the Forgejo, so it's built here and copied over as root, and `remote.sh` leaves it out. It needs no password, and it can run `dev`, since nothing is fetched on it.

1. Settle `$REPO` as This machine's step 1 does, then build with `$LIB/verify.sh -C "$REPO" --build suzuka`. Its address (`<ip>`) is the one in lab's `edge-tunnel.endpoint`.
2. `NIX_SSHOPTS="-F /dev/null" nixos-rebuild switch --flake "$REPO#suzuka" --target-host root@<ip>`.
3. Check it with `ssh -F /dev/null root@<ip> 'systemctl --failed; wg show wg-edge latest-handshakes'`, where the handshake should be under 3 minutes old, and check that a public site loads. A new kernel needs a reboot, which takes the public sites down for about a minute, so ask first.

Its accounts have no passwords, so when ssh stops working the way back in is an older system from the boot menu on the provider's console.

## When something fails

Keep the target, the failing command, the change id, `$REPO` and the last 60 or so log lines. Take a short read-only look: did it fail at eval, build or activation? For activation, check `systemctl --failed` and `journalctl -u <unit> -n 50` (over ssh for a remote host). Explain what you found, then ask with buttons whether to run fix: if yes, read `.agents/skills/fix/SKILL.md` and follow it with that context. Don't retry a failed switch blindly. If fix made no change, stop and report. Once it hands back a fix, go back to step 1 of This machine with the workspace holding the fix as `$REPO`, which asks before switching a change that isn't on origin's `main`. If fix made that workspace, remove it once switching is done or stopped. For a remote host, the fix reaches it only once it's on origin's `main`, so ask whether to open a pull request for it, and go back to step 1 of Remote hosts once it has merged.

## Report

When an orchestrator briefed you, end with the one line its brief gives, which for a switch is usually `<ticket> | <machine> switched or not switched | <commit or generation> | blocker: <none, or one line>`.

Say what switched on which machine, the new generation (`nh os info` or the switch output), any failed units, each remote host's health and tls results and what was done about them, and anything that still needs the user, such as a reboot for a new kernel. If this machine now runs `dev` and the main checkout's `::@` lacks it, say that a later switch from `~/.dotfiles` drops it, and give the command from `docs/agent-workspaces.md` that brings it in.

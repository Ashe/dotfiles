# Sorting the AGENTS.md rules

Where each rule in [`AGENTS.md`](../AGENTS.md) should live, so that `AGENTS.md` keeps only judgment calls. This only records the decision: later tickets write the hooks, permission rules and skills, then trim `AGENTS.md` and delete this file.

- **Keep:** a judgment call an agent has to make itself, kept in `AGENTS.md` as one short line.
- **Hook:** mechanical, so the harness checks or does it on every tool call or at the end of a turn.
- **Permission:** a command or path that is always allowed or always refused. Hooks never ask for approval: the user's request or agreement in chat is the permission, and an approval button only trains clicking through prompts (decided 2026-12-21).
- **Skill:** a procedure, loaded when the work needs it. Dotfiles-only ones stay in `.agents/skills`. Personal ones, which work in any of Ashe's repos, go in the agents home module (`home/modules/agents/skills/<name>`), which installs them for every harness. Project-agnostic ones go in a separate repo later.
- **Remove:** a relic of the old workflow, or something a script or skill already enforces.
- **Move:** belongs in another file, and stays in `AGENTS.md` until that file holds it, so a trim never drops it first.
- **Stub:** a one-line reminder kept in `AGENTS.md` for harnesses without hooks.

Hooks and permission rules are per harness, so each one is written for every harness that runs here (Claude Code, opencode and whatever T3 Code runs). Where a harness has no hooks, a rule falls back to the skill or Keep line its row names, and a rule that is only a hook keeps a Stub, so no harness loses it.

## Layout

| Rule | Goes to | Notes |
| --- | --- | --- |
| Flake outputs (hosts, homes, modules, lib, packages) | Keep | Orientation an agent can't guess, trimmed to the outputs |
| Modules sit behind `<name>.enable`, every configuration imports all of them, a new module needs registering | Keep | Deciding where a change goes is judgment |
| Secrets: never decrypt, print, re-key or edit them, never run `nix run .#caddy-ca` | Permission | Done: the agents module's hook refuses `sops`, `caddy-ca`, edits under `secrets/` and `.sops.yaml`, and reading decrypted secrets or their keys, with no approval button |
| Secrets: ask the user to add one, guard every use with `config.secrets.available ? <key>` | Keep | Points at `docs/secrets.md` |
| Agent shells lack `python3`, `jq`, `openssl`, `shellcheck` and `dig`, run them with `nix run --inputs-from .` | Hook, Stub | On a `command not found` for one of them, reply with the `nix run` form. Stub: run them with `nix run --inputs-from . nixpkgs#<pkg>` |
| Scripts in `.agents/lib` use only standard system tools | Move | Goes to the script-editing rules in `.agents/lib/common.sh`, which only agents editing the scripts need. Stays in `AGENTS.md` until that header holds it |
| Scripts end with one `result:` line, exit codes, logs in `~/.cache/dotfiles-agents` | Skill | Dotfiles-only: the skills that run the scripts already say how to read them |
| Never wrap the scripts in `flock` | Remove | The scripts already refuse to run under a caller holding the build lock |

## Hard rules

| Rule | Goes to | Notes |
| --- | --- | --- |
| A skill the user runs counts as asking | Keep | Still needed for the rules that wait for the user to ask, such as switching and updating inputs |
| Test every change | Keep, Skill | Keep one line. `docs/testing.md` becomes a dotfiles-only testing skill |
| Plan review gate | Skill | Done: the personal plan-review skill in the agents home module. A clean-slate reviewer checks the plan and that it matches Ashe's preferences, nothing more |
| Conformance gate, review rounds, finding outcomes | Remove | Done: the review loop and `docs/reviewing.md` are gone. Mira reviews code on the pull request |
| Agents don't review code, Mira reviews every pull request | Keep | One line |
| Standing permission to start reviewer agents | Skill | Done: part of the plan-review skill |
| Change the repo only in your own jj workspace | Permission, Skill, Keep | Done: the personal workspace skill (agents home module), with `workspace.sh` and the rest of `docs/agent-workspaces.md` kept here. Keep the judgment of when the user means work in `~/.dotfiles` itself. Whether a hook should refuse edits under `~/.dotfiles/` itself waits on Ashe |
| Clean up workspaces and branches when the work is done | Hook, Skill | Done: the workspace and pull-request skills remove the workspace and forget bookmarks once the pull request merges, and the agents module's Stop hook tells the user about workspaces with no work of their own that sat idle for an hour and bookmarks other than `main` and `dev` (`agents.tidy`) |
| jj first, never `git commit`, `git add`, `git checkout`, `git stash`, `git worktree add` | Permission | Done: personal, so the agents module's hook refuses mutating git in jj repos and the workspace skill says to use jj. Dropped from `AGENTS.md` |
| Pass `-m` or `-u` so jj never opens an editor | Hook, Stub | Done: the agents module's hook refuses `jj describe`, `jj commit` and `jj split` without `-m`, `jj squash` without `-m` or `-u`, `jj split` without files, `-i`, `--editor`, `--tool`, `jj diffedit`, `jj resolve` and `jj config edit`. The workspace skill holds the stub |
| Snapshot with `jj st` before any `nix` or `nh` command | Hook, Stub | Done: the agents module's hook snapshots before `nix` and `nh`, and `AGENTS.md` only says to add new files before evaluating, building or switching |
| Hand back a few concise changes, one per logical piece | Keep | Splitting is judgment |
| Changes reach `main` only through pull requests, never push to `main`, merge, move bookmarks or use `--ignore-immutable` | Permission | Done: the agents module's hook refuses pushes to `main`, moving or deleting the `main` bookmark and `--ignore-immutable` in the dotfiles (`agents.protectedBranches`), with no approval button, and allows the agent's own branches and `refs/for/main` |
| Pull request recipe (`git push origin <change>:refs/for/main -o topic=…`) | Skill | Done: the personal pull-request skill, which iterates until Mira scores 5/5 and the pull request merges, then hands over to the workspace cleanup. `AGENTS.md` keeps the Forgejo facts |
| Where a skill says to push `main`, open a pull request instead | Remove | Relic of the old push flow. Fix full-update and the switch skill's remote hosts step instead |
| `jj git fetch` is always fine | Permission | Done: said in the workspace skill |
| Commit message format, Affected bullet, no attribution | Hook, Keep | A hook checks `<area>: <Verb> <thing>`, no full stop, `-` bullets and no `Co-Authored-By` or `Generated with`, and harness attribution settings are turned off. Keep choosing the area and when Affected applies |
| Never switch unasked | Keep, Skill | Done: no hook asks before a switch, since the user's request in chat is the permission, so the rule stays in `AGENTS.md`. The switch skill (dotfiles-only) holds the procedure and the `dev` branch that integrates ready pull requests |
| Secrets the user types: delete the file in the same command, never print or copy them | Skill | Done: the personal typed-secrets skill |
| Update `flake.lock` or add inputs only when asked | Keep, Skill | Done: no hook asks before `nix flake update`, `nix flake lock` or edits to `flake.lock` and inputs, for the same reason as switching. The update and full-update skills hold the procedure |
| Ask before patching or overriding a package | Keep | What counts as a patch or override is judgment |
| Comments you write | Keep, Hook | Keep "say why, or write none" and "leave existing comments alone". A hook flags added comments with a semicolon or trailing full stop |
| Waiting markers | Keep, Skill | Keep when to add one. The format already lives in upstream-patrol |
| Format touched Nix files with nixfmt, unless they were unformatted before | Hook, Stub | Done: the agents module formats `.nix` files on edit in Claude Code, opencode and Codex, and `AGENTS.md` asks agents to format before opening a pull request |
| No hard-wrapped Markdown | Hook, Stub | Warn on consecutive prose lines in an edited `.md` file, never block. Stub: one line per paragraph or list item |
| Reproduce a broken eval, build or switch first | Skill | The fix skill already starts by reproducing |

## Follow-ups this implies

- Done: `docs/agent-workspaces.md` became the personal workspace skill, keeping only what's specific to this repo, and the agent removes its own workspace once its pull request merges.
- Fix full-update and the switch skill, which still push `main`, and teach the switch skill about `dev`.
- Add the standard-tools rule to `common.sh`'s header, and only then drop it from `AGENTS.md`.

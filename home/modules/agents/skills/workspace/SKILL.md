---
name: workspace
description: Work in your own jj workspace in Ashe's repos - make one before you change anything in a checkout others use, work in it with jj, and remove it yourself once its pull request merges so only main (and dev) stay behind. Use before your first edit or new change in a jj repo, and when your work has landed.
---

# workspace

Ashe's repos use jj, and several agents may work in one at the same time. Each agent changes files only in its own jj workspace, so nobody's edits or changes get mixed into anyone else's. The repo's `AGENTS.md` names its helper script and anything else specific to it.

## jj

- Use jj for status, diffs, history and commits. Read-only git is fine where jj can't do the job, but never `git commit`, `git add`, `git checkout`, `git stash` or `git worktree add`. jj snapshots the working copy itself, so there's nothing to add or stash.
- Pass `-m` to `jj describe`, `jj commit` and `jj split` (with the files to split), and `-m` or `-u` to `jj squash`, and never `-i`, `--editor` or `--tool`, so jj never opens an editor that hangs your shell. The agents module's hooks refuse these where a harness runs them.
- `jj git fetch` is always fine: it only updates the remote's bookmarks and the local ones that track them.
- Flakes only see files git tracks, and a new file only gets there when jj snapshots the working copy, so run `jj st` before `nix` or `nh`. The hooks do this where a harness runs them.

## Make one

- Make your workspace before you change a file or create or rewrite a change, never a harness worktree. Work that only reads, such as questions, reviews and builds of what's already there, needs none.
- An empty `@`, a quiet `jj op log` or no other running threads only show that nobody was there a moment ago, so never skip this because you seem to be alone. The one exception is when Ashe asks you to work in the main checkout itself.
- Use the repo's helper when its `AGENTS.md` names one. Otherwise run `jj workspace add --name <topic> -r <base> ../<repo>-<topic>` from the main checkout, where `<topic>` is short kebab-case, adding `--colocate` when the repo is colocated with git, which Nix needs to read a workspace as a git flake.
- Base it on what the work builds on, never on the main checkout's `@`, which Ashe may still be editing. Everything under your first change belongs to someone else, so never squash into, describe, abandon or rebase it: describe your own `@` and `jj new` on top.
- If you start other agents in workspaces of their own, tell each one who created its workspace (in T3 Code, your thread id). Agents running in a workspace never create more: they ask their creator.

## Work in it

- Edit files by the workspace's path, run commands in it with `cd "$WS" && …` in the same command or `jj -R "$WS" …`, and keep your own working directory where it was.
- Never touch changes another session made unless Ashe asks.
- If jj says the workspace is stale, run `jj workspace update-stale` there, which keeps edits it couldn't snapshot in a divergent copy of `@`, so check they're still in `@`.

## Remove it

- Remove your workspace once its pull request merges, as the pull-request skill's last step: `jj git fetch`, check its work has landed, then remove it with the repo's helper, or with `jj workspace forget <name>`, deleting its folder and `git worktree prune` in the main checkout.
- A merge commit or fast-forward puts your changes in `::trunk()`, but a squash or rebase merge lands new commits instead, so then only your work's content on trunk shows it landed. `agents-landed`, run in your workspace, checks both and exits 0 once all of it has landed, or names the work that hasn't. Changes a squash or rebase merge left behind stay in `jj log` after the workspace goes, so abandon them once they've landed, unless the repo's helper does it for you.
- Without a pull request, such as work handed back for Ashe to bring in, remove it once its work is described, just before your final message, unless Ashe still has to act in it, such as adding a secret.
- Forget every local bookmark you made with `jj bookmark forget <name>`, so `jj log` shows only `main`, and `dev` in repos that use one. The forge deletes the branch it merged.
- Never remove the workspace you're running in: your session dies with the folder and Ashe can't message you again. Ask your creator to remove it (in T3 Code, `t3_thread_send` to its thread) and end your turn with no further tool calls. If your creator is gone, any agent in the main checkout can remove it.
- The agents module's Stop hook tells Ashe about workspaces that have sat idle for an hour with no work of their own or with work that has landed, and about bookmarks other than `main` and `dev`, saying which ones' work has landed.

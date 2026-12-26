---
name: jj
description: Work safely in a jj (Jujutsu) repo - commands that never hang on an editor, never fight jj's working copy and never rewrite others' changes, and how to tell that work landed after a squash or rebase merge. Use whenever the repo you're in has a .jj folder.
---

# jj

How to work in a jj repo without hanging your shell, fighting the working copy or losing someone else's work. The repo's guide comes first where it says more.

- When the repo has no helper for isolated copies, make one with `jj workspace add` next to the main checkout, and remove it with `jj workspace forget` and by deleting its folder.
- Use jj for status, diffs, history and commits. Read-only git is fine where jj can't do the job, but never `git commit`, `git add`, `git checkout`, `git stash` or `git worktree add`. jj snapshots the working copy itself, so there's nothing to add or stash.
- Pass `-m` to `jj describe`, `jj commit` and `jj split` (with the files to split), and `-m` or `-u` to `jj squash`, and never `-i`, `--editor` or `--tool`, so jj never opens an editor that hangs your shell. The agents module's hooks refuse these where a harness runs them.
- `jj git fetch` is always fine: it only updates the remote's bookmarks and the local ones that track them. Never move a protected bookmark or use `--ignore-immutable` unless asked.
- Describe your own `@` and `jj new` on top, and never squash into, describe, abandon or rebase the changes under your first one.
- If jj says the workspace is stale, run `jj workspace update-stale` there, which keeps edits it couldn't snapshot in a divergent copy of `@`, so check they're still in `@`.
- A merge commit or fast-forward puts your changes in `::trunk()`, but a squash or rebase merge lands new commits instead, so then only your work's content on trunk shows it landed. `agents-landed`, run in your workspace, checks both and exits 0 once all of it has landed, or names the work that hasn't. By default it only sees the changes under `@`, so once `@` has moved off the merged work, pass it that work's revset, or it exits 0 having checked nothing.
- Changes a squash or rebase merge left behind stay in `jj log` until they're abandoned, even after their bookmark and workspace are gone. A repo's helper for removing workspaces can miss them for the same reason, so look at `jj log` afterwards.
- Forget every local bookmark you made with `jj bookmark forget <name>`, so `jj log` shows only `main`, and `dev` in repos that use one.

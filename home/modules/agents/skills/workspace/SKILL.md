---
name: workspace
description: Keep your edits apart from every other session's in the user's repos - set up your own isolated copy the way the repo and its sessions already do before your first edit or new change, work only there, and remove it once your work has landed. Use before you first change files in a repo, and when your work has merged.
---

# workspace

The outcome: your edits and changes never mix with another session's. Several agents often run in one repo at once, and an edit in a shared checkout can mix with, or destroy, someone else's work. The user's words in the conversation come first, then the repo's guide (its `CONTRIBUTING.md`, `AGENTS.md` or similar), then these defaults.

## Make one

- Before you change a file or create or rewrite a change, set up your own isolated copy of the repo. Work that only reads, such as questions, reviews and builds of what's already there, needs none.
- Use whatever the repo's guide says. Otherwise use what the sessions already in the repo use. When neither is clear and other sessions may be active, ask the user.
- A quiet history or no other running threads only shows that nobody was there a moment ago, so never skip this because you seem to be alone. The one exception is when you're asked to work in the main checkout itself.
- Base it on what the work builds on, never on the main checkout's uncommitted state, which the user may still be editing. Work under your first change belongs to someone else, so never rewrite it: build your own changes on top.
- If you start other agents in workspaces of their own, tell each one who created its workspace (in T3 Code, your thread id). Agents running in a workspace never create more: they ask their creator.

## Work in it

- Edit files by the workspace's path, run commands in it with `cd "$WS" && …` in the same command or the tool's own repo flag, and keep your own working directory where it was.
- Never touch changes another session made unless asked.

## Remove it

- Remove your workspace once its pull request merges, as the pull-request skill's last step, after checking its work has landed, using the repo's helper when its guide names one.
- Without a pull request, such as work handed back for the user to bring in, remove it once its work is described, just before your final message, unless the user still has to act in it, such as adding a secret.
- Delete or forget every local branch or bookmark you made, so only the repo's long-lived ones stay. The forge deletes the branch it merged.
- Never remove the workspace you're running in: your session dies with the folder and the user can't message you again. Ask your creator to remove it (in T3 Code, `t3_thread_send` to its thread) and end your turn with no further tool calls. If your creator is gone, any agent in the main checkout can remove it.

## In jj repos

Prefer jj where a repo has it, since the agents module is built around it.

- Use jj for status, diffs, history and commits. Read-only git is fine where jj can't do the job, but never `git commit`, `git add`, `git checkout`, `git stash` or `git worktree add`. jj snapshots the working copy itself, so there's nothing to add or stash.
- Pass `-m` to `jj describe`, `jj commit` and `jj split` (with the files to split), and `-m` or `-u` to `jj squash`, and never `-i`, `--editor` or `--tool`, so jj never opens an editor that hangs your shell. The agents module's hooks refuse these where a harness runs them.
- `jj git fetch` is always fine: it only updates the remote's bookmarks and the local ones that track them. Never move a protected bookmark or use `--ignore-immutable` unless asked.
- Describe your own `@` and `jj new` on top, and never squash into, describe, abandon or rebase the changes under your first one.
- If jj says the workspace is stale, run `jj workspace update-stale` there, which keeps edits it couldn't snapshot in a divergent copy of `@`, so check they're still in `@`.
- A merge commit or fast-forward puts your changes in `::trunk()`, but a squash or rebase merge lands new commits instead, so then only your work's content on trunk shows it landed. `agents-landed`, run in your workspace, checks both and exits 0 once all of it has landed, or names the work that hasn't. Changes a squash or rebase merge left behind stay in `jj log` after the workspace goes, so abandon them once they've landed, unless the repo's helper does it for you.
- Forget every local bookmark you made with `jj bookmark forget <name>`, so `jj log` shows only `main`, and `dev` in repos that use one.
- In repos the agents module lists in `agents.tidy.repos`, its Stop hook warns about workspaces that have sat idle for an hour with no work of their own or with work that has landed, and about bookmarks other than `main` and `dev`, in harnesses that show Stop warnings. Don't count on it to catch what you leave behind.

---
name: plan-review
description: Have a clean-slate reviewer check a plan before you act on it or show it to Ashe - gaps, wrong assumptions, simpler alternatives, how it will be tested, and whether it follows Ashe's preferences. Use for any non-trivial plan, in any repo. Skip it for small changes.
---

# plan-review

A reviewer with no context checks your plan before you start the work or show the plan to Ashe. It reviews the plan only, never code: code is reviewed on the pull request. This skill is standing permission to start the reviewer, except when you are a reviewer yourself.

## When

- Use it for a non-trivial plan: several files or steps, a new module, script or skill, a design choice, or anything that changes how a system behaves.
- Skip it for small changes, such as one option or a few lines in one file, and go straight to the work.
- Review once the plan is written and before you act on it. If Ashe changes the plan a lot afterwards, review the new one.

## The reviewer

- Start a new agent with your harness's subagent tool. Any model will do.
- It has no context: it never sees the conversation, Ashe's prompts or your reasoning, only the brief. Don't use a fork or anything else that inherits your context.
- It is read-only. It reads files and runs only commands that change nothing, such as searches, evaluations and format checks, and with jj it passes `--ignore-working-copy`, so run `jj st` yourself before you brief it. It never edits, builds, commits, pushes or starts agents.
- If it stops before its verdict, on a rate limit, crash or timeout, resume it with your harness's message tool. Start a new one only when it can't be resumed, and pass it nothing from the stopped one.

## The brief

- The task, as one neutral paragraph that doesn't argue for the plan.
- The plan, in full.
- The repo or workspace path and the files the plan touches or depends on.
- The repo's agent instructions to read, such as `AGENTS.md`, and any docs they point to that the plan relies on.
- Ashe's explicit decisions, as things not to flag, one line each with no reasoning.
- Ashe's preferences below, copied in, so the reviewer needs nothing but the brief.
- What it checks and what it returns, as below, and that it is read-only and starts no agents.

## What it checks

- **Gaps:** steps that are missing, cases the plan doesn't handle, and files, callers or docs it forgets to update.
- **Wrong assumptions** about the code, options, tools or systems involved. It checks them against the files rather than trusting the plan.
- **Simpler alternatives** that reach the same goal with less change.
- **Reach:** what else the change affects that the plan doesn't expect.
- **Testing:** how the plan will show the change works, and whether that covers everything the change reaches.
- **Ashe's preferences:** whether the plan follows the list below and the repo's agent instructions.

## Ashe's preferences

- Ask before adding or extending a patch or override on any package, wrappers included.
- Comments: one simple line with no semicolons and no trailing full stop, saying why rather than what. No comment beats one that restates the code. Leave existing comments alone.
- Use jj for status, diffs, history and commits. Read-only git is fine, but never `git commit`, `git add`, `git checkout`, `git stash` or `git worktree add`.
- No attribution anywhere: no `Co-Authored-By`, `Generated with` or similar lines in commits or pull requests.
- Work in your own workspace, never in Ashe's checkout, unless Ashe asks.
- Changes reach the main branch only through pull requests. Never push to it, merge or move protected bookmarks unless Ashe asks.
- Never switch, deploy or otherwise change a live machine unless Ashe asks. Building is fine.
- Update locks or add dependencies only when Ashe asks.
- Never read, print or edit secrets. Ask Ashe to add one.
- Test every change before handing it back, and reproduce a failure before fixing it.
- No hard-wrapped Markdown: one line per paragraph or list item.
- Keep to the task: no unrelated refactors or cleanups.
- Agent instructions live in `AGENTS.md` only, never `CLAUDE.md`, and stay agnostic to any one harness. No AI-authored docs in repos, such as committed plans or notes.

## What it returns

Findings, each with a severity (blocking, should-fix or nit), where it applies (a plan step or a `file:line`) and a concrete way the plan fails, then a verdict: approve or changes requested.

## After the review

- Update the plan for the findings that hold up. When you show Ashe the plan, mention any blocking or should-fix finding you set aside and why.
- Nits never block. Start another reviewer only when your fixes changed the plan a lot.
- If a finding needs a decision only Ashe can make, ask before you start.
- Nothing from the review is committed.

---
name: plan-review
description: Have a clean-slate reviewer check a plan before you act on it or show it to the user - whether it solves the original problem, gaps, wrong assumptions, simpler alternatives, how it will be tested, and whether it follows the repo's rules and the user's preferences. Use once you've written a non-trivial plan and before you act on it, in any repo. Skip it for small changes.
---

# plan-review

A reviewer with no context checks your plan before you start the work or show the plan to the user. It reviews the plan only, never code. This skill is standing permission to start the reviewer, except when you are a reviewer yourself. The user's words in the conversation come first, then the repo's guide (its `CONTRIBUTING.md`, `AGENTS.md` or similar), then these defaults.

## When

- Use it for a non-trivial plan: several files or steps, a new module, script or skill, a design choice, or anything that changes how a system behaves.
- Skip it for small changes, such as one option or a few lines in one file, and go straight to the work.
- Review once the plan is written and before you act on it. If the user changes the plan a lot afterwards, review the new one.

## The reviewer

- Start a new agent with your harness's subagent tool. Any model will do.
- It has no context: it never sees the conversation, the user's prompts or your reasoning, only the brief. Don't use a fork or anything else that inherits your context.
- It is read-only. It reads files and runs only commands that change nothing, such as searches, evaluations and format checks. In jj repos it passes `--ignore-working-copy`, so run `jj st` yourself before you brief it. It never edits, builds, commits, pushes or starts agents.
- If it stops before its verdict, on a rate limit, crash or timeout, resume it with your harness's message tool. Start a new one only when it can't be resumed, and pass it nothing from the stopped one.

## The brief

- The original problem or request, as one neutral paragraph that doesn't argue for the plan.
- The plan, in full.
- The repo or workspace path and the files the plan touches or depends on.
- The repo's guide and agent instructions to read, such as `AGENTS.md` and `CONTRIBUTING.md`, and any docs they point to that the plan relies on.
- The user's explicit decisions, as things not to flag, one line each with no reasoning.
- The user's preferences below, copied in, so the reviewer needs nothing but the brief.
- What it checks and what it returns, as below, and that it is read-only and starts no agents.

## What it checks

- **The problem:** it restates the original problem in its own words and checks that the plan solves that problem, not a neighbouring one.
- **Gaps:** steps that are missing, cases the plan doesn't handle, and files, callers or docs it forgets to update.
- **Wrong assumptions** about the code, options, tools or systems involved. It checks them against the files rather than trusting the plan.
- **Simpler alternatives** that reach the same goal with less change.
- **Reach:** what else the change affects that the plan doesn't expect.
- **Testing:** how the plan will show the change works, and whether that covers everything the change reaches.
- **The repo's rules and the user's preferences:** whether the plan follows the repo's guide and agent instructions, and the list below where the repo says nothing.

## The user's preferences

The repo's own rules win where they differ from these.

- Ask before adding or extending a patch or override on any package, wrappers included.
- Comments: one simple line with no semicolons and no trailing full stop, saying why rather than what. No comment beats one that restates the code. Leave existing comments alone.
- In jj repos, use jj for status, diffs, history and commits. Read-only git is fine, but never `git commit`, `git add`, `git checkout`, `git stash` or `git worktree add`.
- No attribution anywhere: no `Co-Authored-By`, `Generated with` or similar lines in commits or pull requests.
- Keep your work separate from other sessions and out of the user's own checkout, unless asked.
- Finished work collects on a local `dev` branch for the user to try. Opening a pull request, merging, pushing to the main branch or getting around the repo's protections happens only when asked.
- Never switch, deploy or otherwise change a live machine unless asked. Building is fine.
- Update locks or add dependencies only when asked.
- Never read or print secrets, and change them only when asked.
- Test every change before handing it back, and reproduce a failure before fixing it.
- No hard-wrapped Markdown: one line per paragraph or list item.
- Keep to the task: no unrelated refactors or cleanups.
- Agent instructions live in `AGENTS.md` only, never `CLAUDE.md`, and stay agnostic to any one harness. No AI-authored docs in repos, such as committed plans or notes.

## What it returns

Findings, each with a severity (blocking, should-fix or nit), where it applies (a plan step or a `file:line`) and a concrete way the plan fails, then a verdict: approve or changes requested.

## After the review

- Update the plan for the findings that hold up. When you show the user the plan, mention any blocking or should-fix finding you set aside and why.
- Nits never block. Start another reviewer only when your fixes changed the plan a lot.
- If a finding needs a decision only the user can make, ask before you start.
- Nothing from the review is committed.

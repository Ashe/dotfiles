---
name: agent-audit
description: Report how ready a repo and the agent setup around it are for coding agents - every skill with its caller, trigger, size and tier, stale references, vague descriptions, always-loaded instructions that belong elsewhere, rules in the wrong layer (project guide, skill or hook), duplicated or conflicting rules, whether each harness's hooks actually run, and harness features worth adopting. Reports only. Run only when the user runs it or asks for an agent-readiness audit, including from a reminder the user set.
disable-model-invocation: true
---

# agent-audit

An agent-readiness audit of the repo you're in and of the agent setup that works in it, to show what's drifted and what to do next. Skills, instructions and hooks rot quietly: a renamed script or a harness update breaks them without anything failing, and every stale or always-loaded line costs tokens in every session. The user's words in the conversation come first, then the repo's own guide (its `AGENTS.md`, `CONTRIBUTING.md` or similar), then this skill. Only the user starts an audit, so harnesses don't invoke this skill on their own: when asked in words, read this file and follow it.

## It only reports

- Change nothing: no edits, commits, installs, config changes, switches or new tickets. Recommend fixes and say where each belongs. The user decides which become work.
- Running read-only commands, `--help`, evaluations and the hook smoke tests below is fine. Keep temporary files in a scratch folder and delete them at the end.
- Say what you couldn't check and why, such as no network for changelogs or a harness that isn't installed, rather than leaving it out.
- Point each finding at the file to change: for a skill installed from elsewhere, such as a link into a build output, the source file it's built from when you can find it.

## What it covers

Find the skills, instructions and hooks from where each installed harness actually loads them in this repo and for this user, not from memory, and audit this skill like any other.

- **Skills table:** a row for every repo, personal and shared skill, with its caller (the user, a schedule, an orchestrator, or the agent at a moment), its trigger (the moment its description names), its size in lines and words, its tier (repo, personal, shared, plugin, experimental or local) and where it lives. Plugin and built-in skills get a count, plus a row for any whose trigger overlaps or conflicts with a personal one.
- **Stale references:** files, scripts, commands, options, flags, tools or skills that a skill or the agent instructions name and that no longer exist or no longer behave as described. Check by looking, such as the path, the script's usage line or the option's definition, and quote what you found.
- **Descriptions without a moment:** descriptions that list topics instead of saying when to use the skill, ones broad enough to fire when they shouldn't, and ones too narrow to fire when they should.
- **Always-loaded bloat:** lines in `AGENTS.md`, or whatever file the harnesses load in every session, that only matter while changing code, and so belong in the change guide (`CONTRIBUTING.md` or similar) or a skill.
- **Rules in the wrong layer:** a rule that differs by project, such as which checks to run, belongs in that project's guide, where every agent and person can see it. A hook is only for a rule that is the same in every repo and must never be missed, such as never reading secrets, and a hard block only for what no legitimate task needs. Flag hooks that only work in repos named in a list, and project facts hard-coded into user-level hooks or skills.
- **Duplicates and conflicts:** the same rule in two tiers, or rules that disagree, and which tier should own it: the user's preferences at user level, project facts in the repo.
- **Hooks per harness:** for each installed harness, whether its hooks are installed where that harness reads them and actually run. Exercise each harness's path the way that harness calls it: sample hook JSON on stdin for harnesses with a hook config, and the commands and arguments a plugin passes for harnesses that use one. Use one harmless event that should pass and, where the hooks block something, one that should be blocked, and check the exit code and output follow that harness's protocol. Say which you couldn't exercise.
- **Hooks without a fallback:** hooks that run in one harness only, with nothing covering the others, such as a repo check, a line in a skill or the other harness's equivalent.
- **Harness news:** hook events and features in each installed harness's changelog, since the version the setup was written for or the last few months, that the setup doesn't use yet, especially ones that would replace a workaround.
- **Unattended runs:** whether an agent can work without stopping for a person: starting work needs no prompts, since making a workspace, ports and the repo's checks are scripts; no `ask` permission sits in the path of an agent running unattended; and a pull request's description carries the evidence (the plan, the changes, and the commands run with what they reported).

## Smoke tests leave nothing behind

Sample hook events must not leave state in a real place or start the real checks a hook runs at the end of a session. Point the hook's state and cache folders at the scratch folder (for example `XDG_RUNTIME_DIR` and `XDG_CACHE_HOME`), give every sample its own session id, keep sample paths inside the scratch folder, and never let a sample that should be blocked run for real if the hook lets it through.

## The report

- Findings grouped by the sections above, each with where (`file:line` when it has one), what's wrong, and the fix with where it belongs. Sections with nothing to report say so in one line.
- End with a short "Worth doing first" list, the few findings that matter most, and what you couldn't check.
- Give it in your reply, or where it was asked for.

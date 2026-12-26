---
name: change
description: The definition of done for changing code in any repo - the problem understood and a non-trivial plan checked, the work kept apart from other sessions, tested, committed, and handed back for the user to try, with a pull request only when they've asked for one. Use before you first edit files, or run a command that changes them, in a repo, and whenever the user or an orchestrator says to follow it.
---

# change

What counts as done when you change code. These are outcomes, not steps: take whatever route gets there, and each one points at what knows how. The user's words in the conversation come first, then the repo's own guide (its `AGENTS.md`, `CONTRIBUTING.md` or similar), then these defaults.

A change is done when:

- **The problem is understood.** You can say what's wrong or wanted and how you'll know it's fixed, and a non-trivial plan was checked by a reviewer with no context (plan-review skill). Solving the wrong problem well wastes everyone's time, and a fresh reader sees what you've stopped seeing.
- **The work stayed separate from other sessions** (workspace skill). Several agents often run in one repo, and an edit in a shared checkout can mix with, or destroy, someone else's work.
- **It was tested the way the repo says** (its testing guide or skill), and a bug was reproduced before it was fixed. Untested work is a guess someone else has to check.
- **It's committed on its own branch** (commit skill), and the user knows what changed, how it was tested, where it is and how to try it.
- **It goes no further without the user's go-ahead.** The user may want to try the work before it's reviewed, and in some repos a pull request merges by itself. So open one, or bring the work into the main branch any other way, only when the user has asked for that, in the conversation or through a brief or skill they started. Being asked for the change isn't that. Once they have, see it through with the pull-request skill.
- **Nothing unneeded is left behind:** temporary files are gone, and the workspace and branch go once the work has landed (workspace skill). Leftovers confuse the next session and leave the user to tidy up.

If something only the user can decide stands in the way, stop and recap what you were doing, which change or pull request it's about and where the work came from, since the user may be busy with other things.

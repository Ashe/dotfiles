---
name: workspace
description: Keep your edits apart from every other session's in the user's repos - set up your own isolated copy the way the repo and its sessions already do before your first edit or new change, work only there, and remove it once your work has landed. Use before you first change files in a repo, and when your work has merged.
---

# workspace

The outcome: your edits never mix with another session's, and you leave nothing behind. Several agents often run in one repo at once, and an edit in a shared checkout can mix with, or destroy, someone else's work. The user's words in the conversation come first, then the repo's guide (its `CONTRIBUTING.md`, `AGENTS.md` or similar), then these defaults.

- Before you change a file, make your own isolated copy of the repo, the way the repo's guide says or the sessions already in the repo do, and ask the user when neither is clear. Work that only reads needs none. Skip it only when asked to work in the main checkout itself, never because you seem to be alone.
- Base it on `dev` when the repo collects finished work there, otherwise on the main branch or what the work builds on, never on the main checkout's uncommitted state, and never rewrite changes you didn't make.
- Work only in your copy, and keep your own working directory where it was.
- Once your work is on `dev`, has landed or was dropped, remove the copy and every branch you made besides `dev`. Keep them while the work is anywhere else, and say where they are. After a merge, the pull-request skill says what clean means.
- When you come across leftovers of someone else's work that has already merged, offer to clear them rather than removing them yourself.
- Never move a branch the user has checked out in their own checkout: leave the work on yours and give the command that brings it in.
- Never remove the copy you're running in, since your session dies with it: ask whoever created it to remove it. Agents you start in copies of their own ask you rather than making more.

---
name: pull-request
description: See your work in one of the user's repos through a pull request until it has merged - open it the way the repo says, watch it, find out why it hasn't merged yet and fix that, then clean up. Use once your changes are tested and ready to hand back.
---

# pull-request

The outcome is your work merged into the repo's main branch. A pull request isn't done when it opens, when checks pass or when a review looks good: keep at it until it has merged. The user's words in the conversation come first, then the repo's guide (its `CONTRIBUTING.md`, `AGENTS.md` or similar), then these defaults.

The repo's guide names its forge, its target branch, how a pull request is opened, how changes are described, what reviews or merges it and any exceptions. Read it before you open one.

## Open it

- Hand back a few concise changes, one per logical piece, each described as the repo's guide says (otherwise match the repo's history), and tested.
- Open it the way the guide says. Otherwise push a branch and open the pull request with your harness's tool or the forge's CLI.
- The title is the first change's title when there's one change, and a summary of them otherwise. Write the description as `-` bullets with no attribution lines.
- Write the description as the evidence a reviewer needs without your session: the issue the work came from (or the ticket's title, when the tracker is private and the repo isn't), the plan you followed and what its review changed in a few bullets when there was one, what changed, and how you tested it, with the commands you ran and what they reported.
- Never push to the target branch, merge it yourself or get around the repo's protections, unless asked.

## Watch it

- In T3 Code, link the pull request (`link_pull_request`) and watch it (`watch_pull_request`), then end your turn: you're woken when a review or a merge arrives. Never poll with sleeps or loops.
- Elsewhere, check its reviews and state with the forge's CLI or API when the user or your harness brings you back.

## Iterate until it merges

- When it hasn't merged, work out why from the pull request's state and the repo's guide: a review asking for changes, a reviewer who hasn't seen your latest push, failing checks, conflicts with the target branch, or a merge that waits on someone. Then do what the guide says for that case.
- Read each review in full. Fix every finding that holds up in the change it belongs to, re-test, and update the pull request.
- When a finding is wrong or out of scope, reply on the pull request saying why rather than changing the code.
- When the latest review doesn't cover your latest push, or the review passed and it still hasn't merged, ask for a review or a merge the way the repo's guide says.
- Stop only for a decision only the user can make. Then say what you were doing, which pull request and changes it's about, and where the work came from, so the user can pick it up.

## Once it merges

- Stop watching it (`unwatch_pull_request` in T3 Code).
- Clean up your workspace and branches as the workspace skill says.
- Report the pull request's URL, its final review state and that it merged.

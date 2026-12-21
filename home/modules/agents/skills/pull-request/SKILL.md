---
name: pull-request
description: Open a pull request for your work in one of Ashe's repos and see it through - AGit push on Forgejo, watch it, fix what Mira's review finds until it scores 5/5 and merges, then clean up. Use once your changes are tested and ready to hand back.
---

# pull-request

Work reaches a repo's main branch only through a pull request. Mira, Ashe's review bot, reviews every one and merges Ashe's at 5/5. A pull request isn't done when it opens or when checks pass: keep at it until it has merged. The repo's `AGENTS.md` names its forge, its target branch and any exceptions.

## Open it

- Hand back a few concise changes, one per logical piece, each described as the repo's `AGENTS.md` says, and tested.
- Forgejo or Gitea (AGit): `git push origin <tip commit id>:refs/for/<target> -o topic=<topic> -o title="<title>" -o description="<summary>"`. It needs no token, takes every change between the target and the tip, and prints the pull request's URL. `<topic>` is short kebab-case and names the pull request, so push again with the same topic to update it, adding `-o force-push=true` since jj rewrites the changes you amend.
- GitHub: push a branch with `jj git push --named <branch>=<tip>` and open the pull request with your harness's tool or `gh pr create`.
- The title is the first change's title when there's one change, and a summary of them otherwise. Push options can't hold newlines, so give a one-line description in the push and then set the full one with your harness's pull request tool or the forge's CLI (on Forgejo: `gt pr edit <number> --body-file -` with the text on stdin), as `-` bullets with no attribution lines.
- Write the full description as the evidence a reviewer needs without your session: the issue the work came from (or the ticket's title, when the tracker is private and the repo isn't), the plan you followed and what its review changed in a few bullets when there was one, what changed, and how you tested it, with the commands you ran and what they reported.
- Never push to the target branch, merge it yourself, move a protected bookmark or use `--ignore-immutable`, unless Ashe asks.

## Watch it

- In T3 Code, link the pull request (`link_pull_request`) and watch it (`watch_pull_request`), then end your turn: you're woken when a review or a merge arrives. Never poll with sleeps or loops.
- Elsewhere, check its reviews and state with the forge's CLI or API when Ashe or your harness brings you back.

## Iterate until it merges

- Read each review in full. Fix every finding that holds up in the change it belongs to, re-test, and push again with the same topic.
- When a finding is wrong or out of scope, reply on the pull request saying why rather than changing the code.
- Mira reviews each push. When its latest review doesn't cover your latest push, or it scored 5/5 and the pull request still hasn't merged, comment `@mira review` on it (on Forgejo: `gt pr comment <number> --body '@mira review'`).
- Stop only for a decision only Ashe can make. Then say what you were doing, which pull request and changes it's about, and where the work came from, so Ashe can pick it up.

## Once it merges

- Stop watching it (`unwatch_pull_request` in T3 Code).
- Remove your workspace and forget your bookmarks as the workspace skill says.
- Report the pull request's URL, Mira's final score and that it merged.

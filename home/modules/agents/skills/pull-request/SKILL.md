---
name: pull-request
description: Open a pull request the user has asked for, then watch it, fix what its review and checks raise, and report where it stands until it's merged or closed and nothing of it is left behind. Use only when the user, or a brief or skill the user started, has asked for a pull request or for work to be merged, never just because the work is finished.
---

# pull-request

The outcome: the pull request passes its review and gets merged, and the user always knows where it stands. The user's words in the conversation come first, then the repo's guide and tooling, then these defaults.

## Permission

A pull request can be reviewed and merged without anyone stepping in, so opening one is the user's decision. It's given when they ask for a pull request or a merge, or when a brief or a skill they ran says so. Being asked for a change, or agreeing to a plan, isn't permission, and permission for one piece of work doesn't carry over to the next. Without it, the work stays on `dev` or its own branch, for the user to try.

Permission to open one covers seeing it through: pushing fixes and answering its review. Merging it yourself, pushing to the target branch or getting around the repo's protections needs to be asked for separately.

## Opening it

- Use the repo's template and way of opening one if it has them, otherwise the forge's CLI or your harness's tool.
- Hold it to one topic, in a few concise commits written as the commit skill says.
- The title follows the same rules as a commit subject. The description gives a reviewer what they need without your session: why the change exists, what changed, how it was tested with what the commands reported, and what wasn't tested. Leave out attribution lines.

## Watching it

Let your harness wake you when the pull request changes, if it can, and end your turn. Never poll with sleeps or loops. If nothing can wake you, say so and check it when you're next asked.

Each time it changes, find out what stands between it and the merge:

- **The review or a check raised something:** fix what holds up in the commit it belongs to, test again and push. When a finding is wrong or out of scope, reply with the reason instead of changing the code.
- **It conflicts with the target branch:** bring it up to date and test again.
- **The review is older than your latest push:** ask for another the way that reviewer expects.
- **It's approved and nothing merges it:** not every repo merges by itself, so tell the user it's ready and waiting for them.
- **It needs a decision only the user can make:** say what the decision is, which pull request it's about and where the work came from, since they may be busy with other things.

## Reporting

Report when it opens, when it needs the user and when it ends, in a line or two: the link, the state of its review and checks, and what happens next. Once it's merged or closed, stop watching it.

## After the merge

A merge isn't finished until nothing of the work is left locally except what's on the main branch, and `dev`, if other work is waiting there, sits on top of that. Look for leftovers from this work wherever they are: copies of the repo, branches, commits, background processes, temporary files. Its copy or branch may be long gone while its commits are still there.

- Remove what this work made once you've confirmed its content landed, since a squash merge can make merged work look unmerged and the reverse mistake loses work.
- Leave everything else alone, since other sessions may be using it.
- Then look at the repo again, and only call it clean if it is. Name anything of this work you had to keep, with the reason.

If it closed without merging, ask before removing anything.

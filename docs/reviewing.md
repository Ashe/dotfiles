# Reviewing

Agents review plans and check that finished work does what its plan said. Code review happens on the pull request, where Mira reviews every change and the user merges, so agents don't review code for bugs or style. If you are the reviewer, review only and start no agents.

| Gate | When | Reviewer gets | Reviewer checks |
| --- | --- | --- | --- |
| **Plan** | Before showing a plan to the user | The plan, the task as one neutral paragraph, the relevant file paths and the lists below | Gaps, wrong assumptions about options or modules, simpler alternatives, which configurations it reaches, how it will be tested |
| **Conformance** | After testing passes, before opening the pull request | The plan, the output of `jj show -r <change>`, the workspace path and the lists below | Whether the change does what the plan said: steps that are missing, work the plan didn't include, and configurations it reaches that the plan didn't expect. Not bugs, style or code quality, which Mira reviews |

- Small changes (one option or a few lines in one file) need no plan, so they skip both gates and go straight to a pull request.
- The reviewer has no context: it never sees the conversation, the user's prompts or the author's reasoning, so it judges the work alone. The lists in its brief, below, are the only exception. Any model will do.
- The reviewer is read-only. It reads files and runs only jj with `--ignore-working-copy` (so the author runs `jj st` before briefing it), `nix eval` and `nixfmt --check`, never builds. It returns findings, each with a severity (blocking, should-fix or nit), a `file:line` and a concrete way it fails, then a verdict: approve or changes requested.
- Every round starts a new reviewer. A reviewer that stops before its verdict, on a rate limit, crash or timeout, is resumed with your harness's message tool when it can be and stays in the same round. Start a new one in the same round only when it can't be resumed, and pass it nothing from the stopped one.
- Every brief lists, as things not to flag, the decisions the user made explicitly, one line each with no reasoning. From round 2 it also lists earlier findings that were dismissed or deferred, with their reasons.
- Each finding gets one outcome: fix it yourself, dismiss it with a reason the reviewer couldn't know, or defer it when it's outside the work. Nits never block. After 3 rounds at one gate, bring the disagreement to the user.
- Mira's findings on the pull request get the same outcomes. Fix them in the same change and push again with the same topic, or reply on the pull request with the reason for dismissing or deferring.
- Nothing from a review is committed. The final message to the user links the pull request and lists the rounds at each gate, dismissed findings with reasons, and deferred items.

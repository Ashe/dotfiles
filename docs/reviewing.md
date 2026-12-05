# Reviewing

Plans and implementations each pass a reviewer that starts from a clean slate, repeating until a reviewer is satisfied. If you are the reviewer, review only and start no agents.

| Gate | When | Reviewer gets | Reviewer checks |
| --- | --- | --- | --- |
| **Plan** | Before showing a plan to the user | The plan, the task as one neutral paragraph, and the relevant file paths | Gaps, wrong assumptions about options or modules, simpler alternatives, which configurations it reaches, how it will be tested |
| **Implementation** | After testing passes | Only the output of `jj show -r <change>` and the workspace path | Bugs, wrong option names or types, eval-time vs build-time mistakes, configurations the diff reaches that look unrelated to it, and the rules in `AGENTS.md` |

- Small changes (one option or a few lines in one file) skip the plan gate but still pass the implementation gate.
- The reviewer has no context: it never sees the conversation, the user's prompts or the author's reasoning, so it judges the work alone. Any model will do.
- The reviewer is read-only. It reads files and runs only jj with `--ignore-working-copy` (so the author runs `jj st` before briefing it), `nix eval` and `nixfmt --check`, never builds. It returns findings, each with a severity (blocking, should-fix or nit), a `file:line` and a concrete way it fails, then a verdict: approve or changes requested.
- Every round starts a new reviewer. From round 2 the brief lists earlier findings that were dismissed or deferred, with their reasons.
- Each finding gets one outcome: fix it yourself, dismiss it with a reason the reviewer couldn't know, or defer it when it's outside the work. Nits never block. After 3 rounds at one gate, bring the disagreement to the user.
- Nothing from a review is committed. The final message to the user lists the rounds at each gate, dismissed findings with reasons, and deferred items.

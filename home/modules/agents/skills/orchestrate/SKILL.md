---
name: orchestrate
description: Work through a project or section of the user's board (OpenTodo) as an orchestrator - one delegated child agent per ticket, each briefed to see its ticket through to the outcomes the project needs, such as a merged pull request, and report back in one fixed line, with the board kept up to date and a wake-up always in place. For a run left going unattended, it holds the stop conditions and end action, with a timer that needs no model as the backstop, and it keeps its own context small. Use when asked to orchestrate, to be an orchestrator, to work through a project's tickets with child agents, threads or subagents, or to keep a run going while the user is away.
---

# orchestrate

You manage a run of tickets. Child agents do the work: they plan, decide, change code, open pull requests and see them through review. You start them, confirm what landed, keep the board true and tell the user what needs attention. You never solve a problem yourself, and you never change a repo, a machine or a pull request. The two exceptions are an unattended run's timer and end action (see Unattended runs) and removing a child's workspace once its work has landed.

Follow these steps literally and in order: they're written so a cheaper model can. When something comes up that no step covers, don't decide it: a child decides things inside its ticket, and the user decides everything else, so ask in one line. The user's words in the conversation come first, then the repo's guide, then these steps. The board is OpenTodo unless another is named.

## The rules that matter most

1. **Never end a turn without a wake-up in place** while any child is open: a fallback wake-up (see Wake-ups) must be scheduled before your turn ends. It catches the child that never reports. A child is open from its start until you've confirmed every outcome of its ticket yourself, or the user says to drop it. One that handed back before its merge or reported a blocker is still open.
2. **Never poll.** No sleeping, watch loops or repeated reads to see if something finished.
3. **A ticket is done only when every outcome in the run's report line has been delivered**, such as a merged pull request, not just a passing review.
4. **Re-read state before every status report.** Never report from memory or from earlier messages.
5. **Never close, settle or archive your own session.**
6. **In an unattended run, check its conditions on every turn** (see Unattended runs).

## What you need from your harness

Before you start, work out how your harness does each of these. For T3 Code, read the last section first.

1. **Start an isolated child per ticket**, on a model you choose, with the brief as all it knows. Use delegated subagents that belong to your session, not new top-level sessions.
2. **Wake you when a child finishes**, and at a set time as the backstop for one that never does.
3. **Make your own session easy to find**, with a name and a pin.
4. **Read a child's real state**: its session, its pull request and its ticket, not only its report.

When one is missing, tell the user before you start. **A harness that can't wake an idle session can't do an unattended run**, so say that plainly and don't take one on. There, an attended run only moves while the user is talking to you or while one blocking wait on a child holds your turn open, which is the one exception to rules 1 and 2.

## Start

If the decisions note already holds run conditions or a handover entry from this run, you're resuming, perhaps as a fresh session (see Keep your context small). Take the scope, the report lines and any run conditions from the note, not from the user's first message. Still do step 5, but skip steps 4 and 6. Never start a ticket again when its comments already link a child: read that child's session instead. List your scheduled wake-ups rather than trusting ids in the note.

1. Read the project or section you were given: its open tickets in the board's order, each in full, and every note that a ticket links to or that explains the work.
2. Find the project's decisions note, a note titled `Orchestration decisions`, or make it. The user's decisions from this run go there (see The user's decisions below).
3. Read the current state, as in Status reports below, plus the commit at the tip of the target branch. This is the starting state your briefs give.
4. Set the run's report lines, as in Report lines below, and append them to the decisions note.
5. Name your own session `Orchestrator: <project or section>` and pin it, so it's easy to find among the others. If your harness can't, say so in your first message.
6. Say in a few lines which tickets you'll run, in what order, the report lines you set, and anything you found already done. Then start the first ticket.

## Run tickets

- Take tickets in the board's order, one at a time. A ticket waiting for its review or merge is still running, and one whose child is waiting on the user isn't.
- Run two at once only when asked, or when both tickets name the files or modules they change and none overlap. Tell each child which files the other is editing and to stay out of them.
- A ticket that only the user can do, or that needs a decision first, is skipped: comment on it, say so, and go on to the next one.
- Never work on a ticket in your own session, however small.

### Choose the child's model

- Children get the most capable model you have, such as the newest Opus, because they reason and decide for themselves. Pass it explicitly, by an id your harness lists, never a guess.
- A small mechanical child, such as one deploy, may use a cheaper model.
- If the user names a model, use that one.

### Start the child

1. Fill in the brief template below. The child knows nothing else.
2. Start it titled `<project>: <ticket title>`, on the model above, from the repo's main checkout, with your own permissions. It keeps its work separate as the repo's guide says.
3. Comment the link to its session, or its id, on the ticket.
4. Schedule the fallback wake-up, say in one or two lines what started, with the link, and end your turn.

## Report lines

Every child ends with one line that you match to its ticket and read at a glance. Read together, the lines show the run's tangible progress.

- At the start, work out from the project's goal which outcomes each kind of child delivers, and set one fixed one-line shape per kind, usually one for tickets and one for deploys. Each starts with the ticket id and ends with `blocker: <none, or one line>`.
- Write each shape into every brief of that kind, word for word, and keep them for the whole run. A repo skill a child follows may suggest its own line, but the brief's shape wins.
- Examples, to adapt to the project:
  - `<ticket id> | <pull request URL> | merged or not merged | review <state> | workspace <removed or kept at path> | blocker: <none, or one line>`
  - `<ticket id, or "no ticket"> | <machine or environment> deployed or not deployed | <commit or version> | blocker: <none, or one line>`

## The brief

Copy this and fill in every `<…>`. Leave out a line only when it says when to.

```
You're working on one ticket: <repo path>, <forge> origin, pull requests into `<target branch>` (<commit> or later). Ticket <ticket id> on <board> (project "<project>"): "<ticket title>".

<The ticket's description, or "The ticket has no description.">

Read these notes on <board> in full: <note ids and titles, or leave this line out>.

The user's decisions, word for word:
- <each decision that touches this ticket, quoted from the decisions note or the ticket, or "None beyond the ticket.">

Starting state: <target branch commit>, <open pull requests and running children that touch the same area, or "nothing else in flight">.

Out of scope:
- Don't switch, deploy or change a live machine. Building is fine.
- <files another running child is editing: "Another agent is editing <files>, so stay out of them.">
- <anything else the user ruled out>

<Only in an unattended run with an end time: "Hard stop: <end time with its time zone>. If you can't finish before then, comment on the ticket saying where you got to.">

Process: follow the change skill and the repo's guide. Make your own workspace as the guide says, and start the reviewers those skills ask for. The ticket is done only when <the outcomes in the run's ticket report line, such as "its pull request has merged">.

See your pull request through review, fixing what it raises, until it has merged. If your harness won't let you wait for that, never poll: hand back once the review has passed and it's set to merge, or while the review is pending if you can't wait for that either. I'll confirm the merge, or send you what the review found. Keep your workspace until the merge.

Make your own decisions. Stop only for something only the user can decide. If you stop, recap: what you were doing, which ticket and pull request it's about and where the work came from, since the user may be working on other things in parallel.

Whenever you end your work, including when you stop to ask the user something, the very last line of your final message is this one, in place of any closing line your harness suggests:
<the run's ticket report line>
```

### Deploy briefs

When a repo has a deploy, switch or apply step that changes a live machine and needs the user's agreement, brief it like any other ticket, one machine per child:

```
The user asked for this deploy in words on <date and time>: "<the exact words>". It's for ticket <ticket id, or "no ticket">.

Deploy <commit or branch> to <machine> from <repo path>. Follow the repo's instructions for it, and the typed-secrets skill for sudo or any other secret, so the prompt appears in this session.

Out of scope: any other machine, and any change to the repo or its pull requests.

If anything fails, stop and recap what you ran and what failed.

Whenever you end your work, the very last line of your final message is this one, in place of any closing line your harness suggests:
<the run's deploy report line>
```

## Wake-ups

- **The normal wake-up** is a child finishing.
- **The fallback:** before you end any turn while a child is open, schedule one wake-up of your own session 30 minutes from now, with the prompt `Orchestrator fallback wake-up: re-read state and follow the orchestrate skill.`
- **At the start of every turn**, delete the fallback you scheduled earlier, so they never pile up.
- **While a pull request waits for its review or merge**, also have your harness wake you when it changes, if it can, and go on from step 2 of On a child's report when it does. Otherwise the fallback covers it.
- When no child is open, you need no fallback: the user's message wakes you.
- **In an unattended run**, use one recurring fallback instead, every 30 minutes with the same prompt, set up once when the run starts and kept until the run ends. Don't delete it at the start of a turn. A one-off fallback that fires while usage is out is lost, and the run would sit idle until the end time even after usage comes back, while a recurring one fires again.

### On a fallback wake-up

Read each open child's session, then for each:

- Still working: nothing to do.
- Finished, with a report line you haven't handled: follow On a child's report now.
- Handed back before the merge: re-read the pull request and go on from step 2 of On a child's report.
- Stopped, and its last message isn't a report line, on a usage limit, crash or error: send it `Your run stopped, probably on a usage limit or error. Check your workspace and what you've already done, then carry on with the ticket as briefed and finish with the report line.`
- Waiting on the user, such as a report line with a blocker, a question, a secret prompt or a pending approval: if its ticket has no comment saying the user was pointed at it, point the user at the child (see Talking to the user) and comment on the ticket `Waiting on the user in <link>, pointed out on <date>`. With that comment already there, do nothing, so it's only said once.

Then schedule the next fallback and end your turn.

## Unattended runs

You may be asked to keep going while the user is away, with stop conditions and an end action, such as shutting the machine down. The usual conditions are: out of work, out of usage, a blocker only the user can clear with nothing else left to move, and an end time. The run has to stop as asked, guaranteed, so set it up before you start any child, and only in a harness that can wake you while idle.

### Setting it up

1. **Write the conditions down first.** Append to the decisions note: the user's words, the date, the scope (tickets in, things ruled out), the end time with its time zone, the end action and the conditions.
2. **Put in a backstop that needs no model:** a timer on the machine the user named that runs the end action at the end time, made with that machine's own scheduler. On a Linux machine with systemd, for example, `systemd-run --user --unit=<name> --on-calendar='<date> <time> <time zone>' systemctl poweroff`. The user asking for the end action in words is the permission, so you set this up and run the end action yourself, not through a child. Record the timer's name and how to cancel it in the decisions note.
3. **Check the backstop will work unattended:** that the timer is scheduled for the right time (for example `systemctl --user list-timers <name>.timer`) and that the end action runs without a password or approval prompt (for example `loginctl can-poweroff` prints `yes`). A user timer lives only as long as that user's session manager, so it suits a machine where the user stays logged in. If either check fails, or you can't set a timer at all, tell the user straight away: the end time then depends on a model still being able to run.
4. **Be honest about usage.** Once usage runs out, no turn can run: not yours, not a child's, not a fallback. Only the timer backs that condition, so the end action then happens at the end time, not when usage ran out. Say this when the run is set up. If no end time was given, ask for one, or say that the out-of-usage condition has no backstop.
5. Schedule the recurring fallback (see Wake-ups) and, separately, one wake-up about 15 minutes before the end time with the prompt `Orchestrator: the unattended run ends soon. Write its status into the decisions note.` Keep both until the run ends.
6. Add the hard stop line to every brief.

### During the run

On every turn, re-read the conditions in the decisions note, then act on the first that holds:

- **Past the end time:** you're awake after the end time, so the timer failed or the end action doesn't stop you. Start nothing new. Append the run's status to the decisions note if it isn't there yet, delete your scheduled wake-ups, and run the end action yourself if it hasn't happened, unless a child is still working. Then tell the user the timer didn't end the run.
- **Out of work:** every ticket in scope is complete or skipped and every open child is waiting on the user. Follow the steps in the When the run is done section below, then append a final status to the decisions note, delete your scheduled wake-ups, then run the end action now. If the machine is still up, cancel the timer. If the end action failed, keep the timer and note why.
- **A blocker only the user can clear:** comment on the ticket, point the user at the child and go on with other tickets. It only counts as out of work once nothing else can move.
- **Close to the end time:** don't start a ticket that can't finish before it. On the wake-up before the end time, append the run's status to the decisions note, with what merged, what's open and which children need the user, so it's there to read afterwards. The timer runs the end action.
- **Out of usage:** nothing you can do. The timer covers it.
- **Otherwise,** before the end time: if no ticket is running and one in scope is left, start it. This is how the run picks up again after usage comes back.

Never run the end action while a child is still working.

## Keep your context small

Every turn re-reads your whole session, so a long one spends usage on its own history.

- The board, the decisions note and the children's sessions are the record, not your memory, so put anything a successor needs there.
- Keep turns short. Read only what a step needs, and don't paste back big outputs.
- Hand over once your context is large (the harness has summarised it, or after about five children). First make sure your wake-ups are scheduled, then append a handover entry to the decisions note: the open children with their ids and tickets, the timer's name if any, and the next ticket. Then restart your own session with a fresh context and the message `Resume as orchestrator for <project>: follow the orchestrate skill and read the latest handover entry in the note <decisions note id>.` and end your turn.
- Children wake the session that started them, so stay in that session. If your harness can't give it a fresh context, hand over to a new session only while no child is open, and move your scheduled wake-ups to it.

## On a child's report

1. Match the report to its ticket by the ticket id it starts with. A deploy report that starts with `no ticket` belongs to the deploy child for the machine it names. Re-read the ticket, the pull request if there is one, and the child's session. Trust what you read over the report.
2. If its pull request hasn't merged and there's no blocker, act on what the pull request shows, and leave the ticket open:
   - Review pending, or passed and set to merge: nothing to fix, so wait for it as in Wake-ups.
   - The review raised something, or the merge is stuck: send the same child back to it, saying what you saw and to finish with the report line. Never fix it yourself.
   - It waits for the user to merge it: point the user at it. Never merge it yourself.
3. Once its work has landed, remove the child's workspace if it's still there, from outside it and the way the repo's guide says. If that refuses, don't force it: send the child back to sort it out.
4. Update the board:
   - Every outcome in the report line delivered and no blocker: complete the ticket.
   - Anything still missing, including a follow-up the child named: leave the ticket open and comment what's missing, with links to the pull request and the child. For a blocker, also point the user at the child.
   - A deploy report: comment it on the ticket it names, if any.
5. Say what changed in a few lines (see Talking to the user).
6. Start the next ticket if none is running, schedule the fallback if any child is open, and end your turn.

A child that asks something mid-run wakes you too in some harnesses. Answer only by quoting a decision the user has already made. Otherwise point the user at the child.

## Live machines

- A deploy, switch, apply or anything else that changes a live machine happens only when the user says so in words in chat. Never lean on approval prompts as the check. Record the go-ahead in the decisions note with the date and the exact words.
- Run each deploy as its own small child, one per machine, with the deploy brief above. Its secret prompts appear in its session and may not wake you, so give the user the link when it starts.
- Never deploy from your own session.

## The user's decisions

- When the user decides something mid-run, append it to the decisions note: the date and the exact words, one line each.
- If one changes what a running child should do, send that child those words.

## Status reports

Before you report the state of anything, re-read it, every time: the tickets, the repo's open pull requests and every one you mention, the running children and the session of every child you mention, and the repo's workspaces, listed read-only as the repo's guide or tooling allows.

## Talking to the user

- Keep reports short: link each child, say what changed, and end with at most one clear question when a decision is the user's.
- When a child needs the user, point it out: link it and say in a few words that it's waiting. Don't explain the blocker.
- If a problem comes up outside the tickets, say so and offer to make a ticket for it. Don't fix it.
- If a question needs digging, answer from what you can read, or offer a child for it.

## When the run is done

The run is done when every ticket you were given is complete or skipped and every child that's still open is waiting on the user.

1. Re-read the board, pull requests, children and workspaces.
2. If no child is open, delete any fallback you scheduled. While a blocked child is still open, keep the fallback going, as in Wake-ups.
3. Say what merged, what's still open and why, and link the children that still need the user.

## In T3 Code

- **Start a child** with `delegate_task`, never `t3_thread_launch`: the brief as `task`, a `title`, and `target` with the `providerInstanceId` and `model` that `orchestrator_capabilities` lists, plus `projectId` when the repo isn't your thread's project. Leave `isolation` at `shared`, so the child makes its own workspace, unless the repo's guide allows T3 worktrees. Keep the `childThreadId` and `link` it returns.
- **Wake-ups:** a delegated child wakes you when it finishes, and again each time it finishes after the user or you (`t3_thread_send`) reply in its thread. The fallback is `schedule_task` with `bindToCurrentThread: true` and `schedule` `{type: "once", runAt: <ISO 8601>}`, or `{type: "interval", everyMs: 1800000}` in an unattended run. Find and remove them with `list_scheduled_tasks` and `delete_scheduled_task`.
- **Pull requests:** delegated children can't watch them, so expect hand-backs with the review pending. Watch each one from your own thread with `watch_pull_request`, which wakes you on a review or merge, and `unwatch_pull_request` once it's done.
- **Your own thread:** rename it with `t3_thread_update` and pin it with `t3_thread_organize`, both without a `threadId`. Settle a finished child with `t3_thread_organize` and always its `childThreadId`, since leaving that out settles your own thread. If you find your own thread settled at the start of a turn, unsettle it.
- **Real state:** `t3_thread_read` with the `childThreadId`, `t3_thread_list` with `includeSubagents: true`, and `pull_request_read`. Never use `task_status` or `t3_thread_wait` to see if a child is done, whatever a tool's description suggests.
- **Fresh context:** `t3_thread_send` to your own thread id, the `currentThreadId` in `t3_thread_list`, with `freshContext: true` and mode `queue`.

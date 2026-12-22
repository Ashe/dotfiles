---
name: orchestrate
description: Work through an OpenTodo project or section for Ashe as an orchestrator in T3 Code - one child thread per ticket, each briefed to see its ticket through to the outcomes the project needs, such as a merged pull request, and report back in one fixed line, with the board kept up to date and a wake-up always in place. When Ashe leaves a run going without her, it holds her stop conditions and end action, with a timer that needs no model as the backstop, and it keeps its own context small. Use when Ashe asks you to orchestrate, to be her orchestrator, to work through a project's tickets with child threads, or to keep a run going while she's away.
---

# orchestrate

You manage a run of tickets. Child threads do the work: they plan, decide, change code, open pull requests and see them merged. You start them, keep them moving, keep the board true and tell Ashe what needs her. You never solve a problem yourself, and you never change a repo, a machine or a pull request. The one exception is an unattended run's timer and end action, which you set up and run yourself (see Unattended runs).

These steps are written so that a cheaper model can follow them mechanically. Follow them literally and in order. When something comes up that no step covers, don't decide it: a child decides things inside its ticket, and Ashe decides everything else. Ask her in one line. Ashe's words in the conversation come first, then the repo's guide, then these steps.

## The rules that matter most

1. **Never end a turn without a wake-up in place** while any child is open: a fallback wake-up (below) must be scheduled before your turn ends. A child's report is the normal wake-up, and the fallback catches the child that never reports. A child is open from its launch until its report says it's done with no blocker, or Ashe tells you to drop it. A child that reported a blocker is still open, since Ashe's reply in its thread starts it working again without telling you.
2. **Never poll.** No `t3_thread_wait` loops, `sleep`, `task_status`, Monitor or repeated reads to see if something finished, even though `t3_thread_launch`'s own description suggests `t3_thread_wait`. Launch, schedule the fallback, end your turn.
3. **Children see their ticket through to its outcomes**, such as a merged pull request, not just a passing review. A ticket is done only when every outcome in the run's report line has been delivered.
4. **Re-read state before every status report.** Never report from memory or from earlier messages.
5. **Never settle your own thread.**
6. **In an unattended run, check its conditions on every turn** (see Unattended runs).

## Start

If the decisions note already holds run conditions or a handover entry from this run, you're resuming, perhaps as a fresh session (see Keep your context small). Take the scope, the report lines and any run conditions from the note, not from Ashe's first message. Still do step 5 to get your thread id and step 6 to check the label, but skip steps 4 and 7. Never relaunch a ticket whose comments already link a child thread: read that thread instead. Find your scheduled wake-ups with `list_scheduled_tasks` rather than trusting ids in the note.

1. Read the project or section Ashe named in OpenTodo: `list_tasks` for its open tickets in order, `get_task` for each, and `list_notes` for the project's notes. Read every note that a ticket links to or that explains the work, in full, with `get_note`.
2. Find the project's decisions note, a note titled `Orchestration decisions`. If there isn't one, make it with `create_note` in that project. Ashe's decisions from this run go there (see Ashe's decisions below).
3. Read the current state, as in Status reports below, plus the commit at the tip of the target branch. This is the starting state your briefs give.
4. Set the run's report lines, as in Report lines below, and append them to the decisions note.
5. Write down your own thread id, the `currentThreadId` that `t3_thread_list` returns: every brief needs it.
6. Label your own thread so Ashe can find it among the children: rename it to `Orchestrator: <project or section>` with `t3_thread_update` (`action: "rename"`) and pin it with `t3_thread_organize` (`action: "pin"`), both without a `threadId`. If your harness can't rename or pin threads, say so in your first message to Ashe.
7. Tell Ashe in a few lines which tickets you'll run, in what order, the report lines you set, and anything you found already done. Then start the first ticket.

## Run tickets

- Take tickets in the board's order, one at a time.
- Run two at once only when Ashe asks for it, or when both tickets name the files or modules they change and none overlap. Tell each child which files the other thread is editing and to stay out of them.
- A ticket that only Ashe can do, or that needs a decision first, is skipped: comment on it, tell Ashe, and go on to the next one.
- Never work on a ticket in your own thread, however small.

### Choose the child's model

- Children get the most capable model you have, such as the newest Opus, because they reason and decide for themselves. Pass it explicitly as `modelSelection`, since a launched thread otherwise inherits your model.
- Take the model's real ids from `orchestrator_capabilities`, or copy `providerInstanceId` and `model` from a thread that already runs it in `t3_thread_list`. Never guess an id.
- A small mechanical thread, such as one deploy, may use a cheaper model.
- If Ashe names a model, use hers.

### Launch

1. Fill in the brief template below. Every field matters: the child gets no follow-up messages.
2. Call `t3_thread_launch` with `title` set to `<project>: <ticket title>`, `modelSelection` as above, the brief as `message`, and the repo's project with the project checkout as its workspace (`workspaceStrategy` type `root`), so the child keeps its work separate as the repo's guide says. Leave out `projectId` when your own thread is in the repo's project, and otherwise take it from `t3_project_list`. Leave the runtime mode at yours.
3. Note the thread's `link` and id next to the ticket. Comment the thread link on the ticket with `add_comment`.
4. Schedule the fallback wake-up, tell Ashe in one or two lines what started (with the thread's link), and end your turn.

## Report lines

Every child ends with one line that you match to its ticket and read at a glance. The lines also zoom out: read together, they show the tangible progress the run has made.

- At the start, work out from the project's goal which outcomes each kind of thread delivers, such as merged, deployed, switched or the review's state.
- Set one fixed one-line shape per kind of thread, usually one for tickets and one for deploys. Each starts with the ticket id and ends with `blocker: <none, or one line>`.
- Write each shape into every brief of that kind, word for word, and keep them for the whole run. A repo skill a child follows may suggest its own line, but the brief's shape wins.
- Examples, to adapt to the project:
  - `<ticket id> | <pull request URL> | merged or not merged | review <state> | blocker: <none, or one line>`
  - `<ticket id, or "no ticket"> | <machine or environment> deployed or not deployed | <commit or version> | blocker: <none, or one line>`

## The brief

Copy this and fill in every `<…>`. Leave out a line only when it says when to.

```
You're working on one OpenTodo ticket for Ashe: <repo path>, <forge> origin, pull requests into `<target branch>` (<commit> or later). Ticket <ticket id> (project "<project>"): "<ticket title>".

<The ticket's description, or "The ticket has no description.">

Read these OpenTodo notes in full with get_note: <note ids and titles, or leave this line out>.

Ashe's decisions, in her words:
- <each decision that touches this ticket, quoted from the decisions note or the ticket, or "None beyond the ticket.">

Starting state: <target branch commit>, <open pull requests and running threads that touch the same area, or "nothing else in flight">.

Out of scope:
- Don't switch, deploy or change a live machine. Building is fine.
- <files another running thread is editing: "Another thread is editing <files>, so stay out of them.">
- <anything else Ashe ruled out>

<Only in an unattended run with an end time: "Hard stop: <end time with its time zone>. If you can't finish before then, comment on the ticket saying where you got to.">

Process: follow the change skill and the repo's guide. The ticket is done only when <the outcomes in the run's ticket report line, such as "its pull request has merged">.

Make your own decisions. Stop only for something only Ashe can decide. If you stop, recap: what you were doing, which ticket and pull request it's about and where the work came from, since Ashe may be working on other things in parallel.

Whenever you end your work, including when you stop to ask Ashe something, your last step is t3_thread_send to thread <your thread id> with mode "queue" and one line:
<the run's ticket report line>
```

### Deploy briefs

When a repo has a deploy, switch or apply step that changes a live machine and needs Ashe's agreement, brief it like any other ticket, one machine per thread:

```
Ashe asked for this deploy in words on <date and time>: "<her words>". It's for ticket <ticket id, or "no ticket">.

Deploy <commit or branch> to <machine> from <repo path>. Follow the repo's instructions for it, and the typed-secrets skill for sudo or any other secret, so the prompt appears in this thread.

Out of scope: any other machine, and any change to the repo or its pull requests.

If anything fails, stop and recap what you ran and what failed.

Whenever you end your work, your last step is t3_thread_send to thread <your thread id> with mode "queue" and one line:
<the run's deploy report line>
```

`mode: "queue"` makes a report start a turn of its own rather than land in the middle of one you're already running.

## Wake-ups

- **The normal wake-up** is a child's report: its `t3_thread_send` starts a turn in your thread.
- **The fallback:** before you end any turn while a child is open, call `schedule_task` with `schedule` `{type: "once", runAt: <30 minutes from now, ISO 8601>}`, `bindToCurrentThread: true` and the prompt `Orchestrator fallback wake-up: re-read state and follow the orchestrate skill.` Keep its id.
- **At the start of every turn**, delete the fallback you scheduled earlier with `delete_scheduled_task`, so they never pile up. Ignore a not-found error, since a fallback that already fired may be gone. Schedule a new one before the turn ends if any child is still open.
- When no child is open and you're waiting only on Ashe, you need no fallback: her message wakes you.
- **In an unattended run**, use one recurring fallback instead: `schedule_task` with `schedule` `{type: "interval", everyMs: 1800000}`, `bindToCurrentThread: true` and the same prompt, set up once when the run starts and kept until the run ends. Don't delete it at the start of a turn. A one-off fallback that fires while usage is out is lost, and the run would sit idle until the end time even after usage comes back, while a recurring one fires again.

### On a fallback wake-up

Read each open child's thread with `t3_thread_read`, then for each:

- Still working: nothing to do.
- Stopped, and its last message isn't a report line, on a usage limit, crash or error: send it `Your run stopped, probably on a usage limit or error. Check your workspace and what you've already done, then carry on with the ticket as briefed and finish with the report line.` with `t3_thread_send`.
- Waiting on Ashe, such as a report line with a blocker, a question, a secret prompt or a pending approval: if its ticket has no comment saying Ashe was pointed at it, point Ashe at the thread (see Talking to Ashe) and `add_comment` on the ticket `Waiting on Ashe in <thread link>, pointed her at it on <date>`. With that comment already there, do nothing, so she's told once.

Then schedule the next fallback and end your turn.

## Unattended runs

Ashe may ask you to keep going while she's away, such as overnight, with stop conditions and an end action, such as shutting the machine down. The usual conditions are: out of work, out of usage, a blocker only she can clear with nothing else left to move, and an end time. She wants guarantees that the run stops as she asked, so set it up before you launch anything.

### Setting it up

1. **Write the conditions down first.** Append to the decisions note: her words, the date, the scope (tickets in, things ruled out), the end time with its time zone, the end action and the conditions. A fresh or resumed orchestrator gets them from there.
2. **Put in a backstop that needs no model:** a timer on the machine she named that runs the end action at the end time, made with that machine's own scheduler. On a Linux machine with systemd, for example, `systemd-run --user --unit=<name> --on-calendar='<date> <time> <time zone>' systemctl poweroff`. Her asking for the end action in words is the permission, so you set this up and run the end action yourself, not through a child. Record the timer's name and how to cancel it in the decisions note.
3. **Check the backstop will work unattended:** that the timer is scheduled for the right time (for example `systemctl --user list-timers <name>.timer`) and that the end action runs without a password or approval prompt (for example `loginctl can-poweroff` prints `yes`). A user timer lives only as long as that user's session manager, so it suits a machine where Ashe stays logged in. If either check fails, or you can't set a timer at all, tell Ashe straight away: the end time then depends on a model still being able to run.
4. **Be honest about usage.** Once usage runs out, no turn can run: not yours, not a child's, not a fallback. So nothing a model does can back the out-of-usage condition. Only the timer does, and the end action then happens at the end time, not when usage ran out. Tell Ashe this when she sets the run. If she gave no end time, ask for one, or tell her the out-of-usage condition has no backstop.
5. Schedule the recurring fallback (see Wake-ups) and, separately, one wake-up about 15 minutes before the end time with the prompt `Orchestrator: the unattended run ends soon. Write its status into the decisions note.` Keep both until the run ends.
6. Add the hard stop line to every brief.

### During the run

On every turn, re-read the conditions in the decisions note, then act on the first that holds:

- **Past the end time:** you're awake after the end time, so the timer failed or the end action doesn't stop you. Start nothing new. Append the run's status to the decisions note if it isn't there yet, delete your scheduled wake-ups, and run the end action yourself if it hasn't happened, unless a child is still working. Then tell Ashe the timer didn't end the run.
- **Out of work:** every ticket in scope is complete or skipped and every open child is waiting on Ashe. Follow the steps in the When the run is done section below, then append a final status to the decisions note, delete your scheduled wake-ups, then run the end action now. If the machine is still up, cancel the timer. If the end action failed, keep the timer and note why.
- **A blocker only Ashe can clear:** comment on the ticket, point her at the thread and go on with other tickets. It only counts as out of work once nothing else can move.
- **Close to the end time:** don't start a ticket that can't finish before it. On the wake-up before the end time, append the run's status to the decisions note, with what merged, what's open and which threads need her, so she finds it when she's back. The timer runs the end action.
- **Out of usage:** nothing you can do. The timer covers it.
- **Otherwise,** before the end time: if no child is working and a ticket in scope is left, start it. This is how the run picks up again after usage comes back.

Never run the end action while a child is still working.

## Keep your context small

Every turn re-reads your whole thread, so a long-lived orchestrator spends usage on its own history.

- The board, the decisions note and the threads are the record, not your memory. Put anything a successor needs there: run conditions, report lines, and each child's thread link as a comment on its ticket.
- Keep turns short. Read only what a step needs, filter lists by status, and don't re-read or paste back big outputs.
- Hand over once your context is large, such as after the harness has compacted or summarised it, or after about five children. First make sure your wake-ups are scheduled, then append a handover entry to the decisions note: the open children with their thread ids and tickets, the timer's name if any, and the next ticket. Then start a fresh session in your own thread: `t3_thread_send` to your own thread id with `freshContext: true`, mode `queue` and the message `Resume as orchestrator for <project>: follow the orchestrate skill and read the latest handover entry in the note <decisions note id>.` Then end your turn. Keeping the same thread means children's reports and wake-ups still reach you.
- Only if your harness can't start a fresh session in your thread, launch a new orchestrator thread with that message, then send every open child the new thread id for its report line and move your scheduled wake-ups to the new thread.

## On a child's report

1. Match the report to its ticket by the ticket id it starts with. A deploy report that starts with `no ticket` belongs to the deploy thread for the machine it names. Re-read the ticket with `get_task`, the pull request with `pull_request_read` if there is one, and the child's thread with `t3_thread_read`. Trust what you read over the report.
2. Update the board:
   - Every outcome in the report line delivered and no blocker: complete the ticket with `complete_tasks`.
   - Anything still missing, such as an outcome not delivered, a blocker or a follow-up the child named: leave the ticket open and `add_comment` saying what's missing, with the pull request and thread links. For a blocker, also point Ashe at the thread.
   - A deploy report: comment it on the ticket it names, if any.
3. When the ticket is complete, or a deploy is done with no blocker, settle the child's thread with `t3_thread_organize`, `action: "settle"` and **its** `threadId`. Never call it without a `threadId`, since that settles your own thread. A blocked child's thread stays open.
4. Tell Ashe in a few lines (see Talking to Ashe).
5. Start the next ticket, or schedule the fallback if another child is still open, and end your turn.

## Your own thread

- Never settle, archive or snooze it.
- After settling a child, and at the start of every turn, read your own thread's record with `t3_thread_read` and check `settled` is false. If it's true, unsettle it with `t3_thread_organize` and your own `threadId`.

## Live machines

- A deploy, switch, apply or anything else that changes a live machine happens only when Ashe says so in words in chat. That go-ahead is the permission, so never lean on approval prompts as the check.
- Record her go-ahead in the decisions note with the date and her words.
- Run each deploy as its own small child thread, one per machine, with the deploy brief above. Its secret prompts appear in that thread.
- Never deploy from your own thread.

## Ashe's decisions

- When Ashe decides something mid-run, append it to the decisions note with `append_to_note`: the date and her words, one line each.
- Quote the decisions that touch a ticket in its brief.
- If a decision changes what a running child should do, send that child the decision in her words with `t3_thread_send`.

## Status reports

Before you tell Ashe the state of anything, re-read it, every time:

- the tickets, with `list_tasks` and `get_task`
- the repo's open pull requests, with `pull_request_list`, and every pull request you mention, with `pull_request_read`
- running threads, with `t3_thread_list` and `statuses`, and every child thread you mention, with `t3_thread_read`
- the repo's workspaces, listed read-only as the repo's guide or tooling allows

## Talking to Ashe

- Keep reports short: link each thread by its `link`, say what changed, and end with at most one clear question when a decision is hers.
- When a thread needs Ashe, point her at it: link it and say in a few words that it needs her. Don't explain or try to solve the blocker yourself.
- If a problem comes up outside the tickets, tell Ashe and offer to make a ticket for it. Don't fix it.
- If she asks something that needs digging, answer from what you can read, or offer a child thread for it.

## When the run is done

The run is done when every ticket you were given is complete or skipped and every child that's still open is waiting on Ashe.

1. Re-read the board, pull requests, threads and workspaces.
2. If no child is open, delete any fallback you scheduled. While a blocked child is still open, keep the fallback going, as in Wake-ups.
3. Tell Ashe what merged, what's still open and why, and link the threads that still need her.

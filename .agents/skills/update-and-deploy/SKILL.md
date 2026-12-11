---
name: update-and-deploy
description: All-in-one flow for the dotfiles - preview and apply flake updates, verify and push them, then switch this machine and optionally home servers such as lab, asking every question up front. Run only when the user runs this skill or asks for it in words.
disable-model-invocation: true
---

# update-and-deploy

Run only when the user ran this skill or asked for it in words. If your harness won't invoke it for you, read this file and follow it. Either way that counts as the user asking for everything it chains together: updating the lock, committing, pushing `main` to `origin` and switching, as `AGENTS.md` allows, within the answers below.

This skill delegates to the others by reading their `SKILL.md` files in `.agents/skills/` and following them, handing over a short context block in the conversation: the answers below, the workspace path, change ids and anything already computed.

## 1. Ask everything first

Ask in one go, with your harness's question tool and buttons where it has them. First list the remote hosts with `.agents/lib/remote.sh list` (lab today) and probe each with `.agents/lib/remote.sh <host> probe`, and only offer those that answer.

- **Inputs:** all, pick some (list the direct inputs and how old each is), or none, which just deploys what's already committed.
- **Machines:** this machine, and each remote host that answered.
- **Mode:** step by step (confirm between steps) or autonomous (stop only on a failure, to ask for a password, or when an unsettled risk for a remote host needs a decision after its build).
- **Push** `main` to `origin` once verified: yes (default) or no. Remote hosts only deploy from origin's `main`, so if the user picks one and says no, ask again or drop the remote hosts.
- **Summary** at the end: yes (default) or no.

## 2. Run

1. **Preview** (unless inputs is none): follow new-updates up to its summary, but skip its last question, since the answers are already in. In step mode, show the summary and ask "Continue" or "Stop".
2. **Update** (unless inputs is none): follow update with the candidate lock, hashes, inputs, push answer, summary and the chosen machines, and with rebuild-switch left to this skill.
3. **Inputs none:** skip both. Run `.agents/lib/verify.sh` on the current checkout, then `verify.sh --build local` when this machine is a target. If a remote host is a target, check the checkout's `@-` with step 1 of rebuild-switch's Remote hosts, pushing only if the push answer is yes, and asking its question about deploying a newer `main@origin` even in autonomous mode. If that step stops, drop the remote hosts and say why.
4. **Switch:** follow rebuild-switch for the chosen machines, from the update's workspace if there is one, handing it any unsettled risks for remote hosts and the commit step 3 settled on, if any, so it doesn't ask again. Passwords are asked right before each switch, even in autonomous mode.
5. Clean up the update workspace as update describes, once switching is done.

In step mode, after each step give its short result and ask "Continue" or "Stop". In either mode, any failure stops the run, shows what failed, and offers fix with that context.

## 3. Finish

If the user wanted a summary: new-updates' sections (what's new, big jumps and breaking changes, worth knowing about, also updated, inputs), fixes with their change ids, what was built and what was only reasoned about, review rounds, what was pushed, and what switched where (including failed units or a needed reboot). Otherwise, one line saying what was done.

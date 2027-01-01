---
name: full-update
description: All-in-one flow for the dotfiles - preview and apply flake updates, verify them, switch this machine to try them, then take them into main and optionally switch home servers such as lab once the user is happy. Run only when the user runs this skill or asks for it in words.
disable-model-invocation: true
---

# full-update

Run only when the user ran this skill or asked for it in words. If your harness won't invoke it for you, read this file and follow it. Either way that counts as the user asking for everything it chains together: updating the lock, committing it to `dev` and switching this machine, within the answers below. The pull request into `main` waits for the user's yes after that.

This skill delegates to the others by reading their `SKILL.md` files in `.agents/skills/` and following them, handing over a short context block in the conversation: the answers below, the workspace path, change ids and anything already computed.

## 1. Ask what you can first
Ask in one go, with your harness's question tool and buttons where it has them. First list the remote hosts with `.agents/lib/remote.sh list` (lab today) and probe each with `.agents/lib/remote.sh <host> probe`, and only offer those that answer.

- **Inputs:** all, pick some (list the direct inputs and how old each is), or none, which just deploys what's already committed.
- **Machines:** this machine, each remote host that answered, and `suzuka` once lab's `edge-tunnel` is on, since it faces the internet and only gets updates this way. Say that remote hosts deploy only `main`, so they switch last, after the user has agreed to the pull request.
- **Mode:** step by step (confirm between steps) or autonomous (stop only on a failure, to ask for a password, to ask about `main`, or when an unsettled risk for a remote host needs a decision after its build).
- **Summary** at the end: yes (default) or no.
- **Dropped changes:** when this machine is a target, list the main checkout's unpushed changes that the switch would leave out. For an update that's `jj log -r '::default@ ~ ::(main@origin | dev) ~ empty()'` (without `dev` when there's none), since it switches from a fresh workspace on `dev`, and for inputs none it's the list from the switch skill's step 1 against `$REPO`, which you pick now as that skill says. If there are any, ask whether to switch anyway, which drops them from this machine until a later switch includes them, or leave this machine out.

## 2. Run

1. **Preview** (unless inputs is none): follow whats-new up to its summary, but skip its last question, since the answers are already in. In step mode, show the summary and ask "Continue" or "Stop".
2. **Update** (unless inputs is none): follow update with the candidate lock, hashes, inputs, summary and the chosen machines, and with switching left to this skill.
3. **Inputs none:** skip both. With the `$REPO` picked in step 1, run `.agents/lib/verify.sh -C "$REPO"`, then `verify.sh -C "$REPO" --build local` when this machine is a target. If a remote host is a target, check `$REPO`'s `@-` with step 1 of the switch skill's Remote hosts, asking its question even in autonomous mode. If the user skips the hosts there, drop them and say why.
4. **Switch this machine**, if chosen: follow the switch skill, from the update's workspace if there is one and from step 3's `$REPO` otherwise, handing it the dropped-changes answer, if any, so it doesn't ask again. Passwords are asked right before each switch, even in autonomous mode.
5. **Ask about `main`** (unless inputs is none), as update's step 10 says, even in autonomous mode. If the user keeps the update on `dev`, leave the remote hosts out and say they can switch once it has merged.
6. **Switch the remote hosts and `suzuka`**, if chosen: `suzuka` goes by its own section of the switch skill, on `dev` too. For the others, follow the switch skill with any unsettled risks, and `main@origin` as the commit after an update, or the commit step 3 settled on. When the pull request hasn't merged yet, wait for it if your harness can watch it, otherwise say they can switch once it merges.
7. Clean up the update workspace as update describes, once switching is done. Remove any workspace made in step 1 for the switch that's still there, also when the run stops early.

In step mode, after each step give its short result and ask "Continue" or "Stop". In either mode, any failure stops the run, shows what failed, and offers fix with that context.

## 3. Finish

If the user wanted a summary: whats-new's sections (what's new, big jumps and breaking changes, worth knowing about, also updated, inputs), fixes with their change ids, what was built and what was only reasoned about, whether it's still on `dev` or merged into `main`, and what switched where (including failed units or a needed reboot). Otherwise, one line saying what was done.

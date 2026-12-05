---
name: update
description: Update the dotfiles' flake inputs (all, or the named ones), check every configuration still evaluates and build what's at risk, commit with jj and push main to origin once verified. Run only when the user explicitly runs or asks for this skill.
disable-model-invocation: true
---

# update

Run only when the user ran or asked for this skill, or a skill they ran handed over to it. That counts as the user asking to update `flake.lock`, commit, move `main` and push to `origin`, as `AGENTS.md` allows. Follow `AGENTS.md` and `docs/` throughout: they win over anything here.

Scripts live in `.agents/lib/` of the checkout you started in. Call that `$LIB`. Pass the workspace with `-C` to the scripts that take it (`verify.sh`, `pkg-diff.sh`, `discover.sh`, `outputs.sh`, `switch.sh`), and run every other command from inside it (`cd <workspace> && ...`). Shell variables and `cd` may not carry over between your commands, so substitute literal paths for `$LIB`, `$REPO`, `$WS` and the like.

## Inputs from a caller

A caller (new-updates or update-and-deploy) may hand over: inputs to update, a candidate lock path with the `flake.nix` and `flake.lock` hashes it was resolved from, a summary already made, push yes or no, the machines that will be switched afterwards, and whether to run rebuild-switch afterwards. Without a caller: update all inputs unless the user named some, and push once verified unless the user said not to.

## Steps

1. **Workspace.** Make a fresh workspace on origin's `main` so the user's checkout and any parallel work stay untouched: `WS=$($LIB/workspace.sh new update)`. It fetches `origin` first. In the workspace, check that local `main` equals `main@origin` (`jj log -r 'main@origin..main'` is empty). If not, stop, show those commits and ask.
2. **Lock.** If a candidate lock was handed over and `sha256sum flake.nix flake.lock` in `$WS` match the hashes it was resolved from, copy it to `$WS/flake.lock` so the commit matches what the user previewed. Otherwise run `nix flake update [inputs...]` in `$WS`, and if there was a preview, say it was resolved again.
3. **Summary.** Write the old lock to a temp file (`jj file show -r @- flake.lock`), then run `lock-diff.sh`, `pkg-diff.sh --old <old> --new flake.lock` and `discover.sh --old <old> --new flake.lock` as new-updates does. Reuse the handed-over summary instead if the lock is the same.
4. **Describe the lock change:** `jj describe -m "flake: Update inputs"`, or `flake: Update <input>, <input>` for named inputs, with a body of past-tense bullets for the most notable version bumps (at most about 10). Then `jj new` for any fixes.
5. **Verify** as "After a flake update" in `docs/testing.md` says. Start with `$LIB/verify.sh -C "$WS"` (flake check, every eval, cache check, no builds), read the risk from its output and the step 3 summary, then build what's at risk with `$LIB/verify.sh -C "$WS" --build <names>`, which skips the checks already done. Add `local` to that list when this machine will be switched afterwards. Builds can take a long time after a nixpkgs bump, so run them in the background if your harness kills long commands. Keep a list of what was built and why, what was only reasoned about, and any lab risk that's still unsettled.
6. **Fix failures** with the steps in `.agents/skills/fix/SKILL.md`, except its review gate: this skill reviews everything once in step 7. Each fix is its own change on top of the lock change (`<area>: Fix ...`). Never pin, revert or override an input without asking the user. Re-run `verify.sh`, then `verify.sh --build` with the builds that failed and whatever the fixes reach, until both pass. If it can't be made to pass, stop: don't push, report what's broken and offer to keep going with fix.
7. **Review:** the implementation gate from `docs/reviewing.md`, once for the whole stack: one reviewer gets `jj show` of every change, the lock change included.
8. **Commit:** every change is described and `@` is a fresh empty change on top, so `@-` is the tip of the work. Run `jj new` if the last fix is still in `@`.
9. **Push**, only if verification passed and the push answer is yes: show `jj log -r 'main@origin..@-'`, then `jj bookmark set main -r @-` and `jj git push --remote origin -b main`. Never push after a failed verification.
10. **Report** in chat, in new-updates' format: what's new, big jumps and breaking changes, worth knowing about, also updated and inputs. Add the fixes made (change ids and one line each), what was built and why, what was only reasoned about, unsettled lab or darwin risks, the review rounds with dismissed findings and their reasons, and the push result. Say that `~/.dotfiles` itself wasn't moved: if `main` was pushed, the user can `jj new main` there when convenient, and if not, give the tip change id so they can find the work.
11. **Next:** if a caller said it handles switching itself (update-and-deploy does), hand back `WS`, the tip change id and any unsettled lab risks, and skip this step and the next: the caller switches and cleans up. If the caller asked for rebuild-switch, read `.agents/skills/rebuild-switch/SKILL.md` and follow it with `WS` as the repo and the unsettled lab risks. Otherwise offer it with buttons: "This machine", "This machine and lab" or "Not now", and hand rebuild-switch the unsettled lab risks too.
12. **Clean up** once the switch is done or declined: `$LIB/workspace.sh remove "$WS"`. The commits stay in the repo. Keep the workspace only if work in it isn't described yet, and say where it is.

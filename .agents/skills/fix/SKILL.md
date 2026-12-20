---
name: fix
description: Find out why a dotfiles configuration fails to evaluate, build or switch and make the smallest change that gets it working again, without touching flake inputs unless the user agrees. Use when an eval, build, nh switch or service activation in this repo is broken.
---

# fix

Getting back to a working state is the only goal: no refactors, no cleanups, no unrelated improvements. Follow `AGENTS.md` and `docs/`.

You may be handed a context block from another skill (what ran, the failing command, a log excerpt, the change id and the workspace path). Work in that workspace if one is given, or in the one you're already working in (`cd "$WS" && ...`, scripts with `-C "$WS"`). If you have neither, or were given the main checkout `~/.dotfiles` itself, reproduce there, then make your own workspace for the fix as `docs/agent-workspaces.md` says, based on the change that fails (usually `--base default@-`). If the failure comes from uncommitted edits in `~/.dotfiles`' `@`, ask the user whether to fix them there instead, and if they say no, stop and report the cause. Scripts live in `.agents/lib/` of the checkout you started in (`$LIB`). Shell variables and `cd` may not carry over between your commands, so substitute literal paths for `$LIB`, `$REPO`, `$WS` and the like.

## Steps

1. **Reproduce.** Run `jj st`, then the narrowest command that shows the failure: the failing output's eval (`docs/testing.md` has the commands), then its build. If it doesn't reproduce, say so and stop.
2. **Find the cause.** Read the whole error, not just its last line. Look at the module or option it points to. After an update, check the lock diff and nixpkgs for renamed, removed or broken packages and options (`nix eval` the option or package, or read the nixpkgs or home-manager source in the store). Say the cause in one or two sentences before changing anything.
3. **Make the smallest change** that fixes it, in the module or host it belongs to, following the repo's style and comment rules.
   - Never update, pin, revert or override flake inputs or `flake.lock` without asking. If the cleanest fix is one of those, offer the choices with buttons, for example "Pin <input> to its previous rev", "Override just <package>" or "Leave it broken for now".
   - If no small fix exists (an upstream package is broken for everyone, for instance), stop and explain the options rather than forcing one.
4. **Check it.** Run the narrow command again, then `$LIB/verify.sh -C <repo>` for the checks, and `$LIB/verify.sh -C <repo> --build <names>` for the outputs that failed and whatever the fix reaches, as `docs/testing.md` says. Use `--only` on the checks for a quick re-check, but run them without `--only` before handing back. Format touched Nix files with `nix run --inputs-from . nixpkgs#nixfmt -- <files>`.
5. **Review:** agents don't review the fix's code, since Mira reviews it on the pull request. When the fix followed a plan, pass the conformance gate from `docs/reviewing.md`, unless a calling skill says it checks the whole stack itself.
6. **Hand back** to the caller or the user: what broke, why, what changed, the change id, the workspace holding it, and what was verified. Keep a workspace you made when a caller will switch from it, and otherwise remove it and give the commands that bring the fix in, as `docs/agent-workspaces.md` says.

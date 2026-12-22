---
name: testing
description: Test a dotfiles change before handing it back - what it reaches, the eval and build commands, verifying a flake update, and comparing refactors that should change nothing. Use before handing back any change, and when a skill asks you to verify.
---

# testing

Test a change by evaluating every configuration it reaches and building every x86_64-linux one it reaches. A change isn't ready to hand back until this passes. A change that reaches no configuration, such as one to docs, needs no build. A change that only touches `flake.lock` follows [After a flake update](#after-a-flake-update) instead. Keep the commands you ran and the `result:` lines or errors they gave, since the pull request's description carries them as evidence.

## What a change reaches

- Every configuration imports every module of its kind, so a module change means evaluating all NixOS or all home configurations and building the ones that enable it.
- A host file reaches only that host. A `lib` change reaches everything.
- Few configurations use `packages`: mira comes through the mira module, fluxer-canary through the fluxer module, and ladybird is listed in a home configuration. Test a package change by building it directly, plus each configuration that uses it (`git grep` the package or its module's `enable` in `nixos/configurations` and `home/configurations`).
- `.agents/lib` reaches no configuration but still needs testing. Lint changed scripts with `nix run --inputs-from . nixpkgs#shellcheck -- -x <scripts>` from `.agents/lib`, so `source common.sh` resolves. Its `.nix` files are only loaded by the scripts, so test one by running a script that loads it, and format it like any Nix file. Then run what you changed, except that commands that switch, push, need sudo or change a remote host (such as `remote.sh <host> sync` and `remote.sh <host> build`) only run when the user asks. The rules for editing the scripts are comments in `common.sh`.
- Scripts in `.agents/lib` end with one `result:` line, so read that line rather than cutting their output with `tail`. They exit 0 when everything passed, 1 when what they checked failed or was refused, 2 on a usage or tool error, and 3 or more as their usage line says. The ones that build take the shared build lock themselves, so never wrap them in `flock`. Their logs and scratch files go in a run dir under `~/.cache/dotfiles-agents`, pruned after 3 days.

## Commands

Run these in the checkout being tested, which for your own work is your workspace, as [agent workspaces](../../../docs/agent-workspaces.md) says.

- Eval a host: `nix eval .#nixosConfigurations.<host>.config.system.build.toplevel.drvPath`
- Eval a home: `nix eval '.#homeConfigurations."<name>".activationPackage.drvPath'`
- Build hosts, homes and packages: `.agents/lib/verify.sh --build <names>` only evaluates and builds those, one at a time under the shared build lock, so use it rather than `nh … build` or `nix build`. Names are comma-separated outputs, `local` (this machine's) or `all` (every output for this machine's system). Add `--list` to print the names it would build and stop. Naming a configuration for another system just notes that it was skipped.
- Quick check: `.agents/check` checks the descriptions of the changes since `--from` (by default where `@` forked from `trunk()`) against the commit message rule, leaving out changes already on `trunk()`, merges and empty undescribed changes. When files changed it checks the lines they add, but not lines moved from elsewhere in the diff, against the one-line Markdown rule and the comment rule in Nix and shell files, failing on wrapped paragraphs and list items and on comments ending in a full stop and warning on semicolons, comments over several lines and full stops inside Nix strings or heredocs. It also fails on any mention, anywhere outside the configurations folders, of a user named in `home/configurations`, a git remote's host or a gendered pronoun. It then evaluates every output and runs `nixfmt --check` on the changed Nix files. The agents module's Stop hook runs it after a turn that edited the repo. It never builds a configuration, so it doesn't replace the builds above.
- Checks: `.agents/lib/verify.sh` runs `nix flake check`, evaluates every configuration and lists what would build locally, without building anything.
- Long test matrices: put them in a script file in your scratch directory and run the file, so the commands the user sees stay readable.

Darwin configurations can't be built here, so only eval them. The package diff in a build's log compares against this machine, so `verify.sh` only writes it for this machine's outputs. Builds run one at a time to keep memory free, even across workspaces, which `verify.sh` sees to.

Warnings that were already there aren't failures, so compare the output before and after the change.

## After a flake update

An update touches every configuration, but building all of them mostly rebuilds the same modules several times. Verify by judgement instead: eval everything, read what's changing, and build only where the risk is.

1. **Always** run `verify.sh` with no `--build`. It runs `nix flake check --no-build` and evaluates every configuration's drvPath (flake check alone doesn't catch everything in either kind). It also does a cache check: a dry run of each output, darwin ones included, listing derivations that are neither in a binary cache nor in this store, with trivial glue filtered out. Something real in that list may have failed on Hydra, or is built from source by a flake input or an override. The cache check only informs: a `cache ?` line (a dry run that failed) doesn't fail the run, and a sudden huge count can mean a binary cache was unreachable.
2. **Read the risk** from `update-report.sh`'s report (inputs, packages and modules) and the cache check. Signals: non-glue derivations that would build here, major or breaking version jumps in things the configs run, options removed or renamed in enabled modules, home-manager news about breaking changes, and flake inputs that build from source.
3. **Build only what the signals point at**, with `verify.sh --build <names>` (this skips the checks step 1 already ran), covering each module or package once. Linux configurations share modules, so a module that built for one doesn't need building again for another unless the change depends on host-specific settings.
4. **This machine:** when it's about to be switched (full-update says so), build it during verification with `--build local`. The switch reuses the build, and a broken build is caught before the pull request is opened. Otherwise build it only when a signal points at it. A plain update opens its pull request before it offers a switch, so a broken build for this machine could still reach origin then. The cache check makes that unlikely, and the switch builds before activating anything.
5. **Home servers** need a thorough look before they switch. Read the release notes of their services that jump a major version or flag breaking changes, and check option changes in the modules they enable. If a risk still isn't settled, build the server locally before opening the pull request (`--build <host>`), and record the risk so the switch can be held. The switch skill also builds each server on itself before every switch.
6. **Darwin configurations** can't be built here, so eval and the cache check are as far as it goes for them. Name darwin-only risks in the report.
7. **`packages`** other than ladybird, mira and fluxer-canary (firebot, caddy-ca) aren't used by any configuration, so they get eval and the cache check, and are built only when what they're built from changed in a way that looks risky, or when the user asks. ladybird builds from source whenever its input or nixpkgs moves, which takes a long time, and a new upstream commit can break its `--replace-fail` substitutions or dependency list, so build it with a home configuration that uses it when either moved. mira builds from the mira-t3 input, its npm dependencies and its test suite, so build `mira` when that input or nixpkgs moved, since a new commit can change its `npmDepsHash` or break a test. fluxer-canary repackages the AppImage its input's manifest names, so build it with a home configuration that uses it when that input moved, since a new release can rename what its `--replace-fail` substitutions and icon paths expect.
8. **`ai`** holds skills for every agent, so when it moved, read the ones it added or changed and build a home configuration that enables `agents`.
9. **Report** what was built and why, what was only reasoned about, and any unsettled home server or darwin risks.

## Refactors that should change nothing

When a change is meant to keep behaviour the same (moving options, splitting modules, renaming files), show that it does by comparing before and after, as well as the normal eval and build.

- Values: `.agents/lib/compare.sh --from <rev> [--to <rev>] <attr>...` evaluates each flake attr at both revisions and prints a diff of `path = value` lines, or `same`. `--to` defaults to `@`. Attrs are flake paths such as `nixosConfigurations.<host>.config.sops.templates` or `'homeConfigurations."<name>".config.programs.git.settings'`. Options that throw when read, such as removed ones, show as `<error>`. Pass `--apply '<nix function>'` to pick out part of a value. Functions show as `<function>`, and whole package sets are too big to compare, so pick values inside them.
- Whole configurations: `.agents/lib/compare.sh --from <rev> [--to <rev>] --toplevel <config>...` compares each configuration's full derivation closure, hosts and homes alike, and names the derivations that really changed. Run it for every configuration the change reaches.
- Both replace what changes with every commit (the flake's own store path, rev, narHash and dates). Values compare store paths by name only, since anything built from the flake gets a new hash every commit, so `same` there doesn't cover what a path contains: `--toplevel` does. They exit 1 when something differs and 2 on an error. They warn when `flake.lock` differs between the revisions, since input changes then show too.
- Never compare values that hold secrets. sops attrs and template content are safe, since they only hold paths and placeholders.
- Two limits: a file read through a `${self}/...` string shows as `<self>/...`, so changes to its content are hidden (files copied with `./file` show), and `--toplevel` can't see a derivation switch to another same-named derivation that was already in the closure.

---
name: whats-new
description: Preview what `nix flake update` would bring to these dotfiles without touching flake.lock - new features in the programs the user uses, breaking changes and big version jumps, and home-manager news and option changes. Use when the user asks what's new, what an update would change, or about new versions of a program they use.
---

# whats-new

Read-only preview of a flake update. `flake.lock` must stay byte-identical: never run `nix flake update` without `--output-lock-file`, and never `nix flake lock`.

The point is telling the user what they'll notice after updating: new features in the programs they use. Version numbers only matter when they're significant (a major jump, a breaking change, a new kernel).

Scripts live in `.agents/lib/` of the checkout you're in. Call that `$LIB` and the repo root `$REPO`. They print Markdown and progress on stderr. Shell variables and `cd` may not carry over between your commands, so substitute literal paths for `$LIB`, `$REPO`, `$WS` and the like.

## Steps

1. Run `jj st`, then `sha256sum flake.nix flake.lock` and keep both hashes.
2. Run `$LIB/update-report.sh -C "$REPO"`, adding `--inputs <a,b>` only if the user named inputs. It takes about a minute, so run it in the background if your harness kills long commands. It resolves a candidate lock into its run dir without touching `flake.lock`, then prints the inputs that move (with dates and compare links), the package versions that change per configuration (NixOS rows include services' packages and the kernel), and home-manager news that applies, options added or removed in modules the configs enable, and modules added or removed. Its `result:` line names the saved report, the candidate lock and the `flake.nix` and `flake.lock` hashes it was resolved from. Keep its output.
3. **Find what's new in the programs the user uses.**
   - **Which programs:** package diff entries that a config actually turns on. That means programs with a module in `home/modules` or `nixos/modules` that a config enables, packages listed directly in host files (`home.packages` in `home/configurations/*.nix`, `environment.systemPackages` in `nixos/configurations/*/`), and services enabled on home servers such as lab. Put GUI apps and fast-moving AI tools (agents, editors, browsers, chat apps) first, then lab services with a web UI. Libraries, CLI plumbing and point releases of system components only count when they break something.
   - **Where the notes are:** read the package's `meta.changelog` or `meta.homepage` against the candidate lock, through the config that installs it: `nix eval --no-write-lock-file --reference-lock-file <candidate lock> --raw '.#homeConfigurations."<name>".pkgs.<attr>.meta.changelog'`, or `nixosConfigurations.<host>.pkgs` for system packages. Use it to find the project, since it can name an old release (t3code's does). Then fetch the notes for every stable release from the old version to the new one, skipping nightlies and pre-releases. For GitHub, make one `releases?per_page=100` call per repo and take the releases between the old and new tags by their position in the list. Some projects keep notes in a `CHANGELOG.md` instead (claude-code does). If there are no public notes, say so in one line.
   - **Tools:** prefer `gh api` when it's installed and authenticated. Otherwise use `curl`, which gets 60 GitHub calls an hour. `gh` may be missing, and so are `jq` and `python3` (run them with `nix run nixpkgs#<pkg> -- …`).
   - **Keep context small:** pull out headings and first-level bullets about new features, and skip fix lists unless a fix is notable.
4. Present it in chat (see Format), then confirm `flake.lock`'s hash still matches.
5. Offer the next step, with your harness's question tool and buttons where it has them:
   - Ask about a specific package: answer with its changelog for the exact version range.
   - Show the full version table.
   - Optional research: look through the added modules and the new nixpkgs packages that resemble what the user runs, read their descriptions and upstream pages, and suggest a few worth trying, each with one line on why and the option or package to use. Only when asked.
   - "Update and open a pull request once verified", "Update without a pull request", "Update only some inputs" or "Not now".
6. On an update choice, read `.agents/skills/update/SKILL.md` and follow it, handing over: the candidate lock path, the `flake.nix` and `flake.lock` hashes it was resolved from, the inputs, the pull request answer, and the summary you already made.

## Format

Lead with one line: how many inputs moved, and which programs the user uses got something new. Then:

- **What's new:** one short heading per program the user uses, with old → new after it, then 2 to 5 bullets of features they'll see. Put this machine's programs first (`$LIB/outputs.sh --local`), then the home servers' (such as lab), then other machines'. Never fold a program the user uses into a catch-all row.
- **Big jumps and breaking changes:** major versions, migrations, config or data changes, a new kernel (a reboot is needed), and anything the user has to act on. Say when there's nothing.
- **Worth knowing about:** home-manager news and option or module changes that matter for this setup, rewritten in plain words. Drop noise such as renames, and say when nothing stands out.
- **Also updated:** one line of the other programs' names, without versions. Say the full table is available.
- **Inputs:** one line with how many moved, plus only the oddities: big jumps, inputs added or removed, and changed sources. Say the table with compare links is available.

Keep it skimmable: no hard-wrapped lines, no walls of text.

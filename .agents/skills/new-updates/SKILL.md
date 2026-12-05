---
name: new-updates
description: Preview what `nix flake update` would bring to these dotfiles without touching flake.lock - which inputs move, which programs change version on which machines, home-manager news and option changes, and release-note highlights. Use when the user asks what's new, what an update would change, or about new versions of a program they use.
---

# new-updates

Read-only preview of a flake update. `flake.lock` must stay byte-identical: never run `nix flake update` without `--output-lock-file`, and never `nix flake lock`.

Scripts live in `.agents/lib/` of the checkout you're in. Call that `$LIB` and the repo root `$REPO`. They print Markdown and progress on stderr. Shell variables and `cd` may not carry over between your commands, so substitute literal paths for `$LIB`, `$REPO`, `$WS` and the like.

## Steps

1. Run `jj st`, then `sha256sum flake.nix flake.lock` and keep both hashes.
2. Resolve the candidate lock into a scratch dir: `tmp=$(mktemp -d)`, then `nix flake update [inputs...] --output-lock-file "$tmp/flake.lock"`. Name inputs only if the user did.
3. Run these and keep their output (they take about a minute, so run them in the background if your harness kills long commands):
   - `$LIB/lock-diff.sh flake.lock "$tmp/flake.lock"`: inputs that move, with dates and compare links.
   - `$LIB/pkg-diff.sh -C "$REPO" --new "$tmp/flake.lock"`: package versions that change, per configuration. NixOS rows include services' packages and the kernel.
   - `$LIB/discover.sh -C "$REPO" --new "$tmp/flake.lock"`: home-manager news that applies, options added or removed in modules the configs enable, and modules added or removed.
4. Pick a handful (about 5) of notable user-facing programs from the package diff: version jumps in things the user runs, not libraries or point releases of system plumbing. For each, fetch release notes with `curl` (GitHub releases API `https://api.github.com/repos/<owner>/<repo>/releases`, or the upstream changelog). The API allows 60 unauthenticated calls an hour, so don't fetch for everything. `jq`, `python3` and `gh` may be missing: use `nix run nixpkgs#jq --` if you need jq.
5. Present it in chat (see Format), then confirm `flake.lock`'s hash still matches.
6. Offer the next step, with your harness's question tool and buttons where it has them:
   - Ask about a specific package: answer with its changelog for the exact version range.
   - Optional research: look through the added modules and the new nixpkgs packages that resemble what the user runs, read their descriptions and upstream pages, and suggest a few worth trying, each with one line on why and the option or package to use. Only when asked.
   - "Update and push to origin once verified", "Update without pushing", "Update only some inputs" or "Not now".
7. On an update choice, read `.agents/skills/update/SKILL.md` and follow it, handing over: the candidate lock path, the `flake.nix` and `flake.lock` hashes it was resolved from, the inputs, the push answer, and the summary you already made.

## Format

Lead with one line: how many inputs moved and how many programs change. Then:

- **Programs:** a table of program, old → new, and machines, with this machine's configurations first (`$LIB/outputs.sh --local`). Leave out libraries and plumbing unless they're notable (kernel, systemd, nix itself). Mention that the full list exists rather than pasting all of it.
- **What's new:** 2 to 4 short bullets for each highlighted program, from its release notes.
- **Worth knowing about:** home-manager news and option or module changes that matter for this setup, rewritten in plain words. Drop noise such as renames, and say when nothing stands out.
- **Inputs:** a short table of moved direct inputs with how many days they move and their compare links. Summarise transitive ones in one line.

Keep it skimmable: no hard-wrapped lines, no walls of text.

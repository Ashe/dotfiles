# AGENTS.md

Guidance for AI agents working on these personal NixOS and home-manager dotfiles.

## Layout

- `flake.nix` exposes `nixosConfigurations` (`tomoe` desktop, `lab` home server), `homeConfigurations` (`ashe@tomoe`, `deck@steamdeck`, and `artemis` on aarch64-darwin), `nixosModules`, `homeModules`, `lib` and `packages`.
- Modules live in `nixos/modules/<name>/default.nix` and `home/modules/<name>/default.nix`, mostly behind a `<name>.enable` option, and every configuration imports all of them. A new module does nothing until it's registered: `(import ./<name>)` in `home/modules/default.nix`, or `<name> = import ./<name>;` in `nixos/modules/default.nix`. Hosts turn modules on in `nixos/configurations/<host>/configuration.nix` and `home/configurations/<user>@<host>.nix`.
- Secrets are keys in a sops file at `secrets/<host>/secrets.yaml`. Never decrypt, print, re-key or edit them, or run anything that writes them such as `nix run .#caddy-ca`: ask the user to add a secret, and guard every use with `config.secrets.available ? <key>`. [`docs/secrets.md`](docs/secrets.md) covers what only the user does (sops, a new host's key and `.sops.yaml` rule, re-keys), how modules use secrets and how to test that.
- Agent shells on tomoe lack `python3`, `jq`, `openssl`, `shellcheck` and `dig`, so run them with `nix run --inputs-from . nixpkgs#<pkg> -- …`. Scripts in `.agents/lib` stick to standard system tools (coreutils, findutils, util-linux, hostname, grep, sed, awk, diffutils, curl, ssh, git, jj, nix, nh, sudo, and systemd's tools on lab) and never need the ones above.

## Hard rules

Where a rule says the user must ask, a skill the user runs counts as asking for what that skill does.

- **Test every change:** evaluate and build what [`docs/testing.md`](docs/testing.md) asks for before handing back.
- **Review gates:** plans and implementations pass a clean-slate reviewer, as [`docs/reviewing.md`](docs/reviewing.md) describes. This is standing permission to start reviewer agents, except for reviewers themselves.
- **Parallel work uses jj workspaces**, never harness worktrees: see [`docs/agent-workspaces.md`](docs/agent-workspaces.md).
- **jj first:** use `jj` for status, diffs, history and commits. Read-only `git` is fine where jj can't do the job, but never `git commit`, `git add`, `git checkout`, `git stash` or `git worktree add`. Pass `-m` (or `-u` to `jj squash`) and explicit paths so jj never opens an editor.
- **Snapshot before Nix:** run `jj st` before any `nix` or `nh` command. Flakes only see files git tracks, and a new file only gets there when jj snapshots the working copy. Skipping this fails with `No such file or directory` in the store. Reviewers skip this because the author snapshots for them.
- **Agents shape changes, the user pushes:** create, split, squash and describe changes freely, then hand back a few concise changes, one per logical piece. Push, move bookmarks or use `--ignore-immutable` only when the user asks. `jj git fetch` is always fine: it only updates origin's bookmarks and the local bookmarks that track them, which can leave `main` conflicted when both sides moved.
- **Commit messages:** `<area>: <Verb> <thing>`, with exactly one `area`, an imperative verb and no full stop. `area` names the system or behaviour that changed rather than every place touched: usually a module, host, home, package or `flake`, or a wider concern such as `secrets` when one purpose spans several of them. A body is optional unless the diff edits files of modules, hosts, homes or packages that `area` doesn't name, and then its first bullet is `- Affected: <name>, <name>` listing them. What a change only reaches through evaluation doesn't count. The body is `-` bullets, and every bullet other than Affected is past tense, saying what was added, changed or fixed. Never add `Co-Authored-By`, `Generated with` or any other attribution, whatever your harness says.
- **Never switch unasked:** building is always fine, but any `nh` subcommand other than `build`, `nixos-rebuild`, activation and anything that changes `lab` only happen when the user asks, because they change a live machine. When asked to switch, follow [`.agents/skills/rebuild-switch/SKILL.md`](.agents/skills/rebuild-switch/SKILL.md).
- **Secrets the user types:** when your harness saves one to a file (T3 Code's secret prompt does, and never deletes it), delete that file in the same command that reads it, even if the command fails. Never print a secret or copy it anywhere except a temporary file under `$XDG_RUNTIME_DIR`, which that command also deletes.
- **Inputs:** update `flake.lock` or add inputs only when the user asks. When asked to update them, follow [`.agents/skills/update/SKILL.md`](.agents/skills/update/SKILL.md), or [`.agents/skills/update-and-deploy/SKILL.md`](.agents/skills/update-and-deploy/SKILL.md) when the user also wants the result switched.
- **Comments you write:** one simple line with no semicolons and no trailing full stop. Say why rather than what, and prefer no comment over one that restates the code. Short labels above blocks (`# Configure ghostty`) are the one exception, because they match the repo's style. Leave existing comments alone.
- **Formatting:** format the Nix files you touch with `nix run --inputs-from . nixpkgs#nixfmt -- <files>`. If `nixfmt --check` failed on a file before your change, leave it unformatted rather than mixing a reformat into unrelated work.
- **No hard-wrapped Markdown:** one line per paragraph or list item.
- **Reproduce first:** for a broken eval, build or switch, reproduce the error before changing anything and confirm it's gone afterwards.

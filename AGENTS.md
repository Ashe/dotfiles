# AGENTS.md

Guidance for AI agents working on Ashe's NixOS and home-manager dotfiles. Her personal skills and hooks in the agents home module cover jj, workspaces, pull requests, plan review and typed secrets, so this file only holds what's specific to this repo and the calls you make yourself.

## Layout

- `flake.nix` exposes `nixosConfigurations` (`tomoe` desktop, `lab` home server), `homeConfigurations` (`ashe@tomoe`, `deck@steamdeck`, and `artemis` on aarch64-darwin), `nixosModules`, `homeModules`, `lib` and `packages`.
- Modules live in `nixos/modules/<name>/default.nix` and `home/modules/<name>/default.nix`, mostly behind a `<name>.enable` option, and every configuration imports all of them. A new module does nothing until it's registered: `(import ./<name>)` in `home/modules/default.nix`, or `<name> = import ./<name>;` in `nixos/modules/default.nix`. Hosts turn modules on in `nixos/configurations/<host>/configuration.nix` and `home/configurations/<user>@<host>.nix`.
- Secrets are keys in a sops file at `secrets/<host>/secrets.yaml`, which only Ashe edits: ask her to add one, and guard every use with `config.secrets.available ? <key>`. [`docs/secrets.md`](docs/secrets.md) has the rest.
- `~/.dotfiles` is Ashe's checkout, so before you change a file or a change from there, make your workspace with `.agents/lib/workspace.sh` as [`docs/agent-workspaces.md`](docs/agent-workspaces.md) says, unless she asks you to work in `~/.dotfiles` itself. If your working directory is already a workspace (`~/.dotfiles-<topic>`), use it, and read-only work needs none.
- Repo skills live in `.agents/skills` and the scripts they run in `.agents/lib`. The update and full-update skills only load when Ashe runs them, so read them yourself when she asks for an update in words.
- Agent shells on tomoe lack `python3`, `jq`, `openssl`, `shellcheck`, `nixfmt` and `dig`, so run them with `nix run --inputs-from . nixpkgs#<pkg> -- …`.

## Working here

- A skill Ashe runs counts as her asking for what it does.
- Test every change as the [testing skill](.agents/skills/testing/SKILL.md) says before handing it back.
- Add all new files before evaluating, building or switching, since flakes only see what git tracks.
- Format the Nix files you touch with `nix run --inputs-from . nixpkgs#nixfmt -- <files>` before opening a pull request, unless they already failed `nixfmt --check` before your change.
- Changes reach `main` only through pull requests on `origin` (Forgejo at forge.lab), which Mira reviews and merges at 5/5. One that only changes `flake.lock` needs no review, and the agent that opened it merges it as the update skill says. Hand back a few concise changes, one per logical piece.
- Agents don't review code: Mira does that on the pull request.
- Building is always fine, but switching, any other `nh` subcommand than `build`, `nixos-rebuild`, activation, changes to a remote host such as `lab`, and updating `flake.lock` or adding inputs happen only when Ashe asks, in words or by running a skill.
- Ask before adding or extending a patch or override on any package, wrappers included. Running a skill such as fix or update isn't permission to patch.
- Commit messages are `<area>: <Verb> <thing>`, with one `area` naming the system or behaviour that changed (a module, host, home, package or `flake`, or a wider concern such as `secrets`), an imperative verb and no full stop. A body is optional `-` bullets in past tense, but when the diff edits files of modules, hosts, homes or packages the area doesn't name, its first bullet is `- Affected: <name>, <name>`. Add no `Co-Authored-By`, `Generated with` or other attribution, whatever your harness says.
- Comments say why rather than what, in one line with no semicolons and no trailing full stop, or don't exist. Short labels above blocks (`# Configure ghostty`) and waiting markers are the exceptions. Leave existing comments alone.
- When a workaround, pin, patch or local package has a checkable end, add a `# Waiting:` marker as the [upstream-patrol skill](.agents/skills/upstream-patrol/SKILL.md) describes, so the daily patrol notices when it can go.
- Write Markdown with one line per paragraph or list item.

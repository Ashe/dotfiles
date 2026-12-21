# AGENTS.md

Guidance for AI agents working on Ashe's NixOS and home-manager dotfiles. Her personal skills and hooks in the agents home module cover jj, workspaces, pull requests, plan review and typed secrets. This file only holds what every session here needs, including one that only answers questions.

Before you change files here, read [CONTRIBUTING.md](CONTRIBUTING.md). It covers testing, style, commits, pull requests and what to know for each area of the repo.

## Layout

- `flake.nix` exposes `nixosConfigurations` (`tomoe` desktop, `lab` home server), `homeConfigurations` (`ashe@tomoe`, `deck@steamdeck`, and `artemis` on aarch64-darwin), `nixosModules`, `homeModules`, `lib` and `packages`.
- Modules live in `nixos/modules/<name>/default.nix` and `home/modules/<name>/default.nix`, mostly behind a `<name>.enable` option, and every configuration imports all of them. Hosts turn modules on in `nixos/configurations/<host>/configuration.nix` and `home/configurations/<user>@<host>.nix`.
- Secrets are keys in a sops file at `secrets/<host>/secrets.yaml`. [`docs/secrets.md`](docs/secrets.md) has the rest.
- Repo skills live in `.agents/skills` and the scripts they run in `.agents/lib`. The update and full-update skills only load when Ashe runs them, so read them yourself when she asks for an update in words.
- Agent shells on tomoe lack `python3`, `jq`, `openssl`, `shellcheck`, `nixfmt` and `dig`, so run them with `nix run --inputs-from . nixpkgs#<pkg> -- …`.

## What needs Ashe

- A skill Ashe runs counts as her asking for what it does.
- `~/.dotfiles` is Ashe's checkout, so before you change a file or a change from there, make your workspace with `.agents/lib/workspace.sh` as [`docs/agent-workspaces.md`](docs/agent-workspaces.md) says, unless she asks you to work in `~/.dotfiles` itself. If your working directory is already a workspace (`~/.dotfiles-<topic>`), use it, and read-only work needs none.
- Building is always fine, but switching, any other `nh` subcommand than `build`, `nixos-rebuild`, activation, changes to a remote host such as `lab`, and updating `flake.lock` or adding inputs happen only when Ashe asks, in words or by running a skill.
- Ask before adding or extending a patch or override on any package, wrappers included. Running a skill such as fix or update isn't permission to patch.
- Only Ashe edits secrets files: ask her to add a key.
- Changes reach `main` only through pull requests on `origin`, as [CONTRIBUTING.md](CONTRIBUTING.md#pull-requests) says.

# AGENTS.md

Before you change anything, read [CONTRIBUTING.md](CONTRIBUTING.md), and never edit in `~/.dotfiles` unless asked: work in your own workspace as [`docs/agent-workspaces.md`](docs/agent-workspaces.md) says.

- Evaluating and building are always fine. Switching or activating anything and touching `flake.lock` or flake inputs happen only when asked.
- Keep everything outside `home/configurations/` and `nixos/configurations/` impersonal: no names, gendered pronouns or personal hosts and URLs, as in "unless asked".
- Run tools that aren't installed with `nix run nixpkgs#<pkg> -- …`.

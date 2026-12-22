# AGENTS.md

Ashe's NixOS and home-manager dotfiles. Before you change anything, read [CONTRIBUTING.md](CONTRIBUTING.md), and never edit in `~/.dotfiles` itself unless she asks: work in your own workspace as [`docs/agent-workspaces.md`](docs/agent-workspaces.md) says.

- Evaluating and building are always fine. Switching or activating anything, changing `lab` or any other remote host, and touching `flake.lock` or flake inputs happen only when Ashe asks.
- Run tools that aren't installed with `nix run nixpkgs#<pkg> -- …`.

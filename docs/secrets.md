# Secrets

How hosts get secrets and how agents work with them without ever seeing one.

## Where they live

- Each host with secrets has one sops file, `secrets/<host>/secrets.yaml`, with one value per top-level key. Keys are lowercase kebab-case, and an assertion fails eval if a top-level line isn't one.
- `.sops.yaml` lists who can decrypt each file: the host's own key (`ssh-to-age < secrets/<host>/key.pub`) and the admin age key on tomoe.
- A host points at its folder with `secrets.directory = "${inputs.self}/secrets/<host>";` in its configuration. `edge` uses a relative path instead, which copies only that folder, so the rest of the repo stays off a public machine.
- On the host, a key decrypts to `/run/secrets/<key>` and a template renders to `/run/secrets/rendered/<name>`.

## Only the user

Agents never run `sops`, decrypt, print, re-key or edit a secrets file, and never run `nix run .#caddy-ca`, which writes secrets. When a change needs a secret, tell the user the exact key names and what each value looks like, and they run `sops` on tomoe from the root of your workspace, or of `~/.dotfiles` when the user asked you to work there, since sops finds `.sops.yaml` and matches its rules from the current folder. Give them the whole command, such as `cd ~/.dotfiles-<topic> && sops secrets/<host>/secrets.yaml`. The same goes for a new host's `key.pub`, its `.sops.yaml` rule and its first `secrets.yaml`, and for a re-key when a file's recipients change. Run `jj st` in your workspace after the user adds files so the flake can see them, and keep them in your change.

## Using a secret in a NixOS module

- Only NixOS modules can use secrets: home modules have no `secrets` or `sops` options. `nixos/modules/secrets` already declares every top-level key of the host's file as `sops.secrets.<key>` with its `sopsFile` and `format`, so modules never add keys or set those two.
- A module that needs one key sets only what differs from the defaults (root, mode `0400`) on `sops.secrets.<key>`, such as `owner`, `group`, `mode` or `restartUnits`, and reads the file through `config.sops.secrets.<key>.path`.
- A file built from several keys, such as an environment file, is a `sops.templates.<name>` whose `content` uses `config.sops.placeholder.<key>` and is read through `config.sops.templates.<name>.path`. Homepage's module is an example.
- Set `restartUnits` on the secret or template when a service only reads it at start, so a changed value restarts the service.
- Guard every use with `config.secrets.available ? <key>`, or `lib.all (k: config.secrets.available ? ${k}) [ ... ]` for several, so the configuration still evaluates before the user has added the key.

## Testing

- Eval what the change set up: `owner`, `group`, `mode`, `restartUnits`, `path` and a template's `content`, which only holds placeholders.
- For a refactor, compare those values before and after with `compare.sh`, as [the testing skill](../.agents/skills/testing/SKILL.md#refactors-that-should-change-nothing) describes.
- After a remote host switches, the switch skill's health step shows services that failed or logged auth errors.

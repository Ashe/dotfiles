# Secrets

How hosts get secrets and how agents work with them without ever seeing one.

## Where they live

- Each host with secrets has one sops file, `secrets/<host>/secrets.yaml`, with one value per top-level key. Keys are lowercase kebab-case, and an assertion fails eval if a top-level line isn't one.
- `.sops.yaml` lists who can decrypt each file: the host's own key (`ssh-to-age < secrets/<host>/key.pub`) and the admin age key on tomoe.
- A host points at its folder with `secrets.directory = "${inputs.self}/secrets/<host>";` in its configuration. `suzuka` uses a relative path instead, which copies only its `secrets.yaml`, so the rest of the repo stays off a public machine.
- On the host, a key decrypts to `/run/secrets/<key>` and a template renders to `/run/secrets/rendered/<name>`.

## Changing secrets

Agents add, generate, replace, remove and re-key secrets when the user asks for it in chat, and never otherwise. They never see a value: never decrypt or print one, never type one into a command or a file, and never ask for one in chat. Anything that needs to read a value is the user's to do.

Run these from the root of your workspace, and keep the changed file in your change:

- **Generate:** `.agents/lib/secret.sh <host> generate <key>` stores 64 random hex characters.
- **Add one the user has:** ask through the harness's secret prompt with delivery to a file, as the typed-secrets skill says, then run `.agents/lib/secret.sh <host> add <key> <file>`, which stores it without a final newline and deletes the file. Without such a prompt, give the user the command `sops secrets/<host>/secrets.yaml` to run on tomoe from the root of your workspace.
- **Replace:** add `--replace` to either, and only when the user asked to replace that key. Check first what uses it, since some values, such as `restic-password`, can't change without losing access to what they protect.
- **Remove:** `.agents/lib/secret.sh <host> remove <key>`, once nothing in the configuration uses it.
- **New host:** add its public key as `secrets/<host>/key.pub` and a rule in `.sops.yaml`, and the first `add` or `generate` creates its `secrets.yaml`.
- **Re-key** after a file's recipients change in `.sops.yaml`: `nix run --inputs-from . nixpkgs#sops -- updatekeys --yes secrets/<host>/secrets.yaml`.
- **Caddy's root CA:** `nix run .#caddy-ca -- <host>`.

The agents hook refuses `sops` commands that could show a value, such as `decrypt` and `edit`, and reading decrypted secrets or the keys that decrypt them. It can't tell whether the user asked, so that part is up to you.

## Using a secret in a NixOS module

- Only NixOS modules can use secrets: home modules have no `secrets` or `sops` options. `nixos/modules/secrets` already declares every top-level key of the host's file as `sops.secrets.<key>` with its `sopsFile` and `format`, so modules never add keys or set those two.
- A module that needs one key sets only what differs from the defaults (root, mode `0400`) on `sops.secrets.<key>`, such as `owner`, `group`, `mode` or `restartUnits`, and reads the file through `config.sops.secrets.<key>.path`.
- A file built from several keys, such as an environment file, is a `sops.templates.<name>` whose `content` uses `config.sops.placeholder.<key>` and is read through `config.sops.templates.<name>.path`. Suwayomi's module is an example.
- Set `restartUnits` on the secret or template when a service only reads it at start, so a changed value restarts the service.
- Guard every use with `config.secrets.available ? <key>`, or `lib.all (k: config.secrets.available ? ${k}) [ ... ]` for several, so the configuration still evaluates before the user has added the key.

## Testing

- Eval what the change set up: `owner`, `group`, `mode`, `restartUnits`, `path` and a template's `content`, which only holds placeholders.
- For a refactor, compare those values before and after with `compare.sh`, as [the testing skill](../.agents/skills/testing/SKILL.md#refactors-that-should-change-nothing) describes.
- After a remote host switches, the switch skill's health step shows services that failed or logged auth errors.

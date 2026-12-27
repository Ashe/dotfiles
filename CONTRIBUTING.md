# Contributing

How changes to these dotfiles are made and tested.

## Before you start

- Agents work in their own workspace, never in `~/.dotfiles`, as [`docs/agent-workspaces.md`](docs/agent-workspaces.md) says.
- Ask before adding or extending a patch or override on any package, wrappers included.
- Anything that needs a secret follows [`docs/secrets.md`](docs/secrets.md).
- Personal agent skills and hooks in `home/modules/agents` are used in every repo, so they describe outcomes and reasons, and name no tool or service a repo may lack unless the skill is about that tool.

## Testing

- Test every change as the [testing skill](.agents/skills/testing/SKILL.md) says before handing it back. Its [What a change reaches](.agents/skills/testing/SKILL.md#what-a-change-reaches) section says what to evaluate and build for each kind of file.
- Add all new files before evaluating, building or switching, since flakes only see what git tracks. With jj, `jj st` does that.
- `.agents/check` is the quick check, which the [testing skill](.agents/skills/testing/SKILL.md#commands) describes.

## Style

- Format the Nix files you touch with `nix run --inputs-from . nixpkgs#nixfmt -- <files>` before committing, unless they already failed `nixfmt --check` before your change.
- Comments say why rather than what, in one line with no semicolons and no trailing full stop, or don't exist. Short labels above blocks (`# Configure ghostty`) and waiting markers are the exceptions. Leave existing comments alone.
- When a workaround, pin, patch or local package has a checkable end, add a `# Waiting:` marker as the [upstream-patrol skill](.agents/skills/upstream-patrol/SKILL.md) describes, so the patrol notices when it can go.
- Read what another machine has configured through the module arguments `hosts` and `homes`, such as `hosts.lab.server.ip`, rather than repeating it. Homes also get `host`, the NixOS machine they're on, which is null without one, so read it as `host.steam.enable or false`.
- List every port a machine uses in `lib/shared/ports.nix`, upstream defaults included, so clashes show.
- Write Markdown with one line per paragraph or list item.

## Commits

- Commit messages are `<area>: <Verb> <thing>`, with one `area` naming the system or behaviour that changed (a module, host, home, package or `flake`, or a wider concern such as `secrets`), an imperative verb and no full stop.
- A body is optional `-` bullets in past tense, but when the diff edits files of modules, hosts, homes or packages the area doesn't name, its first bullet is `- Affected: <name>, <name>`.
- Add no `Co-Authored-By`, `Generated with` or other attribution, whatever your harness says.

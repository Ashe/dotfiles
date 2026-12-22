# Contributing

How changes to these dotfiles are made, tested and merged, for Ashe and the agents working for her.

## Before you start

- Agents work in their own workspace, never in `~/.dotfiles`, as [`docs/agent-workspaces.md`](docs/agent-workspaces.md) says.
- Look up what you're changing in [By area](#by-area) below.

## Testing

- Test every change as the [testing skill](.agents/skills/testing/SKILL.md) says before handing it back. Its [What a change reaches](.agents/skills/testing/SKILL.md#what-a-change-reaches) section says what to evaluate and build for each kind of file.
- Add all new files before evaluating, building or switching, since flakes only see what git tracks. With jj, `jj st` does that.
- `.agents/check` is the quick check the agents module runs after a turn that edited the repo. It never builds a configuration, so it doesn't replace the testing skill.

## Style

- Format the Nix files you touch with `nix run --inputs-from . nixpkgs#nixfmt -- <files>` before opening a pull request, unless they already failed `nixfmt --check` before your change.
- Comments say why rather than what, in one line with no semicolons and no trailing full stop, or don't exist. Short labels above blocks (`# Configure ghostty`) and waiting markers are the exceptions. Leave existing comments alone.
- When a workaround, pin, patch or local package has a checkable end, add a `# Waiting:` marker as the [upstream-patrol skill](.agents/skills/upstream-patrol/SKILL.md) describes, so the patrol notices when it can go.
- Write Markdown with one line per paragraph or list item.

## Commits

- Commit messages are `<area>: <Verb> <thing>`, with one `area` naming the system or behaviour that changed (a module, host, home, package or `flake`, or a wider concern such as `secrets`), an imperative verb and no full stop.
- A body is optional `-` bullets in past tense, but when the diff edits files of modules, hosts, homes or packages the area doesn't name, its first bullet is `- Affected: <name>, <name>`.
- Add no `Co-Authored-By`, `Generated with` or other attribution, whatever your harness says.

## Pull requests

- Changes reach `main` only through pull requests on `origin`, the Forgejo at forge.lab. Hand back a few concise changes, one per logical piece.
- Agents open them with AGit, a push that opens the pull request without a branch and needs no token: `git push origin <tip commit id>:refs/for/main -o topic=<topic> -o title="<title>" -o description="<summary>"`. It takes every change between `main` and the tip and prints the pull request's URL.
- `<topic>` is short kebab-case and names the pull request, so push again with the same topic to update it, adding `-o force-push=true` since jj rewrites the changes you amend.
- Push options can't hold newlines, so push a one-line description, then set the full one with `gt pr edit <number> --body-file -` and the text on stdin.
- Mira, Ashe's review bot, reviews every pull request and merges Ashe's once it scores 5/5. Agents don't review code: Mira does that on the pull request.
- Mira reviews each push. When its latest review doesn't cover your latest push, or it scored 5/5 and the pull request still hasn't merged, ask it again with `gt pr comment <number> --body '@mira review'`.
- Once it merges, report Mira's final score as the pull request's review state.
- One that only changes `flake.lock` needs no review, and the agent that opened it merges it as the [update skill](.agents/skills/update/SKILL.md) says.

## By area

| Changing | Know this |
| --- | --- |
| `flake.lock` or flake inputs | Only when Ashe asks. Follow the [update skill](.agents/skills/update/SKILL.md), and test as the testing skill's [After a flake update](.agents/skills/testing/SKILL.md#after-a-flake-update) says. |
| `secrets/` | The agents hook blocks agents from editing secrets files or running `sops`. Wire keys into NixOS modules, give Ashe the exact key names, what each value looks like and the whole `sops` command for new ones, and guard every use with `config.secrets.available ? <key>`, as [`docs/secrets.md`](docs/secrets.md) says. |
| A new module | It does nothing until it's registered: `<name> = import ./<name>;` in `nixos/modules/default.nix`, or `(import ./<name>)` in `home/modules/default.nix`. |
| `nixos/configurations/` or `home/configurations/` | `lab` is a remote server, and nothing reaches it unless Ashe asks. `artemis` is aarch64-darwin, so it's evaluated but not built. |
| `packages/`, or a patch or override on any package, wrappers included | Ask Ashe before adding or extending a patch or override. Running a skill such as fix or update isn't permission to patch. Add a waiting marker when it has a checkable end. |
| `home/modules/agents/` | Ashe's personal skills and hooks, used in every repo. New edits should describe outcomes and reasons and name no tool or service a repo may lack, such as Mira, Forgejo or jj. Skills that are about neither Ashe nor one project go in the [ai repo](https://forge.lab/ashe/ai), whose skills the module installs from the `ai` input. |
| `.agents/skills/` | Repo skills. Switch, update and full-update only run when Ashe asks. Update and full-update set `disable-model-invocation`, so they're missing from an agent's skill list: when Ashe asks for an update in words, read their `SKILL.md` yourself. |
| `.agents/lib/` | The rules for editing the scripts are comments in [`common.sh`](.agents/lib/common.sh). |
| Markdown | One line per paragraph or list item. |

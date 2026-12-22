# Experimental skills

Skills and hooks Ashe tries out locally without committing them anywhere. They're the fourth tier, after the repo's `.agents/skills`, the personal skills in `home/modules/agents/skills`, and the skills for any project and anyone in the [ai repo](https://forge.lab/ashe/ai), the `ai` flake input. The agents home module sets this up with `agents.experimental`, which is on wherever `agents` is.

## Where things go

The folder is `~/.local/share/agents` (`agents.experimental.directory`). Home-manager creates it on a switch and never writes inside it, and nothing in it goes to the Nix store.

- A skill goes in `skills/<name>/SKILL.md`. The folder name must match the `name` in its frontmatter.
- A Claude Code hook goes in `hooks/claude/hooks.json`, in the same format as a plugin's `hooks/hooks.json`. Its scripts can sit beside it and be called as `${CLAUDE_PLUGIN_ROOT}/hooks/<script>`.
- An opencode hook is a plugin file dropped in `~/.config/opencode/plugins/`. Home-manager only owns `agents.ts` there.
- Codex has nowhere unmanaged for hooks, since home-manager writes its hooks when it's on.

A new skill or hook loads in the next agent session, with no switch: opencode notices new skills even mid-session.

## How each harness finds them

- Claude Code loads the folder as a plugin called `experimental`, linked at `~/.claude/skills/experimental`, so its skills are named `experimental:<name>`.
- opencode and Codex read `~/.agents/skills`, where `experimental` links to the `skills` folder. opencode also finds each skill a second time through the Claude plugin and keeps the `~/.agents/skills` copy, which is the same file. That Codex follows the link is from its docs, untested here.

## Names

Give an experimental skill a name no managed skill uses. Claude Code keeps both, with the managed one as `<name>` and the experimental one as `experimental:<name>`, but opencode and Codex keep just one, picked by path order, without saying so. To try a change to a managed skill, copy it as `<name>-next`, with that name in its frontmatter too.

## Promoting

Move the skill's folder into a tier that's in git and give it its final name: a repo's `.agents/skills`, `home/modules/agents/skills` here, or `skills` in the ai repo when it's about neither Ashe nor one project. A personal skill then needs a switch, and one in the ai repo an update of the `ai` input and a switch. When both have a skill of the same name, the personal one is installed and the switch warns about it.

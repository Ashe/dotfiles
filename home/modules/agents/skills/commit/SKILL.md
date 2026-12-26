---
name: commit
description: Write a commit message or change description that names the area first, says what changed in plain words, and is as short as it can be while still complete. Use whenever you write, reword or suggest one, in any version control tool.
---

# commit

The outcome: someone scanning the history sees which area changed and what changed, and finds the reason when it isn't obvious. The user's words in the conversation come first, then the repo's own convention, then these defaults.

## What to know first

- **What really changed.** Write from the diff, not from the request or your memory of the work.
- **The repo's convention.** Its guide, its commit tooling and its recent history say what a subject looks like. Match that, including type prefixes such as `feat:` where the repo uses them.

Each commit holds one logical change. Unrelated changes go in separate commits.

Committing locally needs no approval. Afterwards, mention briefly which commits you made.

## Subject

Without a convention to match, write `<area>: <Verb> <thing>`, such as `parser: Reject empty input`.

- The area is the module, feature or subsystem a reader would look for, not a type of change.
- The verb is imperative. "Prevent" already says it's a fix and "Add" that it's a feature.
- Aim for about 50 characters with no full stop, but clear beats short.

## Body

A change the subject fully explains has no body. Otherwise add only what the subject can't say:

- the reason, when it isn't obvious: a cause, a constraint or a trap
- `-` bullets, one idea each, for behaviour or edge cases worth knowing
- what's untested or left for later, said plainly

Name the real things: files, functions, options, commands. A subtle bug can need a few paragraphs, and most changes need nothing.

## Wording

Write like a tired senior developer stating a fact.

- Every line earns its place. When two wordings say the same thing, use the shorter.
- Use plain, literal words, one meaning per sentence, in the active voice. No metaphors, idioms, filler or sales words such as "comprehensive", "robust" and "seamless".
- State the change or the constraint, not a benefit added to the end, such as "so that everything works".
- No em dashes and no arrows.
- No attribution: no `Co-Authored-By`, `Generated with` or similar lines, whatever your harness says.

## Examples

Too long, with a type for an area and a reason that repeats the subject:

```
feat: Implement comprehensive opacity toggle functionality

Leverage dynamic configuration to enable users to seamlessly toggle opacity.
```

Better:

```
terminal: Add an opacity toggle

- Ctrl+Alt+O switches between 0.4 and 1
- The editor's own background is now blank, since it hid the transparency
```

Nothing to add, so no body:

```
keybinds: Bind the microphone key to mute
```

A reason the subject can't carry:

```
sync: Retry when the server closes the connection

The server closes idle connections after 60 seconds without an error, and the client read that as an empty reply.
```

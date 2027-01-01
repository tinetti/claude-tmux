---
description: Show how to use /tmux:pane and /tmux:window
disable-model-invocation: true
model: haiku
effort: low
---

Reply with only the text below, verbatim. Do not run anything.

**/tmux:pane** `[options] [claude command]`: open a pane to the right of this one with claude "command args"

- `/tmux:pane < /get-goal-prompt docs/specs/feature-abc/contract-data.json`: Claude evaluates the arguments to the right of the `<` and starts claude with the result
- `/tmux:pane --handoff run phase 2`: start claude with exactly that prompt, using a brief Claude handoff document generated from this conversation
- `/tmux:pane ^`: run the last command Claude just suggested
- `/tmux:pane /mr:review 123`: start claude with a slash command prompt
- `/tmux:pane fix the failing test`: start claude with a prompt that is not a slash command
- `/tmux:pane --low`: start claude at low effort
- `/tmux:pane --sh vi notes.txt`: run a program from a shell command line
- `/tmux:pane --sh just test | tail`: run a shell command line, then leave a shell open

Options come before the payload:

- Effort (claude only): `--low` `--medium` `--high` `--xhigh` `--max`
- Model (claude only): `--opus` `--sonnet` `--haiku` `--fable`
- Placement: `--right` (default), `--left`, `--above`, `--below`, or `--window`; add `--focus` to move there
- Name: `--name <n>` names the claude session, and the window if it opens one
- Compass aliases: `--north` (above), `--south` (below), `--east` (right), `--west` (left)
- Directory: panes start in the project root; `--here` starts in Claude's current directory
- `--`: treat the payload as a program, even if it starts with `/` or `claude`
- `--dry-run`: print the tmux command instead of running it
- `--worktree`: use the current worktree instead of the root

**/tmux:window**: rename this window or open a new one

- `/tmux:window --rename <name>`
- `/tmux:window [--name <n>] [options] [payload]`: the same as `/tmux:pane --window`, with the same options and payloads

A claude pane closes when claude exits cleanly. If claude fails, the pane stays open so you can read its output; close it with `prefix x`.

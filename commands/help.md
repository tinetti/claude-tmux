---
description: Show how to use /tmux:t-pane and /tmux:t-window
disable-model-invocation: true
model: haiku
effort: low
---

Reply with only the text below, verbatim. Do not run anything.

**/tmux:t-pane** `[options] [payload]`: open a pane to the right of this one

- `/tmux:t-pane ^`: run the command Claude just suggested
- `/tmux:t-pane /mr:review 123`: start claude with that prompt
- `/tmux:t-pane --low`: start claude at low effort
- `/tmux:t-pane vi notes.txt`: run a program
- `/tmux:t-pane --sh 'just test | tail'`: run a shell command line, then leave a shell open

Options come before the payload:

- Effort (claude only): `--low` `--medium` `--high` `--xhigh` `--max`
- Model (claude only): `--opus` `--sonnet` `--haiku` `--fable`
- Placement: `--below`, or `--window [--name <n>]`; add `--focus` to move there
- Directory: panes start in the project root; `--here` starts in Claude's current directory
- `--`: treat the payload as a program, even if it starts with `/`
- `--dry-run`: print the tmux command instead of running it

**/tmux:t-window**: rename this window or open a new one

- `/tmux:t-window --rename <name>`
- `/tmux:t-window --new [name] [t-pane options] [payload]`

Close a finished claude pane with `prefix x`.

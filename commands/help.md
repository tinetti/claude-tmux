---
description: Show how to use /tmux:pane and /tmux:window
disable-model-invocation: true
model: haiku
effort: low
---

Reply with only the text below, verbatim. Do not run anything.

**/tmux:pane** `[options] [payload]`: open a pane to the right of this one

- `/tmux:pane < run /execute-spec for phase 2`: Claude writes a prompt from your request, filling in what "phase 2" means, and starts claude with it
- `/tmux:pane < /some:command args`: run that command first, then start claude with its output as the prompt
- `/tmux:pane --handoff run phase 2`: start claude with exactly that prompt, plus a brief Claude writes from this conversation
- `/tmux:pane --handoff < a short prompt to run phase 2`: Claude writes both
- `/tmux:pane ^`: run the command Claude just suggested
- `/tmux:pane /mr:review 123`: start claude with that prompt
- `/tmux:pane claude fix the failing test`: start claude with a prompt that is not a slash command
- `/tmux:pane --low`: start claude at low effort
- `/tmux:pane vi notes.txt`: run a program
- `/tmux:pane --sh 'just test | tail'`: run a shell command line, then leave a shell open
- `/tmux:pane --sh`: open just a shell

Plain text runs as a program, so a prompt needs `claude` or `<` in front (`/slash` commands do not).

Options come before the payload:

- Effort (claude only): `--low` `--medium` `--high` `--xhigh` `--max`
- Model (claude only): `--opus` `--sonnet` `--haiku` `--fable`
- Placement: `--right` (default), `--left`, `--above`, `--below`, or `--window [--name <n>]`; add `--focus` to move there
- Compass aliases: `--north` (above), `--south` (below), `--east` (right), `--west` (left)
- Directory: panes start in the project root; `--here` starts in Claude's current directory
- `--`: treat the payload as a program, even if it starts with `/` or `claude`
- `--dry-run`: print the tmux command instead of running it

**/tmux:window**: rename this window or open a new one

- `/tmux:window --rename <name>`
- `/tmux:window --new [name] [pane options] [payload]`: also takes `<` and `--handoff`

Close a finished claude pane with `prefix x`.

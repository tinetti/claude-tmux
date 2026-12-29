---
description: Rename the current tmux window, or open a new one running claude or a shell command
argument-hint: "--rename <name> | --new [name] [--low|...|--max] [--opus|...|--fable] [--focus] [--here] [--] [/command args | shell command]"
allowed-tools: Bash("${CLAUDE_PLUGIN_ROOT}/bin/t-window" *)
disable-model-invocation: true
model: haiku
effort: low
---

!`"${CLAUDE_PLUGIN_ROOT}/bin/t-window" $ARGUMENTS`

Reply with only the line(s) printed above, verbatim. Do not run anything else.

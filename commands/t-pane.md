---
description: Open a tmux pane running claude (prompt/effort/model) or any shell command
argument-hint: "[--low|--medium|--high|--xhigh|--max] [--opus|--sonnet|--haiku|--fable] [--below|--window [--name N]] [--focus] [--] [/command args | shell command]"
allowed-tools: Bash("${CLAUDE_PLUGIN_ROOT}/bin/t-pane" *)
disable-model-invocation: true
model: haiku
effort: low
---

!`"${CLAUDE_PLUGIN_ROOT}/bin/t-pane" $ARGUMENTS`

Reply with only the line(s) printed above, verbatim. Do not run anything else.

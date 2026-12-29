---
description: Open a tmux pane running claude (prompt/effort/model) or any shell command; ^ runs the command Claude just suggested
argument-hint: "[--low|--medium|--high|--xhigh|--max] [--opus|--sonnet|--haiku|--fable] [--below|--window [--name N]] [--focus] [--here] [^ | --sh '<command>' | [--] [/command args | shell command]]"
allowed-tools: Bash("${CLAUDE_PLUGIN_ROOT}/bin/t-pane" *)
disable-model-invocation: true
model: haiku
effort: low
---

!`"${CLAUDE_PLUGIN_ROOT}/bin/t-pane" $ARGUMENTS`

If the output above starts with `t-pane: ^ means`, follow those instructions. Otherwise reply with only the line(s) printed above, verbatim, and do not run anything else.

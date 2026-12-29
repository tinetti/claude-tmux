---
description: Open a tmux pane running claude (prompt/effort/model) or any shell command; < has Claude write the prompt, or uses a /command's output; ^ runs the command Claude just suggested
argument-hint: "[--low|--medium|--high|--xhigh|--max] [--opus|--sonnet|--haiku|--fable] [--above|--below|--left|--right|--window [--name N]] [--focus] [--here] [< request | --handoff <text> | --handoff < request | ^ | --sh ['<command>'] | claude [prompt] | [--] [/command args | shell command]]"
allowed-tools: Bash("${CLAUDE_PLUGIN_ROOT}/bin/pane" *)
disable-model-invocation: true
model: haiku
effort: low
---

```!
"${CLAUDE_PLUGIN_ROOT}/bin/pane" --raw <<'CLAUDE_TMUX_ARGS_END_7f3a9c'
$ARGUMENTS
CLAUDE_TMUX_ARGS_COMPLETE
CLAUDE_TMUX_ARGS_END_7f3a9c
```

If the output above starts with `pane: ^ means`, `pane: < means` or `pane: --handoff means`, follow those instructions. Otherwise reply with only the line(s) printed above, verbatim, and do not run anything else.

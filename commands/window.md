---
description: Rename the current tmux window, or open a new one running claude or a shell command
argument-hint: "--rename <name> | [--new [name]] [--low|...|--max] [--opus|...|--fable] [--focus] [--here|--worktree] [prompt | /command args | < request | --handoff <text> | --sh [command] | -- program args]"
allowed-tools: Bash("${CLAUDE_PLUGIN_ROOT}/bin/window" *), Bash("${CLAUDE_PLUGIN_ROOT}/bin/pane" *)
disable-model-invocation: true
model: haiku
effort: low
---

```!
"${CLAUDE_PLUGIN_ROOT}/bin/window" --raw <<'CLAUDE_TMUX_ARGS_END_7f3a9c'
$ARGUMENTS
CLAUDE_TMUX_ARGS_COMPLETE
CLAUDE_TMUX_ARGS_END_7f3a9c
```

If the output above starts with `pane: ^ means`, `pane: < means` or `pane: --handoff means`, follow those instructions. Otherwise reply with only the line(s) printed above, verbatim, and do not run anything else.

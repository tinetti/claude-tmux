# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

A Claude Code plugin named `tmux` that opens tmux panes and windows next to the one Claude is running in. `README.md` is the user-facing reference for flags and grammar; update it when behaviour changes.

## Commands

```
just test                 # test-dry-run + test-integration + lint
just test-dry-run         # exact argv and exit codes via --dry-run; no tmux server needed
just test-integration     # real panes on a throwaway `tmux -L` server, never the user's own
just lint                 # shellcheck bin/*
claude plugin validate .  # manifest and command files; not part of `just test`; its CLAUDE.md warning is expected (this file is for repo development)
claude --plugin-dir .     # run Claude Code with this working copy loaded
```

There is no single-test runner. Filter by case id instead: `just test-dry-run | grep -A2 window-name`. To inspect one invocation without tmux: `TMUX_PANE=%9 bin/t-pane --dry-run --low /foo`.

The tests live inside the `justfile` as bash recipes: add a `check <id> <exit> <expected> -- <cmd...>` line to `test-dry-run`, or an `assert <id> <got> <want>` to `test-integration`.

## Architecture

`commands/*.md` → `bin/*` → `tmux`. Each slash command runs its script through `!` injection with `$ARGUMENTS`, and a cheap model turn (haiku, low effort) echoes the output. All logic belongs in `bin/`.

- `bin/t-pane` is the only launch path. It parses leading flags, picks claude or shell mode from the payload, builds one `argv` array, then prints it (`--dry-run`) or runs it.
- `bin/t-window --new` only turns an optional name into `--name` and execs `t-pane --window`. Don't give it a payload grammar of its own.

## Constraints that are easy to break

- Scripts must run under macOS `/bin/bash` 3.2; `test-dry-run` runs every case under both that and the shebang bash.
- Errors go to **stdout** with exit code 2, because `!` injection has to carry them into the conversation.
- Always target `$TMUX_PANE`, never the active pane: the user may switch panes while the command's model turn runs.
- Use `$PWD` for the new pane's directory, not `#{pane_current_path}`, which does not follow Claude's worktree switches.
- tmux's `new-window` rejects a pane id as `-t`, so `--window` looks up the window id first. Dry-run never calls tmux and prints that lookup as a literal `$(tmux display-message ...)`.
- Claude mode creates the pane with `-P -F '#{pane_id}'` and then sets `remain-on-exit` on that id. Chaining `\; set-option -p` in the same tmux call would hit the original pane, because `-d` keeps it active. Shell-mode panes must not get the option.
- The child `claude` runs with `CLAUDECODE` and `CLAUDE_CODE_CHILD_SESSION` unset so it is not treated as nested. It deliberately inherits only the working directory, not the parent's model, effort or permission mode.

## Design history

`docs/ideation/claude-tmux/contract.md` records scope and rejected alternatives. Check it before adding features: listing or killing panes, collecting results from child sessions, and a `UserPromptSubmit` hook were all ruled out.

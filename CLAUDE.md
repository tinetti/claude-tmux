# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

A Claude Code plugin named `tmux` that opens tmux panes and windows next to the one Claude is running in. `README.md` is the user-facing reference for flags and grammar; update it when behaviour changes.

## Commands

```
just test                 # test-dry-run + test-integration + lint
just test-dry-run         # exact argv and exit codes via --dry-run; no tmux server needed
just test-integration     # real panes on a throwaway `tmux -L` server, never the user's own
just lint                 # shellcheck bin/*
just test-live            # real claude, costs a few cents; run it when commands/*.md or the printed instructions change
claude plugin validate .  # manifest and command files; not part of `just test`; its CLAUDE.md warning is expected (this file is for repo development)
claude --plugin-dir .     # run Claude Code with this working copy loaded
```

There is no single-test runner. Filter by case id instead: `just test-dry-run | grep -A2 window-name`. To inspect one invocation without tmux: `TMUX_PANE=%9 bin/pane --dry-run --low /foo`.

The tests live inside the `justfile` as bash recipes: add a `check <id> <exit> <expected> -- <cmd...>` line to `test-dry-run`, or an `assert <id> <got> <want>` to `test-integration`.

## Architecture

`commands/*.md` → `bin/*` → `tmux`. Each slash command passes `$ARGUMENTS` to its script's `--raw` mode through `!` injection and a quoted heredoc, and a cheap model turn (haiku, low effort) echoes the output. All logic belongs in `bin/`. `commands/help.md` is static text with no script; update it with the README when flags change.

- `bin/pane` is the only launch path. It parses leading flags, takes the payload as a prompt for claude unless `--` or `--sh` comes first, builds one `argv` array, then prints it (`--dry-run`) or runs it.
- `pane ^` opens nothing: the script cannot see the conversation, so it prints instructions and the model calls `pane` again with the suggested command. The printed path stays double-quoted to match `allowed-tools`.
- `pane --raw` looks for `<` and `--handoff` behind the options. Prompts and `--sh` command lines are passed on in the environment as typed; only options, a `--` payload and `claude -...` go to `$SHELL -c`, which re-enters `pane` with expanded arguments. No other text may reach a shell there: `--sh a && b` once ran `b` outside the pane. The `CLAUDE_TMUX_ARGS_COMPLETE` line in the command files lets the scripts notice when a triple backtick has cut the text short.
- `pane < request` and `--handoff` also open nothing at first: they print instructions, and the model calls `pane --launch-*` with its text on stdin. The brief's file in `.handoffs/` holds the user's text between the two calls.
- `pane < /command` is the exception: the script itself runs the command with `claude -p` and launches with its output. Don't have the conversation's model run it instead: `disable-model-invocation` forbids that for many commands.
- `bin/window` is `pane --window` plus `--rename`: it passes everything else to `pane` unparsed, in `--raw` mode by prepending `--window` to the text. Don't give it options or a payload grammar of its own; the `same-as-pane` cases compare the two.

## Constraints that are easy to break

- Scripts must run under macOS `/bin/bash` 3.2; `test-dry-run` runs every case under both that and the shebang bash.
- Errors go to **stdout** with exit code 2, because `!` injection has to carry them into the conversation.
- Always target `$TMUX_PANE`, never the active pane: the user may switch panes while the command's model turn runs.
- New panes start at the root of the main checkout, found from `$PWD`. `--worktree`, or having no main checkout (a bare repository), means the current worktree's root. `--here`, or being outside git, means `$PWD`. Never use `#{pane_current_path}`, which does not follow Claude's worktree switches.
- tmux's `new-window` rejects a pane id as `-t`, so `--window` looks up the window id first. Dry-run never calls tmux and prints that lookup as a literal `$(tmux display-message ...)`.
- In claude mode the pane's own `sh -c` wrapper sets `remain-on-exit failed` (tmux 3.2 or later) before it execs `claude`, so a clean exit closes the pane and a failure keeps it. Setting it from outside after creating the pane loses the race when claude fails at once. Shell-mode panes must not get the option.
- tmux reinterprets its arguments: it expands `#` formats in `-c`, `-n` and `rename-window` names, treats a trailing `;` as a command separator, and passes a lone command argument to a shell. The scripts escape or work around each; dry-run cannot prove this, so cover such changes in `test-integration`.
- The command files keep `disable-model-invocation: true`: `allowed-tools` pre-approves the scripts, which run any program.
- The child `claude` runs with `CLAUDECODE` and `CLAUDE_CODE_CHILD_SESSION` unset so it is not treated as nested. It deliberately inherits only the project (see the directory rule above), not the parent's model, effort or permission mode.

## Design history

`docs/ideation/pane-prompts/contract.md` covers `<` and `--handoff`. `docs/ideation/claude-tmux/contract.md` records the original scope and rejected alternatives. Check it before adding features: listing or killing panes, collecting results from child sessions, and a `UserPromptSubmit` hook were all ruled out. The docs there predate 0.4.0, which renamed `t-pane` and `t-window` to `pane` and `window`.

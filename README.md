# claude-tmux

A Claude Code plugin (`tmux`) that opens tmux panes and windows next to the pane Claude is running in. Use it to start another `claude` with a prompt, effort level or model, or to run any shell command, without leaving the conversation.

It adds three slash commands: `/tmux:pane`, `/tmux:window` and `/tmux:help`, which shows a short cheat sheet. Plain `/pane` and `/window` also work when no other plugin uses those names; plain `/help` is Claude Code's own.

## Install

```
/plugin marketplace add tinetti/claude-plugins
/plugin install tmux@tinetti
```

Requirements: tmux 3.2 or later, and bash 3.2 or later (the stock macOS `/bin/bash` is fine). Claude Code has to be running inside tmux.

## Examples

| You type | What opens |
| --- | --- |
| `/pane /mr:review 123 xhigh` | A right-hand split running `claude "/mr:review 123 xhigh"` |
| `/pane fix the failing test` | A right-hand split running `claude "fix the failing test"` |
| `/pane --low` | A right-hand split running `claude --effort low` |
| `/pane --sh vi ~/Desktop/f.txt` | A right-hand split running `vi` on that file, then a shell |
| `/pane --sh just test \| tail` | A right-hand split running that shell command line, then a shell |
| `/pane ^` | A right-hand split running the command Claude just suggested |
| `/pane --below --focus < create a new worktree for phase 2 and then run /execute-spec for it` | A split below running claude, with a prompt that names the actual spec and branch |
| `/pane --below < /ideation:get-goal-prompt` | A split below running claude, with the `/goal` that command produced as its prompt |
| `/pane --handoff run phase 2` | A right-hand split running claude with `run phase 2` and a brief written from this conversation |
| `/window --name reviews --opus /mr:review 9` | A new window named `reviews` running `claude --model opus --name reviews "/mr:review 9"` |

Focus stays in your current pane unless you pass `--focus`. Only you can run these commands: Claude cannot invoke them itself, because they can start any program.

## /pane

```
/pane [--low|--medium|--high|--xhigh|--max] [--opus|--sonnet|--haiku|--fable]
        [--above|--below|--left|--right | --window] [--name <n>] [--focus] [--here | --worktree] [--dry-run]
        [prompt | /command args | < request | --handoff <text> | --handoff < request | ^ |
         --sh [command line] | -- program [args]]
```

Options come first. The first word that is not an option starts the payload, and everything after it, including words that look like flags, belongs to the payload. The payload is one of:

- **A prompt** is the default: a new `claude` starts with your text, word for word, as its prompt. No payload starts `claude` without one. Your shell does not see the text, so apostrophes, `*`, `>` and `$(...)` need no quoting. A leading `claude` is dropped, so `/pane claude fix it` is the same as `/pane fix it`. If the word after `claude` starts with `-`, the rest is passed to `claude` as separate arguments: `/pane claude --resume`.
- **`--sh`** runs the rest of the line as a shell command line in the new pane, pipes and `&&` included, then leaves a shell open. With nothing after it, it opens just a shell.
- **`--`** runs a program with its arguments and no shell, and the pane closes when it exits: `/pane -- claude mcp list`. If the program does not exist, nothing opens and you get an error.

| Flag | Effect |
| --- | --- |
| `--low` `--medium` `--high` `--xhigh` `--max` | `claude --effort <level>`. Not with `--` or `--sh`. |
| `--opus` `--sonnet` `--haiku` `--fable` | `claude --model <name>`. Not with `--` or `--sh`. |
| `--right`, `--east` | Split to the right of the current pane. This is the default. |
| `--left`, `--west` | Split to the left of the current pane. |
| `--above`, `--north` | Split above the current pane. |
| `--below`, `--south` | Split below the current pane. |
| `--window` | Open a new window right after the current one. |
| `--name <n>` | Name the new claude session (`claude --name <n>`) and, with `--window`, the tmux window. A split running `--` or `--sh` has nothing to name, so that is an error. |
| `--focus` | Move focus to the new pane or window. |
| `--here` | Start in Claude's current directory instead of the project root. |
| `--worktree` | Start at the root of the current worktree instead of the main checkout. |
| `--` | Run a program, even if it starts with `/` or is `claude`: `/pane -- /usr/bin/top`. |
| `--sh <command>` | Run a shell command line, then leave a shell open in the pane. |
| `--sh` | With nothing after it, open just a shell. |
| `--dry-run` | Print the tmux command instead of running it. |

### `<` and `--handoff`: hand work to a new claude

A new `claude` cannot see your conversation, so "phase 2" or "it" means nothing to it. These forms have Claude fill that in:

| Form | Prompt the new claude gets | Brief |
| --- | --- | --- |
| `/pane < request` | Written by Claude from your request | None |
| `/pane < /command args` | The output of `/command args` | None |
| `/pane --handoff text` | Your text word for word, plus the brief's path | Written by Claude |
| `/pane --handoff < request` | Written by Claude, plus the brief's path | Written by Claude |

Options go before the `<`; everything after it is the request. The `<` or `--handoff` has to come straight after the options: in `/window --name my win < request`, `my` is the name and `win < request` is an ordinary prompt. Quote names with spaces: `--name 'my win'`. The text may contain quotes, apostrophes, `$(...)`, `>` and newlines, and none of it is run by a shell. To send a prompt with nothing added, use `/pane <prompt>`.

The pane starts right away and the reply shows the prompt, so check it and interrupt the pane if it is wrong. If Claude cannot tell what you are referring to, it opens nothing and asks.

Briefs are saved in `.handoffs/` in the directory the pane starts in. The folder contains its own `.gitignore`, so it never shows up in `git status`. Nothing deletes old briefs; remove them whenever you like. A brief stays behind, holding just your text, if no pane was opened.

A prompt can be at most 12000 bytes, because tmux limits command length. `--handoff` cannot be combined with `^`, `--` or `--sh`. The same forms work with `/window`.

#### `< /command`: use a command's output

When the request starts with a slash command, pane first runs that command with `claude -p`, in the directory the new pane will start in, and puts its output in place of `< /command args`. With `--handoff` in front, the new claude also gets a brief. To run the command itself in the new pane, leave out the `<`: `/pane /command args`.

- The command runs in a separate session. It cannot see your conversation, so spell out paths and names in its arguments. It uses your default model, effort and permission mode; `--opus`, `--low` and so on apply to the new pane. It cannot ask you for permission or anything else.
- It really runs, including anything it changes. The pane opens when it finishes; after two minutes Claude Code moves the wait to the background.
- If it fails or has nothing to pass on, no pane opens and the reply gives the reason.
- Only the start of the request counts: `< run /execute-spec for phase 2` is an ordinary request, and so is one that starts with a path such as `/etc/hosts`.
- `--dry-run` shows the command as `$(claude -p ...)` without running it.

### `^`: run what Claude just suggested

`/pane ^` means "yes, run that, as described, in a new tmux pane". Claude finds the command it last suggested and launches it: slash commands, with any effort or model it named, start a new `claude`; anything else runs through `--sh`. Options before `^` still apply, as in `/pane --below ^`. If Claude is in a subdirectory and the command depends on it, Claude adds `--here`. The reply shows what was launched. If there is no suggestion, or it is unclear which one you mean, nothing opens.

The command's model (haiku at low effort) picks the command and there is no second confirmation, so check the reply. `^` works only as the whole payload.

### Panes

The new pane always opens next to the pane Claude is running in (`$TMUX_PANE`), even if you switch panes while the command runs.

It starts in the project root: the top of the repository's main checkout, even when Claude is working in a worktree. Pass `--worktree` to start at the current worktree's root, or `--here` to start in Claude's working directory. Outside a git repository, and in a worktree of a bare repository, there is no main checkout, so it starts in Claude's working directory or at the worktree's root.

Relative paths in a payload resolve from where the pane starts. A file that exists only in your worktree therefore needs `--worktree`, for `< /command` and `--handoff` too.

The child `claude` runs without `CLAUDECODE` set, so it is not treated as a nested session. It does not inherit the parent's model, effort or permission mode; pass flags for those.

When a child `claude` exits cleanly, as with `/exit`, ctrl-c twice or ctrl-d twice, its pane or window closes. When it fails or is killed by a signal, it stays open as a dead pane (tmux's `remain-on-exit failed`), so you can read its last output. Close it with `prefix x`. A pane opened with `--` closes when its program exits; one opened with `--sh` leaves a shell open.

Two different placements together, such as `--below` and `--window`, are an error, as are `--here` with `--worktree`, and effort or model flags with `--` or `--sh`.

## /window

```
/window --rename <name>
/window [options] [payload]
```

- `/window` is `/pane --window`: it takes the same options and payloads, `<`, `--handoff` and `^` included, and opens a new window right after the current one. With nothing after it, the window runs `claude`. Name the window, and the claude session in it, with `--name <n>`: `/window --name tests fix the failing test`.
- `--rename <name>` opens nothing; it renames the window that holds Claude's pane. Only `--dry-run` can come before it.

Split placements such as `--below` are an error here. `--new [name]` was removed in 0.8.0: leave it out, and use `--name` for the name.

## Quoting caveat

Prompts, requests and `--sh` command lines are taken as you typed them. If one pair of quotes encloses all of a prompt or `--sh` command, it is removed, so `--sh 'a | b'` and `--sh a | b` are the same.

Your shell (`$SHELL`) still reads the options, everything after `--`, and `claude`'s own options. It splits them on spaces, expands `~`, globs and `$(...)`, and acts on `;`, `|` and `&&`, so quote those there or use `--sh`. Shell variables you have not exported, and aliases, are not visible.

Triple backticks do not work in any form: Claude Code cuts the text off there, so pane stops with an error.

In any form, a line consisting of exactly `CLAUDE_TMUX_ARGS_END_7f3a9c` would end the text early and run the rest as shell commands.

## Outside tmux

When `$TMUX_PANE` is not set, both commands print `error: not inside tmux` and do nothing.

## Development

```
just test-dry-run      # argv and exit-code cases, under the shebang bash and /bin/bash 3.2
just test-integration  # real panes on a throwaway tmux server (tmux -L), never your own
just lint              # shellcheck bin/*  (brew install shellcheck)
just test              # all three
just test-live         # the `<` and --handoff forms with real claude; needs a login, costs a few cents
claude plugin validate .
```

Load a working copy without installing it: `claude --plugin-dir .`

Observed while building (Claude Code `-p` headless mode, `claude --plugin-dir`):

- `/tmux:pane --dry-run --low` ran its script through `!` injection with the `allowed-tools` pattern as written, and the model echoed the line.
- When the script exits non-zero (`/tmux:pane --bogus`), Claude Code aborts the command with `Shell command failed for pattern ...` but still shows the script's output, including the error line and usage. So errors keep exit code 2 and no `T_PANE_REPORT` workaround is needed.
- Not yet checked: the same behaviour in an interactive session, and whether `allowed-tools` avoids a permission prompt outside auto mode. Phase 2's smoke test covers both.

tmux 3.7 refuses a pane id as the `-t` of `new-window` ("can't specify pane here"), so `--window` first looks up the window that holds `$TMUX_PANE`. `--dry-run` shows that lookup as a literal `$(tmux display-message ...)` instead of running it.

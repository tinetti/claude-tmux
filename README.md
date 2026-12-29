# claude-tmux

A Claude Code plugin (`tmux`) that opens tmux panes and windows next to the pane Claude is running in. Use it to start another `claude` with a prompt, effort level or model, or to run any shell command, without leaving the conversation.

It adds three slash commands: `/tmux:pane`, `/tmux:window` and `/tmux:help`, which shows a short cheat sheet. Plain `/pane` and `/window` also work when no other plugin uses those names; plain `/help` is Claude Code's own.

## Install

```
/plugin marketplace add tinetti/claude-plugins
/plugin install tmux@tinetti
```

Requirements: tmux, and bash 3.2 or later (the stock macOS `/bin/bash` is fine). Claude Code has to be running inside tmux.

## Examples

| You type | What opens |
| --- | --- |
| `/pane /mr:review 123 xhigh` | A right-hand split running `claude "/mr:review 123 xhigh"` |
| `/pane claude fix the failing test` | A right-hand split running `claude "fix the failing test"` |
| `/pane --low` | A right-hand split running `claude --effort low` |
| `/pane vi ~/Desktop/f.txt` | A right-hand split running `vi` on that file |
| `/pane ^` | A right-hand split running the command Claude just suggested |
| `/window --new reviews --opus /mr:review 9` | A new window named `reviews` running `claude --model opus "/mr:review 9"` |

Focus stays in your current pane unless you pass `--focus`. Only you can run these commands: Claude cannot invoke them itself, because they can start any program.

## /pane

```
/pane [--low|--medium|--high|--xhigh|--max] [--opus|--sonnet|--haiku|--fable]
        [--above|--below|--left|--right | --window [--name <n>]] [--focus] [--here] [--dry-run]
        [^ | --sh '<command>' | claude [prompt ...] | [--] [payload ...]]
```

Options come first. The first word that is not an option starts the payload, and everything after it, including words that look like flags, belongs to the payload. The payload decides the mode:

- **claude mode**: there is no payload, or its first word starts with `/` or is `claude`. A new `claude` starts, and the payload words (without the leading `claude`) are joined into its prompt, so the prompt needs no quotes. A prompt that is not a slash command needs the `claude` in front.
  If the word after `claude` starts with `-`, the rest is passed to `claude` as separate arguments: `/pane claude --resume`. To run a `claude` subcommand, use `--`: `/pane -- claude mcp list`.
- **shell mode**: anything else, or anything after `--`. The payload words run as a command, exactly as received and without a shell.

| Flag | Effect |
| --- | --- |
| `--low` `--medium` `--high` `--xhigh` `--max` | `claude --effort <level>`. claude mode only. |
| `--opus` `--sonnet` `--haiku` `--fable` | `claude --model <name>`. claude mode only. |
| `--right`, `--east` | Split to the right of the current pane. This is the default. |
| `--left`, `--west` | Split to the left of the current pane. |
| `--above`, `--north` | Split above the current pane. |
| `--below`, `--south` | Split below the current pane. |
| `--window` | Open a new window right after the current one. |
| `--name <n>` | Name the new window. Needs `--window`. |
| `--focus` | Move focus to the new pane or window. |
| `--here` | Start in Claude's current directory instead of the project root. |
| `--` | Force shell mode, for example `/pane -- /usr/bin/top`. |
| `--sh '<command>'` | Run one quoted shell command line, so pipes and `&&` work, then leave a shell open in the pane. |
| `--dry-run` | Print the tmux command instead of running it. |

### `^`: run what Claude just suggested

`/pane ^` means "yes, run that, as described, in a new tmux pane". Claude finds the command it last suggested and launches it: slash commands, with any effort or model it named, start a new `claude`; anything else runs through `--sh`. Options before `^` still apply, as in `/pane --below ^`. If Claude is in a subdirectory and the command depends on it, Claude adds `--here`. The reply shows what was launched. If there is no suggestion, or it is unclear which one you mean, nothing opens.

The command's model (haiku at low effort) picks the command and there is no second confirmation, so check the reply. `^` works only as the whole payload.

### Panes

The new pane always opens next to the pane Claude is running in (`$TMUX_PANE`), even if you switch panes while the command runs.

It starts in the project root: the top of the git checkout that holds Claude's working directory. In a worktree that is the worktree's root, not the main checkout. Outside a git repository it starts in Claude's working directory. Relative paths in a payload therefore resolve from the root; pass `--here` to start in Claude's working directory instead.

The child `claude` runs without `CLAUDECODE` set, so it is not treated as a nested session. It does not inherit the parent's model, effort or permission mode; pass flags for those.

When a child `claude` exits, its pane or window stays open as a dead pane (tmux's `remain-on-exit`), so you can read its last output. Close it with `prefix x`. Shell-mode panes close when their command exits, as usual, except with `--sh`.

Two different placements together, such as `--below` and `--window`, are an error, as are effort or model flags with a shell payload.

## /window

```
/window --rename <name>
/window --new [name] [pane flags] [--] [payload ...]
```

- `--rename <name>` renames the window that holds Claude's pane.
- `--new` is `/pane --window`. If the next word does not start with `/` or `-` and is not `claude`, it becomes the window name. A shell payload therefore needs a name or `--` in front of it: `/window --new edit vi f.txt` or `/window --new -- vi f.txt`. Window names cannot start with `-`, and `claude` needs `--name`: `/window --new --name claude`.

Both accept `--dry-run` as the first word.

## Quoting caveat

Claude Code pastes your arguments into a shell command line, so that shell splits them on spaces and expands `~`, globs and `$(...)`. That is why `vi ~/Desktop/f.txt` works. It also means a prompt containing `'`, `"`, `;`, `*` or `$(` can be split or expanded before pane sees it. Keep prompts to plain words, or escape such characters yourself.

## Outside tmux

When `$TMUX_PANE` is not set, both commands print `error: not inside tmux` and do nothing.

## Development

```
just test-dry-run      # argv and exit-code cases, under the shebang bash and /bin/bash 3.2
just test-integration  # real panes on a throwaway tmux server (tmux -L), never your own
just lint              # shellcheck bin/*  (brew install shellcheck)
just test              # all three
claude plugin validate .
```

Load a working copy without installing it: `claude --plugin-dir .`

Observed while building (Claude Code `-p` headless mode, `claude --plugin-dir`):

- `/tmux:pane --dry-run --low` ran its script through `!` injection with the `allowed-tools` pattern as written, and the model echoed the line.
- When the script exits non-zero (`/tmux:pane --bogus`), Claude Code aborts the command with `Shell command failed for pattern ...` but still shows the script's output, including the error line and usage. So errors keep exit code 2 and no `T_PANE_REPORT` workaround is needed.
- Not yet checked: the same behaviour in an interactive session, and whether `allowed-tools` avoids a permission prompt outside auto mode. Phase 2's smoke test covers both.

tmux 3.7 refuses a pane id as the `-t` of `new-window` ("can't specify pane here"), so `--window` first looks up the window that holds `$TMUX_PANE`. `--dry-run` shows that lookup as a literal `$(tmux display-message ...)` instead of running it.

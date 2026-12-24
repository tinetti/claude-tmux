# Implementation Spec: claude-tmux - Phase 1

**Contract**: ./contract.md
**Estimated Effort**: M

## Technical Approach

A Claude Code plugin named `tmux` with two slash commands, `/tmux:t-pane` and `/tmux:t-window` (bare `/t-pane` and `/t-window` resolve too when nothing else has those names). All of the logic is in two bash scripts under `bin/`. Each command `.md` is a thin wrapper that runs its script at expansion time with bash injection: `` !`"${CLAUDE_PLUGIN_ROOT}/bin/t-pane" $ARGUMENTS` ``. One cheap Haiku/low turn then echoes the result. Claude Code inserts `$ARGUMENTS` literally and the injected shell word-splits it, so `~` expands and `/mr:review 123 xhigh` arrives as three argv words. `t-pane` joins them back into a single prompt.

`bin/t-pane` parses **grammar C**:

```
t-pane [--dry-run] [--low|--medium|--high|--xhigh|--max] [--opus|--sonnet|--haiku|--fable]
       [--below | --window [--name <n>]] [--focus] [--] [payload ...]
```

- Leading `--flags` are options.
- After the flags, `--` forces **shell** mode and needs a payload.
- Otherwise an empty payload, or one whose first word starts with `/`, means **claude** mode.
- Anything else is **shell** mode.
- In shell mode, effort and model flags are an error.
- `--name` is valid only with `--window`.

`t-pane` builds one tmux argv:

- The launching pane is always targeted with `-t "$TMUX_PANE"`. The script runs after a model turn, so the active pane may have changed by then.
- The cwd is always `-c "$PWD"`, which is Claude's working directory and follows EnterWorktree and `/wt`.
- `-d` is added unless `--focus` is given.

The child runs as an argv after the tmux options, without a shell, so payload words are never re-parsed:

- claude mode: `env -u CLAUDECODE -u CLAUDE_CODE_CHILD_SESSION claude [--effort E] [--model M] ["<joined prompt>"]`
- shell mode: the payload words exactly as received

`--dry-run` prints that argv as a single line of `printf '%q '` words and exits 0 without calling tmux. The tests are built on this.

`bin/t-window` handles `--rename <name>`, which runs `tmux rename-window -t "$TMUX_PANE" <name>`, and `--new [name] [payload ...]`. For `--new`, the next word is the window name unless it starts with `/` or `-`. `t-window` then runs `exec t-pane --window [--name <name>] <rest>`, so it has no payload grammar of its own.

Scripts must run under macOS's stock **bash 3.2**: no associative arrays, `mapfile`, `${var,,}` or `[[ -v ]]`. Use `#!/usr/bin/env bash` and `set -euo pipefail`.

Work TDD, as the user's global AGENTS.md requires: write the failing dry-run case first, then make it pass.

## Decisions Considered and Rejected

_Carried from the contract; consult before making gap decisions._

- **Own repo tinetti/claude-tmux plus a marketplace entry.** Rejected: dotfiles-repo commands, or reviving the local claude-plugins fork's tmux plugin. Matches the one-repo-per-plugin direction; the fork has diverged.
- **Launch and window ops only.** Rejected: list/focus/kill, and result collection. Every example is a launch; the rest duplicates tmux keys or is a much larger project.
- **Commands prefixed `t-`.** Rejected: bare `pane`/`window`. User preference; avoids collisions.
- **Default split right with `-d`, so focus stays.** Rejected: moving focus, or a new window per launch. `--focus` and `--window` override.
- **Grammar C.** Rejected: grammar A with no escape, and an explicit `claude`/`run` subcommand. Matches the examples verbatim, and `--` handles `/usr/bin/top`.
- **Child inherits cwd only.** Rejected: mirroring the parent's model/effort or permission mode. Child flags are explicit, and the parent's live effort isn't readable.
- **just + bash + isolated `tmux -L` tests, with shellcheck.** Rejected: bats-core, and a Bun/TS launcher. Same style as the dotfiles justfile, with no extra dependencies.
- **Command `.md` runs the script through `!` injection, costing one Haiku/low turn.** Rejected: a UserPromptSubmit hook, and hook plus command. The documented path; a hook fires on every prompt.
- **Pass the prompt as claude's positional argument.** Rejected: send-keys after launch. A probe showed `claude "/help"` in tmux opens Help directly.
- **`t-window --new` delegates to `t-pane --window`, which gains `--name`.** Rejected: giving `--new` its own grammar. One code path and one test surface.
- **Every tmux call targets `$TMUX_PANE`, and the cwd is `$PWD`.** Rejected: untargeted calls using `#{pane_current_path}`. The active pane can change during the model turn, and `pane_current_path` diverges from Claude's cwd after a worktree switch.
- **Criteria assert minimum `PASS:` counts.** Rejected: bare recipe exit codes. A recipe could pass while covering only a few cases.
- **Docs and execution live in this repo, on `ideation/claude-tmux`.** Rejected: keeping them on a dotfiles branch. The isolation branch must be in the repo the phases commit to.

## Feedback Strategy

**Inner-loop command**: `just test-dry-run`

**Playground**: a test suite made of justfile recipes. Dry-run cases are pure argv comparisons that finish in milliseconds. One integration recipe drives a throwaway tmux server on its own `-L` socket.

**Why this approach**: nearly all of the risk is in the argument parser, which dry-run exercises exhaustively with no tmux side effects. The integration recipe covers only what dry-run can't see, which is real targeting and cwd.

## File Changes

All paths are relative to the repo root, `~/Projects/claude-tmux`. Work in the worktree `.worktrees/ideation-claude-tmux` on branch `ideation/claude-tmux`.

### New Files

| File Path | Purpose |
| --- | --- |
| `.claude-plugin/plugin.json` | Plugin manifest: name `tmux`, version `0.1.0`, description, author `{name: "John Tinetti", email: "john@tinetti.net"}`, repository `https://github.com/tinetti/claude-tmux`, keywords `["tmux","pane","window","claude","launcher"]` |
| `bin/t-pane` | Grammar C parser and launcher (`chmod +x`) |
| `bin/t-window` | `--rename` / `--new` (delegates to t-pane) (`chmod +x`) |
| `commands/t-pane.md` | Slash command wrapper for t-pane |
| `commands/t-window.md` | Slash command wrapper for t-window |
| `justfile` | Recipes `test` (runs the three below), `test-dry-run`, `test-integration`, `lint` |
| `README.md` | Install (`/plugin install tmux@tinetti`), usage table for every flag, the four examples, quoting caveat, out-of-tmux behaviour |
| `.gitignore` | Empty or minimal; `.worktrees/` is already ignored globally |

## Implementation Details

### Prerequisite

Run `brew install shellcheck`, since it's missing on this machine. Confirm `just`, `tmux` and `claude plugin validate --help` all work.

### bin/t-pane

**Pattern to follow**: the guard in `~/tinetti_dev_tools/files/home/.claude/hooks/tmux-pane-state.sh:21`, which checks `[ -n "$TMUX_PANE" ]`.

**Overview**: parses the flags, picks the mode, builds the tmux argv, then either prints it (dry-run) or `exec`s it.

```bash
# Parse loop (bash 3.2): consume leading --flags until the first non-flag word or `--`.
effort= model= layout=split name= focus= dry=0 force_shell=0
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) dry=1 ;;
    --low|--medium|--high|--xhigh|--max) effort=${1#--} ;;
    --opus|--sonnet|--haiku|--fable) model=${1#--} ;;
    --below) layout=below ;;
    --window) layout=window ;;
    --name) shift; name=${1:?t-pane: --name needs a value} ;;
    --focus) focus=1 ;;
    --) force_shell=1; shift; break ;;
    --*) die "unknown flag: $1" ;;
    *) break ;;
  esac
  shift
done
# mode: shell if force_shell, else claude if $# -eq 0 or "$1" == /*, else shell
```

The argv it produces, written as dry-run output lines with `$PWD=/tmp/w` and `TMUX_PANE=%9`:

```
/t-pane --low                 -> tmux split-window -t %9 -h -d -c /tmp/w env -u CLAUDECODE -u CLAUDE_CODE_CHILD_SESSION claude --effort low
/t-pane /mr:review 123 xhigh  -> tmux split-window -t %9 -h -d -c /tmp/w env -u CLAUDECODE -u CLAUDE_CODE_CHILD_SESSION claude /mr:review\ 123\ xhigh
/t-pane vi ~/Desktop/f.txt    -> tmux split-window -t %9 -h -d -c /tmp/w vi /Users/…/Desktop/f.txt
/t-pane --below htop          -> tmux split-window -t %9 -v -d -c /tmp/w htop
/t-pane --window --name r /x  -> tmux new-window -a -t %9 -d -c /tmp/w -n r env … claude /x
/t-pane --focus               -> (no -d)
```

`new-window` uses `-a -t "$TMUX_PANE"` so the window is inserted after the current one. A bare `-t <pane>` would collide with an existing window index.

**Key decisions**:

- Errors go to **stdout** as `t-pane: error: <msg>`, plus a one-line usage hint, and the exit code is 2. The text then reaches the conversation through `!` injection. Whether a non-zero exit aborts that injection is checked in the command-file loop below.
- The not-in-tmux check uses `$TMUX_PANE` and runs before dry-run returns, so it is testable.
- A successful real launch prints one confirmation line, for example `t-pane: opened <mode> in new <split|window>: <payload or "claude">`.

**Implementation steps**:

1. Write the `test-dry-run` recipe with the first case and watch it fail.
2. Add the parse loop and the mode logic.
3. Add the argv builder.
4. Add dry-run printing.
5. Add the remaining cases one at a time, each failing first.

**Feedback loop**:

- **Playground**: the `test-dry-run` recipe. Each case sets `TMUX_PANE=%9`, `cd`s to a fixed temp dir, compares `bin/t-pane --dry-run …` stdout and exit code to an expected value, and prints `PASS: <id>` or `FAIL: <id>` with a diff. The recipe exits non-zero on any FAIL.
- **Experiment**: write at least 12 named cases:
  - `claude-prompt`: `/mr:review 123 xhigh`
  - `claude-effort`: `--low`
  - `shell-vi`: `vi ~/Desktop/f.txt`
  - `bare`: no arguments
  - `dashdash-shell`: `-- /usr/bin/top`
  - `below`
  - `window`
  - `window-name`
  - `focus`
  - `model`: `--opus`
  - `model-effort`: `--opus --low`
  - `err-effort-shell`: `--low vi x`, expecting exit 2
  - `err-outside-tmux`: `TMUX_PANE` unset, expecting exit 2
  - `err-unknown-flag`
  - `err-name-without-window`
  - `cwd-is-pwd`: `PWD` differs from any pane path
- **Check command**: `just test-dry-run`

### bin/t-window

**Overview**: `--rename <name>` runs `tmux rename-window -t "$TMUX_PANE" "<name>"` and honours `--dry-run`. `--new [name] [rest…]` runs `exec "$(dirname "$0")/t-pane" --window [--name name] [--dry-run] rest…`.

**Key decisions**: for `--new`, the next word is the name unless it starts with `/` or `-`. A shell payload therefore needs a name or `--`, as in `/t-window --new edit vi f.txt` or `/t-window --new -- vi f.txt`. Document this in the README. With no flags, or an unknown flag, print usage and exit 2.

**Feedback loop**:

- **Playground**: dry-run cases in the same recipe.
- **Experiment**:
  - `win-rename`
  - `win-new-bare`
  - `win-new-name-claude`: `--new rev --low /mr:review 9`
  - `win-new-dashdash`
  - `win-err-noargs`
- **Check command**: `just test-dry-run`

### justfile test-integration

**Overview**: proves real targeting and cwd on a throwaway tmux server.

**Implementation steps**:

1. If `command -v tmux` fails, print `FAIL: tmux-missing` and `exit 1`. Never skip.
2. Set `sock=claude-tmux-test-$$` and `tmp=$(mktemp -d)`.
3. Start the server with `tmux -L $sock -f /dev/null new-session -d -x 200 -y 50 -c "$tmp"`, and register `trap 'tmux -L $sock kill-server; rm -rf "$tmp"' EXIT`.
4. Export `TMUX="$(tmux -L $sock display -p '#{socket_path}'),0,0"` so plain `tmux` calls in the scripts reach the test server. Read the first pane's id `P0` with `display -p '#{pane_id}'`.
5. Create a second window with `new-window -c "$tmp"` so that window is active.
6. Run `cd "$tmp/sub" && TMUX_PANE=$P0 bin/t-pane sleep 300`, using an absolute script path.
7. Assert and print `PASS:` lines:
   - `split-count`: the window containing `P0` now has 2 panes, and the other window still has 1.
   - `split-cwd`: the new pane's `#{pane_current_path}` is `$tmp/sub`, after resolving symlinks with `cd -P` / `pwd -P`, because macOS `/var` points to `/private/var`.
   - `split-command`: the new pane's `#{pane_current_command}` is `sleep`.
   - `focus-unchanged`: the active window is still the second window, and `P0` is still the active pane of its own window.
   - `below`: `--below sleep 300` produces a pane whose `#{pane_top}` is greater than `P0`'s.
   - `rename`: `TMUX_PANE=$P0 bin/t-window --rename renamed` renames `P0`'s window, even though the other window is active.
   - `new-window`: `TMUX_PANE=$P0 bin/t-window --new w3 -- sleep 300` creates a window named `w3`.
8. Exit non-zero if any assertion failed.

No real `claude` is launched in integration. Claude-mode argv is fully covered by dry-run.

**Feedback loop**: the check command is `just test-integration`, which must print at least 6 `PASS:` lines.

### commands/t-pane.md and commands/t-window.md

**Pattern to follow**: plugin command frontmatter, as in the old fork's `plugins/sidequest/commands/capture.md`.

```markdown
---
description: Open a tmux pane running claude (prompt/effort/model) or any shell command
argument-hint: "[--low|--medium|--high|--xhigh|--max] [--opus|--sonnet|--haiku|--fable] [--below|--window [--name N]] [--focus] [--] [/command args | shell command]"
allowed-tools: Bash("${CLAUDE_PLUGIN_ROOT}/bin/t-pane" *)
model: haiku
effort: low
---

!`"${CLAUDE_PLUGIN_ROOT}/bin/t-pane" $ARGUMENTS`

Reply with only the line(s) printed above, verbatim. Do not run anything else.
```

`t-window.md` is the same, using `bin/t-window` and its own hint.

**Feedback loop**:

- **Playground**: a real Claude session inside tmux, with the plugin loaded locally by `claude --plugin-dir <worktree>`. If that flag doesn't exist, run `/plugin marketplace add <worktree>` with a temporary local marketplace.
- **Experiment**:
  - `/t-pane --dry-run --low` should echo the argv.
  - `/t-pane --bogus` should show the error text.
  - `/t-pane vi /tmp/x` should open a right-hand pane while focus stays put.
- If the non-zero exit hides the error text, the invocation aborted. In that case, change error exits to `0` *only* when stdout is not a TTY and `T_PANE_REPORT=1` is set, and set that env var in the command line. Record what was observed in the README's Development section.
- **Check command**: `claude plugin validate .`

## Testing Requirements

| Test | Coverage |
| --- | --- |
| `just test-dry-run` | ≥12 grammar and error cases for t-pane, plus 5 t-window cases. Exact argv and exit codes. |
| `just test-integration` | ≥6 real-tmux assertions: count, cwd, command, focus, below, rename, new-window |
| `just lint` | `shellcheck bin/*` |
| `claude plugin validate .` | Manifest and command frontmatter |

**Manual**: the smoke test in the contract, running `/t-pane /mr:review <n> xhigh` and `/t-pane --low` in a real session, happens in Phase 2 after installing from the marketplace.

## Error Handling

| Error Scenario | Handling Strategy |
| --- | --- |
| `$TMUX_PANE` unset | `t-pane: error: not inside tmux`, exit 2 |
| Effort or model flag with a shell payload | `t-pane: error: --low applies only to claude (payload 'vi' is a shell command)`, exit 2 |
| Unknown flag | `t-pane: error: unknown flag --x`, plus usage, exit 2 |
| `--name` without `--window`, or `--name` with no value | Error, exit 2 |
| `--` with no payload | Error, exit 2 |
| tmux command fails (bad target, server gone) | Pass tmux's stderr through and use its exit code |

## Failure Modes

| Component | Failure Mode | Trigger | Impact | Mitigation |
| --- | --- | --- | --- | --- |
| t-pane | Pane lands in the wrong window | User switches panes during the Haiku turn | Split appears elsewhere | `-t "$TMUX_PANE"` on every call; integration `split-count` checks it |
| t-pane | Wrong cwd | Claude's cwd differs from the pane's shell cwd after EnterWorktree | Child opens in the old dir | Use `$PWD`; dry-run `cwd-is-pwd` checks it |
| t-pane | Prompt mangled | Prompt contains `'`, `;`, `$()` or `*` | The `!` shell breaks it or expands it | Documented quoting caveat; the input is the user's own, so self-inflicted only |
| t-pane | Child seen as a nested session | tmux server env carries `CLAUDECODE` | The child may not persist its session | `env -u CLAUDECODE -u CLAUDE_CODE_CHILD_SESSION` |
| t-pane | bash 4 syntax used | `/bin/bash` 3.2 is first on PATH | Syntax error | No bash 4 features; run shellcheck |
| commands | Error text not shown | Non-zero exit aborts the `!` injection | User sees an opaque abort | Experiment above; `T_PANE_REPORT` fallback |
| commands | Permission prompt or abort | `allowed-tools` pattern doesn't match the expanded path | Command aborts outside auto mode | Validate in a real session; adjust the quoting of the pattern |
| test-integration | False pass | tmux missing makes the recipe skip | Criterion passes untested | Hard `FAIL` and exit 1; at least 6 `PASS:` required |

## Validation Commands

```bash
just test-dry-run
just test-integration
just lint            # shellcheck bin/*
claude plugin validate .
just test            # all of the above except validate
```

## Rollout Considerations

Nothing is deployed in this phase. Commit on `ideation/claude-tmux`; publishing is Phase 2. Rollback means deleting the branch.

---

_This spec is ready for implementation. Follow the patterns and validate at each step._

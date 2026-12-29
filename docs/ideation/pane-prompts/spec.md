# Implementation Spec: Pane Prompts

**Contract**: ./contract.md
**Estimated Effort**: M

## Technical Approach

The command files stop putting `$ARGUMENTS` on a shell line. They pass it on stdin through a quoted heredoc to `bin/pane --raw` (or `bin/window --raw`). `pane --raw` scans the leading option words of the raw text. If it finds no new form, it runs `$SHELL -c "<pane> <raw text>"`, which expands the text the way the command line does today and re-enters the existing parser.

A new form takes two script calls, like `^`. The first call prints instructions. The model then makes one Bash call to `pane ... --launch-*` with its text on stdin, which opens the pane.

| Raw text | First call | Second call | stdin of the second call |
| --- | --- | --- | --- |
| `[opts] < request` | instructions | `pane [opts] --launch-prompt` | prompt |
| `[opts] --handoff text` | saves text to the brief file, instructions | `pane [opts] --launch-brief <file>` | brief |
| `[opts] --handoff < request` | creates the brief file, instructions | `pane [opts] --launch-both <file>` | prompt, separator line, brief |

The brief file doubles as the place the typed text waits between the calls, so there is no other state. If nothing is launched, it stays behind holding the user's text.

## Decisions Considered and Rejected

_Carried from the contract; consult before making gap decisions._

- **The launching session's model writes the prompt (`<`) or a brief (--handoff)** — rejected: passing only the typed words, or typed words plus a short context note. Typed words alone leave references unresolved.
- **`<` opens a request that runs to the end of the line** — rejected: `<...>` pairs, a --prompt flag, the word `claude`, `^ text`, a separate /ask command. User's choice; `claude ...` stays the word-for-word form.
- **Start the pane right away and show the text in the reply** — rejected: confirm first, or an opt-in --review flag. Every launch would take a second step.
- **Briefs go in an ignored folder inside the repo** — rejected: the plugin's data folder, or the system temp directory. The user wants them near the work.
- **Keep Haiku at low effort** — rejected: the session's own model. Both resolved every reference in one test; Haiku cost less.
- **Carry arguments through a quoted heredoc** — rejected: `$ARGUMENTS` on the shell line. Apostrophes and inner `>` fail there.
- **Generated text returns on stdin in one model-made Bash call** — rejected: the Write tool. Tested: pre-approved by `allowed-tools`; a control without the rule was blocked.
- **Test the raw intake directly and run the old tests unmodified** — rejected: comparing old PASS ids only. Existing cases pass ready-split arguments.
- **Ordinary payloads expand in the user's `$SHELL`** — rejected: "a shell". Bash and zsh treat unmatched globs differently.

## Feedback Strategy

**Inner-loop command**: `just test-dry-run | grep -v ^PASS`

**Playground**: the bash test recipes in `justfile`, plus a throwaway `tmux -L` server.

**Why this approach**: almost all logic is argument handling, which dry-run checks in seconds.

## File Changes

### New Files

None in the repo. `.handoffs/` is created at run time and ignores itself.

### Modified Files

| File Path | Changes |
| --- | --- |
| `bin/pane` | `--raw` intake, `--handoff`, instructions for the new forms, `--launch-prompt`, `--launch-brief`, `--launch-both` |
| `bin/window` | `--raw`: turn `--new [name] rest` into `--window [--name name] rest` text and forward it to `pane --raw` |
| `commands/pane.md`, `commands/window.md` | heredoc intake, follow printed instructions; window also allows `bin/pane` |
| `commands/help.md`, `README.md`, `CLAUDE.md` | document the forms, `.handoffs/`, limits and `test-live` |
| `justfile` | `raw-` and `prompt-` cases, `test-live` |
| `.claude-plugin/plugin.json` | version 0.5.0 |

## Implementation Details

### Raw intake (`bin/pane --raw`)

1. Read stdin and drop trailing newlines.
2. Scan words separated by whitespace. `--name` also skips its value, which may be quoted. `--handoff` is noted. Other `-*` words are options, except `--` and `--sh`, which end the scan as ordinary.
3. The first non-option word decides. Starting with `<`: a request, the rest of the text after `<`. `^`: ordinary. Otherwise: handoff text if `--handoff` was seen, else ordinary.
4. Ordinary: `exec "$SHELL" -c "<quoted $0> <raw text>"`.
5. New form: run the same way with only the option text, passing the form and text in the environment (`PANE_FORM`, `PANE_TEXT`). The parser reads and unsets them. Nothing from the user's text reaches a shell.

The existing parser learns `--handoff`. Without `PANE_FORM` it is an error, which covers a missing text and the combinations with `^`, `--` and `--sh`.

**Feedback loop**
- **Playground**: `raw-` and `prompt-` cases in `test-dry-run`, written first.
- **Experiment**: `~`, matching and non-matching globs, both quote types, `--sh`, `^`, `--`, empty; each awkward character in each form.
- **Check command**: `just test-dry-run | grep -v ^PASS`

### Instructions and launch (`bin/pane`)

**Pattern to follow**: the `^` block in `bin/pane`

1. Instructions start with `pane: < means` or `pane: --handoff means`. They quote the request, require resolving every reference (looking it up if needed), forbid additions nobody asked for, and say to run nothing and ask when a reference is unclear. A request for a command yields just that command.
2. `--launch-*` reads stdin, requires non-empty text, and accepts only an existing `.md` file directly inside this pane's `.handoffs/`.
3. The prompt of a brief launch is the text, a blank line, and a line naming the brief's absolute path.
4. A prompt starting with `-` gets a leading newline so claude does not read it as an option.
5. A prompt over 12000 bytes is an error, because tmux rejects messages over 16 KB. Handoff text is checked in the first call.
6. `--dry-run` on a launch prints the tmux command and leaves the brief file alone.

**Feedback loop**
- **Playground**: `test-integration` with a stub `claude` that records its argument.
- **Experiment**: multi-line prompt with `$(touch ...)`, backticks, quotes, trailing `;`; the brief path; clean `git status`.
- **Check command**: `just test-integration | grep -v ^PASS`

### Window delegation (`bin/window --raw`)

Prepend text only, with no payload parsing: `--new` becomes `--window`, followed by `--name` when the next word is a name by the existing rule (`<` does not start a name). Anything else runs through `$SHELL -c` like pane.

### Live check (`just test-live`)

Real `claude -p` with `--setting-sources project --permission-mode manual` against a throwaway tmux server whose `claude` is a recording stub. Plant one conversation, then fork it for each case and run the cases in parallel. Not part of `just test`.

## Testing Requirements

Dry-run ids start with `raw-` (at least 10) and `prompt-` (at least 18); integration ids with `prompt-` (at least 6); live ids with `live-` (at least 6). Every group must also have no `FAIL:` line.

### Manual Testing

- [ ] The three pane forms and one `/tmux:window --new` form in a real interactive session

## Error Handling

| Error Scenario | Handling Strategy |
| --- | --- |
| `<` or `--handoff` with nothing after it | `pane: error: ...`, exit 2 |
| `--handoff` with `^`, `--` or `--sh` | exit 2 |
| Launch with empty text, a missing separator or a bad brief path | exit 2, no pane |
| Prompt too long for tmux | exit 2, suggesting `--handoff` |

## Failure Modes

| Component | Failure Mode | Trigger | Impact | Mitigation |
| --- | --- | --- | --- | --- |
| Command file | Heredoc ends early | Text holds the exact delimiter line | Rest runs as shell | Long delimiter; documented limit |
| Raw intake | Different expansion | `$SHELL` differs from the session shell, or unexported variables | Payload differs from before | Documented |
| Instructions | Wrong reference | Model misreads the conversation | Pane does the wrong work | Reply shows the prompt; ask when unclear |
| Launch | Overwriting a file | Model passes a wrong path | Lost file | Path must be an existing brief |
| Briefs | Left behind | Nothing launched | Stray ignored file | Accepted |

## Validation Commands

```bash
just test-dry-run
just test-integration
just lint
claude plugin validate .
just test-live
```

## Rollout Considerations

Version 0.5.0 through a PR to main. Rollback: revert the PR.

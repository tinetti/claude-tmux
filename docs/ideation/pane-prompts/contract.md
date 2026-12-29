# Pane Prompts Contract

**Created**: 2026-12-28
**Readiness**: All 5 gates ready
**Status**: Approved
**Approval**: Express — single consolidated confirmation, no per-artifact review
**Supersedes**: None

## Problem Statement

During a long conversation, such as an ideation session, the user wants to hand the next piece of work to a new claude in a tmux pane by describing it in plain words: 'create a new worktree for phase 2 and then run /execute-spec for it'. The new session cannot see the conversation, so 'phase 2' and 'it' mean nothing to it. The user has to write out paths, branches and decisions by hand.

/tmux:pane also cannot take such text. A payload that does not start with `/` or `claude` runs as a program, and arguments are pasted into a shell line. Measured on Claude Code 2.1.358: an apostrophe fails with `unmatched '`, and an inner `>` is treated as a redirect.

## Goals

1. `/tmux:pane < request`, `/tmux:pane --handoff text` and `/tmux:pane --handoff < request` each open a working claude pane from one typed line, and the same forms work in `/tmux:window --new [name]`, with apostrophes, quotes, `$(...)`, backticks, `*`, `;`, `<`, `>` and newlines in the text arriving unchanged and never being executed.
2. The new session can act without seeing the launching conversation: a generated prompt or brief names the concrete paths and branches that the request refers to. When a reference is unclear, no pane opens and Claude asks.
3. Every existing /tmux:pane and /tmux:window invocation behaves as before, including `~`, glob and quote handling and `^`. Ordinary payloads are still expanded by the user's own shell; the only accepted difference is that unexported variables and aliases are not visible.

## Success Criteria

- [ ] Dry-run cases with ids starting `prompt-` cover, for pane: the three forms, options before the marker, each awkward character class in Goal 1, a `<` later in an ordinary payload staying ordinary, an empty request, --handoff with nothing after it, --handoff combined with `^`, `--` or --sh, and outside tmux; empty, incomplete, combined and outside-tmux cases are errors. For window --new they cover only what window handles: each form with and without a name, and one awkward text surviving delegation. The spec fixes the case ids. At least 18 pass and none fail. — check: `out=$(just test-dry-run) && ! printf '%s\n' "$out" | grep -q '^FAIL:' && [ "$(printf '%s\n' "$out" | grep -c '^PASS: prompt-')" -ge 18 ]` → exits 0
- [ ] The unmodified dry-run and integration tests from ba465ab pass against the new scripts. — check: `t=$(mktemp -d) && git archive ba465ab justfile | tar -x -C "$t" && cp -R bin "$t/" && (cd "$t" && just test-dry-run && just test-integration)` → exits 0
- [ ] Dry-run cases with ids starting `raw-` feed raw text through the new stdin intake for pane and window and get the argv expected today: `~`, a matching glob, a non-matching glob (an error, as in zsh), single and double quotes, `--sh '...'`, `^`, `--`, `--rename` and empty input. At least 10 pass and none fail. — check: `out=$(just test-dry-run) && ! printf '%s\n' "$out" | grep -q '^FAIL:' && [ "$(printf '%s\n' "$out" | grep -c '^PASS: raw-')" -ge 10 ]` → exits 0
- [ ] On an isolated tmux server, integration cases with ids starting `prompt-` show that a stub claude receives the exact multi-line prompt, that text containing `$(...)` is not executed, that a brief is written under .handoffs/ at the project root and its absolute path reaches the new session, and that `git status --porcelain` stays empty. At least 6 pass and none fail. — check: `out=$(just test-integration) && ! printf '%s\n' "$out" | grep -q '^FAIL:' && [ "$(printf '%s\n' "$out" | grep -c '^PASS: prompt-')" -ge 6 ]` → exits 0
- [ ] With real claude, the real command files, default permissions and user settings excluded, `just test-live` shows: all three forms launch with no permission denial from a planted conversation holding a stale spec beside the current one; the generated prompt or brief names the current spec and the phase 1 branch; --handoff text with an apostrophe, backtick, `$(touch sentinel)`, inner `>` and a newline arrives word for word with no sentinel file, for pane and for window; `/tmux:window --new name < request` launches; and an unresolvable reference opens nothing while the run succeeds and the reply asks about that reference. The recipe fails clearly if claude is missing or logged out. At least 6 pass and none fail. — check: `out=$(just test-live) && ! printf '%s\n' "$out" | grep -q '^FAIL:' && [ "$(printf '%s\n' "$out" | grep -c '^PASS: live-')" -ge 6 ]` → exits 0
- [ ] The scripts pass shellcheck and the plugin manifest and commands validate. — check: `just lint && claude plugin validate .` → exits 0
- [ ] In an interactive session inside tmux, the user's three forms, and one through /tmux:window --new, open panes that start the intended work, and the reply shows the generated prompt or the brief's path. — judgment call: The user runs the four commands in a real conversation and reads the reply and the new pane.

## Scope Boundaries

### In Scope

- Raw argument intake: pane.md and window.md pass $ARGUMENTS on stdin through a heredoc with a quoted, long, unlikely delimiter. Form detection lives only in bin/pane; bin/window handles its action and optional name, then forwards the remaining raw text. Ordinary payloads are expanded by the user's $SHELL. — The quoted heredoc was measured to carry every awkward character intact; using the same shell protects Goal 3.
- `<` as the first word after the options: everything after it is a request, and the launching session's model writes a self-contained prompt from it. It passes the text back to bin/pane on stdin in one pre-approved Bash call. — The user's first form. No closing mark is needed.
- `--handoff text`: the model writes a brief and passes it to bin/pane on stdin; the script saves the file. The new claude gets the user's text word for word plus the brief's absolute path. The script holds the text between the two calls in a uniquely named file under .handoffs/, so the model never retypes it. — The user's second form.
- `--handoff < request`: the model writes both the prompt and the brief. — The user's third form.
- Briefs live in .handoffs/ in the pane's starting directory (the project root, or $PWD with --here or outside git), which contains a .gitignore of `*`. — The user chose an ignored folder inside the repo; a self-ignoring folder needs no edit to tracked or global ignore files.
- The pane starts at once and the reply shows the generated prompt or brief path. An unclear reference opens nothing and asks. — User decision; matches how `^` behaves.
- The same three forms in /tmux:window --new [name], by delegating to pane. window.md also allows bin/pane and lets the model follow the printed instructions. — User decision; window already hands off to pane.
- A `just test-live` recipe using real claude, kept out of `just test`, plus README, help and CLAUDE.md updates. — Model behaviour needs its own check; it needs a login and network access and costs money.
- Distribution, not goal-driven: version 0.5.0 and a PR to main. — How this plugin is released.

### Out of Scope

- A review step before launch — The user chose to start right away.
- Forking the conversation into the new pane — Starts the new session with a large, used context; forking a session that is still open is undocumented.
- Worktree flags — The prompt asks the new claude to create the worktree.
- Automatic cleanup of old briefs — The files are small, ignored and easy to delete by hand.
- Inheriting the parent's permission mode, model or effort — Ruled out in the original claude-tmux contract; unchanged here.
- Raw-text handling for ordinary payloads, including `claude ...` — Goal 3 keeps today's shell expansion, so an unescaped apostrophe there still fails.
- Text containing the exact heredoc delimiter on its own line — The command file cannot guard against it; a long delimiter makes it very unlikely, and the README states the limit.

### Future Considerations

- A --fork flag for continuing a discussion in a new pane, once forking an open session has been tested

## Decisions Considered and Rejected

- **The launching session's model writes the prompt (`<`) or a brief (--handoff)** — rejected: Passing only the typed words, or typed words plus a short context note. Typed words alone leave references unresolved; the user preferred a generated prompt, and a separate brief when more context is needed.
- **`<` opens a request that runs to the end of the line** — rejected: `<...>` pairs, a --prompt flag, the word `claude`, `^ text`, or a separate /ask command. The user's choice; it needs no closing mark and leaves `claude ...` as the word-for-word form.
- **Start the pane right away and show the text in the reply** — rejected: Confirm first, or an opt-in --review flag. Every launch would take a second step; a wrong prompt can be interrupted in the pane.
- **Briefs go in an ignored folder inside the repo** — rejected: The plugin's data folder under ~/.claude, or the system temp directory. The user wants briefs near the work, and the new session can read them without extra directory access.
- **Keep Haiku at low effort for the command** — rejected: Using the session's own model. In one test on a ~59k-token conversation both resolved every reference; Haiku's turn cost about $0.010 against $0.023. Its padding is handled by the instructions.
- **Carry arguments through a quoted heredoc** — rejected: Keeping $ARGUMENTS on the shell line. Measured: apostrophes and inner `>` fail on the shell line and arrive intact through the heredoc.
- **Generated text returns to bin/pane on stdin in one model-made Bash call** — rejected: The Write tool, or leaving the channel unstated (pre-critic plan). Tested under default permissions with user settings excluded: the multi-line call ran with no denial, and a control without the allowed-tools rule was blocked.
- **Test the raw intake directly and run the old tests unmodified against the new scripts** — rejected: Comparing old PASS ids only (pre-critic plan). Success-criteria critic: existing cases pass ready-split arguments, so all could pass while `vi ~/file` was broken.
- **Ordinary payloads expand in the user's $SHELL** — rejected: Saying only 'a shell' (pre-critic plan). Hidden-dependency critic: today's expansion happens in zsh, and bash treats unmatched globs differently.

## Execution Plan

_Added during Phase 5 handoff. Pick up this contract cold and know exactly how to execute._

### Dependency Graph

```
Prompt and handoff launches
```

### Execution Steps

**Run the project** (recommended) — autopilot reads this contract, plans dependency waves, runs independent phases in parallel, and gates on failure:

```bash
/ideation:autopilot docs/ideation/pane-prompts/contract.md
```

**Or run it unattended** — a `/goal` is a durability wrapper around the same autopilot run: Claude re-checks the condition before it is allowed to stop, so failures get repaired and re-run. Generated by `contract-gen --print-goal`; this is the only copy of that string:

```
/goal Drive the Pane Prompts contract (pane-prompts) to completion with /ideation:autopilot.

1. Run `/ideation:autopilot docs/ideation/pane-prompts/contract.md`. All commits belong on branch ideation/pane-prompts — switch to it before any run.
2. It dispatches a BACKGROUND workflow. Wait for the completion notification — never start a second autopilot run while one is in flight.
3. Then run the ideation plugin's `scripts/verify.mjs` against `docs/ideation/pane-prompts/contract-data.json` and leave its VERIFY line in the conversation. Resolve the plugin's install directory first — `${CLAUDE_PLUGIN_ROOT}/scripts/verify.mjs` is a placeholder, not a shell variable, and bash will not expand it. That line is the only evidence this goal is judged on.
4. If anything failed, fix the spec or the implementation and go back to step 1. Autopilot skips phases that already have commits.

Done when the most recent VERIFY line reads fail=0 and commits=1/1 — or when two consecutive VERIFY lines are identical and still failing, in which case name the failing checks and stop, because a contract whose checks have rotted must not trap the run.
```

**Or run phases manually** in dependency order:

**Strategy**: Sequential

1. **Phase 1** — Prompt and handoff launches _(blocking)_

   ```bash
   /ideation:execute-spec docs/ideation/pane-prompts/spec.md
   ```

---

_This contract was generated from brain dump input. Review and approve before proceeding to specification._

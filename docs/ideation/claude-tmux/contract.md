# claude-tmux Contract

**Created**: 2026-12-24
**Readiness**: All 5 gates ready
**Status**: Approved
**Approval**: Express — single consolidated confirmation, no per-artifact review
**Supersedes**: None

## Problem Statement

Spinning up a parallel Claude session or an editor beside the current one takes 4–5 manual steps: split the tmux pane, cd to the same directory or worktree, type `claude --effort low` (or similar), wait for it to boot, then paste the initial prompt such as `/mr:review 123 xhigh`. Changing effort in the current session to get a cheap side session is not an option, because it alters the session already in use.

The existing tinetti tmux plugin is stale, unpushed fork history (origin's tinetti/claude-plugins was reset to a waybill-only marketplace) and only makes Claude tmux-aware; nothing launches panes. The user already has a tmux-pane-state.sh hook that paints each Claude pane's working/waiting/attention state on its border, so spawned panes get status visibility for free.

## Goals

1. Each of the four target invocations — `/t-pane /mr:review 123 xhigh`, `/t-pane --low`, `/t-pane vi ~/Desktop/file.txt`, `/t-window --rename tmux-plugin-ideation` — completes in one typed line instead of 4–5 manual steps.
2. New panes open split to the right in the launching pane's current directory, and focus stays in the launching pane (overridable with --below, --window, --focus).
3. A spawned claude never changes the parent session's model or effort; --low/--opus etc. apply only to the child.

## Success Criteria

- [ ] Dry-run argv is correct for every grammar case: the four target examples, bare `/t-pane`, `--` forcing shell, --below, --window, --focus, model flags, combined model+effort, effort flag with a shell payload (error), outside tmux (error), and $PWD differing from the pane's path (cwd = $PWD). Each case prints `PASS: <case-id>`. — check: `just test-dry-run | tee /dev/stderr | grep -c '^PASS:' | awk '$1>=12{ok=1} END{exit !ok}'` → exits 0 (recipe passes and at least 12 PASS lines)
- [ ] Real tmux on an isolated `tmux -L` socket: a split creates exactly one new pane, in the launching cwd, running the payload; the originating pane stays active; the split targets $TMUX_PANE even when another pane is active; t-window --rename and --new act on that server. The recipe fails (never skips) when tmux is absent and prints `PASS: <case-id>` per assertion. — check: `just test-integration | tee /dev/stderr | grep -c '^PASS:' | awk '$1>=6{ok=1} END{exit !ok}'` → exits 0 (recipe passes and at least 6 PASS lines)
- [ ] The bin/ launcher scripts pass shellcheck. — check: `shellcheck bin/*` → exits 0
- [ ] The plugin manifest and command files are valid. — check: `claude plugin validate .` → exits 0
- [ ] The tinetti marketplace on origin/main lists the `tmux` plugin (github source tinetti/claude-tmux) next to waybill. — check: `git -C ~/Projects/claude-plugins fetch -q origin && git -C ~/Projects/claude-plugins show origin/main:.claude-plugin/marketplace.json | jq -e '.plugins[] | select(.name=="tmux" and .source.repo? == "tinetti/claude-tmux")'` → exits 0
- [ ] The origin/main marketplace validates. — check: `rm -rf /tmp/cp-main && git -C ~/Projects/claude-plugins worktree add -f --detach /tmp/cp-main origin/main >/dev/null && claude plugin validate /tmp/cp-main; rc=$?; git -C ~/Projects/claude-plugins worktree remove --force /tmp/cp-main; exit $rc` → exits 0
- [ ] In a real Claude session inside tmux, `/t-pane /mr:review <n> xhigh` and `/t-pane --low` open a right-hand pane running claude with the prompt / effort, and the parent session's effort is unchanged. — judgment call: User runs both commands after installing from the marketplace and eyeballs the new panes and the parent's statusline effort.

## Scope Boundaries

### In Scope

- bin/t-pane: grammar C parser (leading flags → options; payload starting with `/` or empty → claude; otherwise shell; `--` forces shell) with effort flags --low|--medium|--high|--xhigh|--max, model flags --opus|--sonnet|--haiku|--fable, layout flags --below|--window [--name <n>]|--focus, and --dry-run printing the tmux argv; launching cwd is $PWD of the invoking shell (Claude's working directory, so worktrees switched via EnterWorktree / /wt are honoured) — Every target example depends on it; dry-run makes it testable without tmux side effects.
- Launch via `tmux split-window -t "$TMUX_PANE" -h -d -c "$PWD"` (default); every tmux call targets $TMUX_PANE so a pane switch during the command's model turn cannot misdirect it; claude children run under `env -u CLAUDECODE -u CLAUDE_CODE_CHILD_SESSION` with the prompt as claude's positional arg — Placement and inheritance decisions; env scrub avoids the child being treated as a nested session. Probe confirmed positional `/cmd` runs the slash command.
- bin/t-window: --rename <name> renames the window containing $TMUX_PANE; --new [name] [payload] delegates to `t-pane --window --name <name>` (no grammar of its own) — Fourth target example plus the chosen MVP window op.
- commands/t-pane.md and commands/t-window.md: run the script via !`"${CLAUDE_PLUGIN_ROOT}/bin/…" $ARGUMENTS`, allowed-tools scoped to that script, model haiku / effort low, body tells the model to echo the result only — Chosen mechanism — documented path, one cheap turn.
- Clear errors: not inside tmux ($TMUX_PANE unset, same guard as tmux-pane-state.sh); effort/model flag combined with a shell payload; unknown flag — Grammar consistency and the out-of-tmux failure mode.
- Repo scaffolding (repo already bootstrapped: ~/Projects/claude-tmux, main has an empty initial commit, origin = git@github.com:tinetti/claude-tmux.git; work on branch ideation/claude-tmux in .worktrees/ideation-claude-tmux): .claude-plugin/plugin.json (name `tmux`), justfile with test / test-dry-run / test-integration / lint, README with usage — Own-repo decision and the chosen just + bash + tmux -L test harness.
- Publish (distribution step, not goal-driven): push main and ideation/claude-tmux to the existing empty public github tinetti/claude-tmux, open a PR into main; PR adding a `tmux` entry and README bullet to tinetti/claude-plugins (branched from origin/main); user merges both PRs, then refresh the marketplace and install tmux@tinetti — Done = installable from the marketplace like waybill.

### Out of Scope

- Listing, focusing or killing spawned panes — User chose launch + window ops; tmux prefix keys already do this and tmux-pane-state.sh already shows status.
- Collecting a spawned pane's results back into the parent session — True orchestration needs completion detection and output capture — a different, much larger project.
- Inheriting the parent's model, effort or permission mode — User chose cwd-only inheritance; children start from settings.json defaults plus explicit flags.
- Zero-turn UserPromptSubmit hook — Rejected in favour of the documented command path; a hook would run on every prompt in every session.
- Reviving ~/Projects/claude-plugins/plugins/tmux — Stale unpushed fork history diverged from origin's reset; it is tmux-awareness, not launching.

### Future Considerations

- A /t-panes list/focus/kill command if launch volume makes the tmux keys tedious
- Zero-turn hook mode if the one Haiku turn proves annoying
- Optional inheritance of the parent's effort/model once Claude Code exposes it

## Decisions Considered and Rejected

- **Own repo tinetti/claude-tmux plus a marketplace entry** — rejected: Commands in the tinetti_dev_tools dotfiles repo, or reviving the local claude-plugins fork's tmux plugin. Matches the marketplace's one-repo-per-plugin direction; the fork is 102 commits diverged from origin's reset.
- **Launch + window ops only** — rejected: Adding list/focus/kill, or result collection back into the parent. All four examples are launches; the rest duplicates tmux keys or is a much larger orchestration project.
- **Commands prefixed t- (t-pane, t-window)** — rejected: Bare pane / window. User preference; gives /tmux:t-pane and bare /t-pane without collisions.
- **Default split right with -d (focus stays)** — rejected: Split right moving focus; new window per launch. User keeps working where they typed; --focus and --window override.
- **Grammar C: leading flags, `/`-or-empty payload → claude, else shell, `--` forces shell** — rejected: Grammar A without escape; explicit `claude`/`run` subcommand. Matches the examples verbatim and still handles payloads like /usr/bin/top.
- **Child inherits cwd only** — rejected: Mirror parent model/effort; inherit permission mode. 'Without changing my current effort' means child flags are explicit; parent's live effort may not be readable.
- **just + bash + isolated `tmux -L` socket tests, shellcheck lint** — rejected: bats-core; Bun/TS launcher with bun test. Same style as the dotfiles justfile, no extra dependencies for a ~100-line launcher.
- **Command .md runs the script via !`` bash injection (one Haiku/low turn)** — rejected: UserPromptSubmit hook; hook + command fallback. Documented path; a hook fires on every prompt and adds a second code path to test.
- **Pass the initial prompt as claude's positional argument** — rejected: Launch claude then tmux send-keys the prompt. Probe: `claude "/help"` in an isolated tmux opened straight to the Help screen, so no timing-dependent send-keys is needed.
- **t-window --new delegates to t-pane --window (adds --name)** — rejected: t-window --new with its own payload grammar (pre-critic plan), or dropping --new. Over-engineering and scope-creep critics flagged two entry points into one launch path; delegating keeps the user's chosen --new with a single code path and test surface.
- **All tmux calls target $TMUX_PANE; launching cwd is $PWD** — rejected: Untargeted tmux calls using #{pane_current_path} (pre-critic plan). Hidden-dependency critic: the script runs after a model turn, so the active pane may have changed, and pane_current_path diverges from Claude's cwd after EnterWorktree.
- **Criteria assert PASS-line floors and validate the origin/main marketplace** — rejected: Bare `just test-*` exit codes and a jq-only marketplace check (pre-critic plan). Success-criteria critic: a recipe written in the same phase could pass while covering a few cases; jq presence is not validation.
- **Ideation docs and execution live in the new repo on branch ideation/claude-tmux** — rejected: Keeping docs on a tinetti_dev_tools branch with express committing there. The code lives in tinetti/claude-tmux; express's isolation branch must be in the repo the phases commit to.

## Execution Plan

_Added during Phase 5 handoff. Pick up this contract cold and know exactly how to execute._

### Dependency Graph

```
Build the plugin locally
  └── Publish and register  (blocked by Build the plugin locally)
```

### Execution Steps

**Run the project** (recommended) — autopilot reads this contract, plans dependency waves, runs independent phases in parallel, and gates on failure:

```bash
/ideation:autopilot docs/ideation/claude-tmux/contract.md
```

**Or run it unattended** — a `/goal` is a durability wrapper around the same autopilot run: Claude re-checks the condition before it is allowed to stop, so failures get repaired and re-run. Generated by `contract-gen --print-goal`; this is the only copy of that string:

```
/goal Drive the claude-tmux contract (claude-tmux) to completion with /ideation:autopilot.

1. Run `/ideation:autopilot docs/ideation/claude-tmux/contract.md`. All commits belong on branch ideation/claude-tmux — switch to it before any run.
2. It dispatches a BACKGROUND workflow. Wait for the completion notification — never start a second autopilot run while one is in flight.
3. Then run the ideation plugin's `scripts/verify.mjs` against `docs/ideation/claude-tmux/contract-data.json` and leave its VERIFY line in the conversation. Resolve the plugin's install directory first — `${CLAUDE_PLUGIN_ROOT}/scripts/verify.mjs` is a placeholder, not a shell variable, and bash will not expand it. That line is the only evidence this goal is judged on.
4. If anything failed, fix the spec or the implementation and go back to step 1. Autopilot skips phases that already have commits.

Done when the most recent VERIFY line reads fail=0 and commits=2/2 — or when two consecutive VERIFY lines are identical and still failing, in which case name the failing checks and stop, because a contract whose checks have rotted must not trap the run.
```

**Or run phases manually** in dependency order:

**Strategy**: Sequential

1. **Phase 1** — Build the plugin locally _(blocking)_

   ```bash
   /ideation:execute-spec docs/ideation/claude-tmux/spec-phase-1.md
   ```

2. **Phase 2** — Publish and register _(blocking)_

   ```bash
   /ideation:execute-spec docs/ideation/claude-tmux/spec-phase-2.md
   ```

---

_This contract was generated from brain dump input. Review and approve before proceeding to specification._

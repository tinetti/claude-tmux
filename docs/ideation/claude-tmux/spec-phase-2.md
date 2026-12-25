# Implementation Spec: claude-tmux - Phase 2

**Contract**: ./contract.md
**Estimated Effort**: S

## Technical Approach

This phase is distribution only, with no new plugin code. It publishes `ideation/claude-tmux` to the existing empty public GitHub repo `tinetti/claude-tmux` and opens a PR into `main`. It then registers the plugin in the `tinetti` marketplace (`tinetti/claude-plugins`) with a second PR. After the user merges both PRs, it refreshes the marketplace, installs `tmux@tinetti`, and runs the manual smoke test.

Every step that reaches outside this machine is **outward-facing**. **Stop and ask the user before the first `git push`**, and never merge a PR yourself: merging is the user's step. The local `~/Projects/claude-plugins` checkout is stale fork history that has diverged from `origin/main` and shares no merge base with it. **Never branch from, push or reset its local `main`.** Branch from `origin/main` in a worktree.

## Decisions Considered and Rejected

_Carried from the contract; consult before making gap decisions._

- **Own repo tinetti/claude-tmux plus a marketplace entry.** Rejected: dotfiles-repo commands, or reviving the local fork's tmux plugin. One repo per plugin; the fork has diverged by 102 commits.
- **Criteria validate the origin/main marketplace.** Rejected: a jq-only presence check. Presence is not validation.
- **Docs and execution live in tinetti/claude-tmux on `ideation/claude-tmux`.** Rejected: a dotfiles branch. The isolation branch must be in the repo the code is in.
- **Command `.md` plus `!` injection.** Rejected: a UserPromptSubmit hook. Relevant to the smoke test: expect one quick Haiku turn per command.

## Feedback Strategy

**Inner-loop command**: `claude plugin validate .` (in the claude-plugins worktree)

**Playground**: CLI tools: `git`, `gh`, `jq` and `claude plugin`.

**Why this approach**: the only artifact this phase edits is `marketplace.json` plus a README bullet. Validation is the tightest loop.

## File Changes

### New Files

None.

### Modified Files (in `tinetti/claude-plugins`, branch `feat/add-tmux-plugin`)

| File Path | Changes |
| --- | --- |
| `.claude-plugin/marketplace.json` | Append a `tmux` entry shaped like waybill's: `{"name":"tmux","source":{"source":"github","repo":"tinetti/claude-tmux"},"description":"Launch claude sessions (with prompt/effort/model) or any command in new tmux panes/windows: /t-pane, /t-window.","repository":"https://github.com/tinetti/claude-tmux","author":{"name":"John Tinetti","email":"john@tinetti.net"},"keywords":["tmux","pane","window","launcher"]}` |
| `README.md` | Add a bullet for `tmux` and its install command, matching the existing waybill bullet |

## Implementation Details

### 1. Publish claude-tmux

1. Confirm `just test` and `claude plugin validate .` pass on `ideation/claude-tmux`.
2. **Ask the user** before pushing (AskUserQuestion: "Push main and ideation/claude-tmux to github tinetti/claude-tmux and open a PR?"). The answer must be yes before continuing.
3. Run `git -C ~/Projects/claude-tmux push -u origin main`. This pushes only the empty initial commit and sets the default branch.
4. From the worktree, run `git push -u origin ideation/claude-tmux`.
5. Run `gh pr create --repo tinetti/claude-tmux --base main --head ideation/claude-tmux`. The title is "Add tmux plugin: /t-pane and /t-window". The body covers what changed, why and the tradeoffs, the commands run with their outputs (`just test` and `claude plugin validate .`), caveats such as the quoting caveat, the model id, and the attribution footer.

### 2. Register in the marketplace

1. Run `git -C ~/Projects/claude-plugins fetch origin`.
2. Run `git -C ~/Projects/claude-plugins worktree add --no-track -b feat/add-tmux-plugin .worktrees/feat-add-tmux-plugin origin/main`.
3. In that worktree, edit `marketplace.json` and `README.md` as described in File Changes.
4. Run `jq . .claude-plugin/marketplace.json` and `claude plugin validate .`, and require both to exit 0.
5. Commit. You already have the user's go-ahead from step 1.2 for pushing *this* session's branches; if the user limited that go-ahead to claude-tmux, ask again here.
6. Push `feat/add-tmux-plugin`, then run `gh pr create --repo tinetti/claude-plugins --base main`.

**Feedback loop**:

- **Playground**: the claude-plugins worktree.
- **Experiment**: validate with the new entry present, and confirm `jq '.plugins | length'` went up by exactly 1 and the waybill entry is unchanged.
- **Check command**: `claude plugin validate .`

### 3. Human gate: merge, install and smoke test

1. Hand both PR URLs to the user and **wait** until they say both are merged. Do not merge them yourself.
2. Run `claude plugin marketplace update tinetti` and then `claude plugin install tmux@tinetti`. If the CLI forms differ, ask the user to run `/plugin marketplace update tinetti` and `/plugin install tmux@tinetti`.
3. Run the contract's acceptance commands for the marketplace criteria: the jq select on `origin/main`, and `claude plugin validate` on an `origin/main` worktree.
4. The user runs the smoke test in a real tmux Claude session: `/t-pane /mr:review <n> xhigh` and `/t-pane --low`. They confirm that a right-hand pane opens with the right prompt or effort, focus stays put, and the parent's effort is unchanged.
5. Clean up the claude-plugins worktree once its PR has merged.

## Testing Requirements

| Check | Coverage |
| --- | --- |
| `claude plugin validate .` (claude-plugins worktree) | Marketplace schema with the new entry |
| `git show origin/main:.claude-plugin/marketplace.json \| jq -e '.plugins[] \| select(.name=="tmux" and .source.repo? == "tinetti/claude-tmux")'` | Entry is live after the merge |
| Manual smoke test | End-to-end in a real session |

## Error Handling

| Error Scenario | Handling Strategy |
| --- | --- |
| Push rejected (auth, or a non-empty remote) | Stop and report the exact git error. Never force-push. |
| `origin/main` of claude-plugins has moved since the fetch | Re-fetch and rebase the feature branch before opening the PR |
| `claude plugin install` can't find `tmux@tinetti` | Marketplace not refreshed, or PR not merged. Re-run the update; check the jq criterion. |
| `/t-pane` not found after install | Restart the session (plugins load at start); check `claude plugin list` |

## Failure Modes

| Component | Failure Mode | Trigger | Impact | Mitigation |
| --- | --- | --- | --- | --- |
| Marketplace PR | Stale-base PR | Branching from the diverged local `main` | PR re-adds ten removed plugins | Branch only from `origin/main`; check the diff before opening the PR |
| Publish | Unapproved outward action | Pushing without asking | Violates the outward-facing rule | Explicit AskUserQuestion gate at step 1.2 |
| Install | Name clash | Another installed plugin uses `tmux` | Commands shadowed | Checked during ideation: none installed. Re-check `claude plugin list` before installing. |

## Validation Commands

```bash
# claude-tmux worktree
just test && claude plugin validate .
# claude-plugins worktree
jq . .claude-plugin/marketplace.json >/dev/null && claude plugin validate .
```

## Rollout Considerations

- **Rollback**: revert the marketplace PR, which removes the entry, then `claude plugin uninstall tmux@tinetti`.
- **Monitoring**: none. This is a personal tool.

---

_This spec is ready for implementation. Follow the patterns and validate at each step._

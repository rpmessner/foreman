# Brief: fm-2hj round 15 — passed checks on the merge ask, and the install step after a merge

Read `~/dev/utils/skills/skills/dispatch/builder.md` first: it is your rule page. Then read, in `tickets/fm-2hj.md` in the main checkout, owner instruction a5a8d92d31a8 (part 5 is this build) and every note after it that names docket-uba.11: they hold what was agreed with the docket coordinator.

## This build
- Ticket: fm-2hj
- Coordinator: Herdr terminal t109g
- Worktree: /home/rpmessner/dev/utils/foreman-worktrees/fm-2hj-r15-install on feat/fm-2hj-r15-install
- Base: cut from `feat/fm-2hj-r14-end-run` (PR 61, not merged yet; it contains PR 60). Do not rebase it.
- Main checkout (ticket repo): /home/rpmessner/dev/utils/foreman
- Report: /home/rpmessner/dev/utils/foreman/builds/fm-2hj/report-r15.md

## Why
Today a coordinator records which checks passed on a pull request and runs a project's install step after the merge. Foreman must do both so a ticket reaches usable with no coordinator.

## Agreed wire (docket-uba.11, wire stays version 2, optional fields on existing frames)
Docket's draft is at `~/dev/utils/docket-worktrees/docket-uba.11-foreman-close` (commit `ddce99ed` when this was written; not merged, in a fix round). Read `crates/docket-cli/tests/fixtures/connect.conversations` and `docs/specs/foreman.md` there.
- Merge ask content gains optional `checks`: an array of command strings, each of which really ran and passed at that exact `commit`. Passes only. With them, a project that needs no owner approval is answered `approved` at once; otherwise docket waits for the owner as today.
- Finish gains optional `after_merge`: an array of the exact declared post-merge commands foreman ran and verified. `finish.commit` stays the approved pull request head, never GitHub's merge commit.
- If `after_merge` is non-empty but misses a step docket knows, docket refuses the finish with `not_allowed` and quotes each missing command; the run keeps its state and a corrected finish under a new frame id is accepted. Comparison is exact after trimming surrounding whitespace; order does not matter. Absent or empty `after_merge` behaves as today.
- A failed install: `finish` with outcome `failed`, the reason in `summary`, `commit` the approved head, no `after_merge`.
- Foreman must not read docket's settings store. The project's install step is read from the committed `HEAD:.agents/closeout.toml` in the project checkout: TOML with exactly `target = '<text>'` and `install = '<command>'` (docket's reader: `declared_install` in `crates/docket-core/src/pull/receipt/store.rs` on that branch). No file, or an empty value, means no step.

`priv/docket_connect/connect.schema.json` must allow the new fields or foreman's own encoder refuses them. Copy the schema byte-for-byte from the draft worktree at its current commit and say so in `priv/docket_connect/PROVENANCE.md` (draft, commit id, to be re-copied at merge). Leave `connect.conversations` as it is; write your tests from the frames above.

## Goal
1. Checks. When the lead agent hands the run over for merging, it can name the check commands for this project (for example `mix precommit`). Foreman itself runs each one in the run's worktree at the pull request head it is about to pin (clean tree, `HEAD` equal to the pin), and puts on the merge ask only the commands that exited 0 at that commit. A failing or timed-out command means no merge ask: the lead is told which command failed with the end of its output, and the run goes on (it can fix and hand over again). No named checks means a merge ask without `checks`, as today. Checks are run again for a new head; a pass at an old head is never reused. Choose the smallest command shape for naming checks and report it.
2. Install. After foreman has verified the merge, if `HEAD:.agents/closeout.toml` in the project checkout declares an install, foreman brings the project checkout's base branch up to the merged commit by fast-forward only, runs the declared command there, and sends `finish` with outcome `merged` and `after_merge: [<that command>]` only when it exited 0. Read the declaration at the merged commit, so a pull request that changes it is honoured.
   - Foreman never stops, signals or restarts any process for this, and never forces the checkout: if the fast-forward is not possible, or the command fails or times out, the run finishes `failed` with a plain reason and nothing else is touched. Give the install its own generous time limit and report it.
   - A `not_allowed` refusal of the finish is shown on foreman's console with docket's quoted commands. Foreman does not guess and run them; the run stays as docket left it. Report what a person then does.
   - The worktree cleanup from PR 57 still happens after a verified merge, whatever the install result.
   - All of this survives a foreman restart at each step: the install is not run twice after it succeeded, and a crash during the install is reported and retried or failed by a rule you choose and report.
3. A project with no declaration finishes exactly as today, with no `after_merge`.

Look first at `Foreman.Connect.MergeGate`, `MergeLife`, `PullRequest`, `MergedWorkspace` and `RunJobs`. The state tables are the skeleton: add states, events and effects there.

## Limits
- Records-only pull requests (`records: true`) are the next round. Do not build them, but do not make them harder: the run will need a step between the verified merge and the finish.
- Keep the six docket messages. No docket command except `docket connect`. No script may be added to the repo.
- Do not change the lead-question commands or the saved-run commands.
- Never run `foreman run` against the real `docket connect`, and never run a real project's install. If you run the release, use a stand-in `docket` first on `PATH`, a separate lock, a separate runs folder, scratch Herdr terminals labelled `scratch=1` and throwaway repos with a harmless install command; remove them afterwards.
- Fetch deps in your own worktree (`mise exec -- mix deps.get`; plain `mix` may not find `erl`). `mix precommit` is the done gate. Do not push.

## Done when
- Tests that fail before your change for each numbered goal, using real temporary git repos where the existing merge tests do: a pass is sent, a failure is not and no ask is made, a new head re-runs; install runs once at the merged commit and its command is on the finish; no fast-forward, a failing install and a restart mid-way each end as described; a refused finish is shown and nothing is re-run.
- A test proves `checks` never contains a command that did not exit 0 at the pinned commit.
- The lead's start prompt says how to name checks; a test pins that wording.
- The report says what was tested, what was not, each choice this brief left to you, and the exact sentences the factory's foreman worker file should carry. Send the report path to the coordinator with `hc send t109g`.

# fm-0v5.24: Research Send back after retirement

## What changed

A current Docket Send back can move a retired research build from `reviewing` to `briefing`. Foreman rechecks the decision and all three resources, writes a prepare attempt to `loop.md`, and calls `launch.py prepare`. It starts one briefer only after dispatch records the matching `review → prepare` move and names a fresh brief. The briefer packet names the review and tells the briefer to pass every comment to the builder. The same Send back cannot launch a second revision. If a restart leaves the prepare or briefer outcome unknown, Foreman uses the existing `result-unknown` hold rather than trying either command again.

`factory.pin`:

```text
a9b49541994a7e335aed367797a8d0818e29dcbd 7aac0ec7dd2a1b1be98281604069136d027234c09259969e865b4d8159e3f1ff
```

`Foreman.BuildMachine.digest/0` equals the SHA-256 of the live skills `factory/factory.yaml`: `7aac0ec7dd2a1b1be98281604069136d027234c09259969e865b4d8159e3f1ff`. Skills main was `a9b4954` when the final gate started. It advanced to `758a769` during verification without changing the factory or its checker. `sk-xr6.65` was not on main at the gate or the final digest check, so no typed-abandonment change is in this build. No abandonment tests changed.

The generated `lib/foreman/build_machine.ex` row is:

```elixir
transition(:research_sent_back,
  from: :reviewing,
  to: :briefing,
  guard: [:research_ticket, :research_resources_retired],
  do: [launch_prepare: nil, start_briefer: nil],
  notes: [actor: :owner]
)
```

`/tmp/fm-0v5.24-probe/compare.exs` compiled the brief base and passing HEAD side by side. It compared the ordered kind, guard, destination, effects, and notes for each pair. All **989 existing state/event choices** are unchanged. The **23 new choices** are all for `research_sent_back`, including generated fallback coverage. The generated documentation records the same table. `git diff --check` passed. No file under `tickets/` changed, and `docket check --json` in the main checkout returned `valid: true` with no errors.

## What the runner reads

- `docket question ls --json`: rows with the exact `ticket` and `kind: "review"`, chosen by `(created, id)`, as in the Accept path. The latest must be uniquely identified, `answered`, and have `answer.review.decision: "send_back"`. `docket show <ticket> --json` must confirm the exact ID, an open or in-progress ticket, and `wayfinder:research`. An unreadable reply, unknown status or order, no current answer, an open review, a later Accept, or a mismatched ticket does not authorize preparation. A closed Accept still uses the existing retirement route.
- `loop.md`: the latest allowed stage must still be `review`. Read `Tickets`, `Worktree`, `Branch`, and the terminal for the current round or restart. Check for `enoent` on the recorded worktree, an empty successful `git branch --list -- <branch>` in the checkout returned by `docket branch --json` (the main checkout if no `code_repo` is linked), and absence of the recorded address in a successful `hc ls --all --json`. A finished terminal still counts as present. A missing terminal ID, a restart without a new address, a dangling worktree symlink, a malformed or failed response, or an unreadable or changed loop does not establish retirement. Retirement of an open research review does not write an `end` stage.
- `- Runner:` holds the `research-prepare` attempt. On success dispatch preserves it and appends `- Stage log:` with `from: "review"`, `to: "prepare"`, reason `owner sent back the retired research build`, and evidence beginning with `<review ID>; launch.py prepare --name …`. Foreman checks that stage, the previous stage history, and the fresh brief before starting the briefer. Replay uses that stage row as historical evidence of resource retirement, not the resources of the new build. It still checks the research label. The recorded move predicts `prepare` on a research ticket and `review` (disagreement) on a code ticket.

Actual Docket outputs from alternative seeded states of the same scratch question, with the common fields `id: "x-q-0000000000000001"`, `ticket: "x-1"`, `kind: "review"`, `created: "2026-12-19T20:00:00.101010101Z"`:

```json
{"status":"open","answer":null}
{"status":"answered","answer":{"review":{"decision":"accept","comments":[]}}}
{"status":"answered","answer":{"review":{"decision":"send_back","comments":[{"note":"notes/research/result.md","section":"","text":"Add a source."}]}}}
```

`docket show` returned `{"id":"x-1","status":"in_progress","labels":["wayfinder:research"]}` for open and sent back, and `status: "closed"` for Accept. Each answer was read both before and after the earlier build was retired. Before retirement, the worktree existed, `git branch --list -- feat/research` returned `+ feat/research`, and the supplied Herdr list contained finished `t1`. After retirement, the filesystem check reported no worktree, Git returned no branch, and the supplied list was `{"terminals":[]}`. The stage stayed `build → review`, reason `coordinator started review`, in both snapshots.

## Scratch launch

`nice -n 19 python3 -uB /tmp/fm-0v5.24-probe/probe.py` ran from this build. The passing scratch checkout was `/tmp/fm-0v5.24-probe/run-7hi2qb_u/demo`. The probe used real offline Docket reads, real Git worktrees, and the real skills scripts. It stubbed Herdr, preview cleanup, and Docket stage writes, and wrote no owner records in a tracked repo.

```text
/usr/sbin/python3 -S ~/dev/utils/skills/skills/dispatch/scripts/closeout.py retire x-1 --review
check_retire x-1: ok
sync_main main: ok
ticket x-1: unchanged, waiting on research review (x-q-0000000000000001)
remove_terminals t1: ok removed t1
remove_tree /tmp/fm-0v5.24-probe/run-7hi2qb_u/build: ok
remove_branch feat/research: retired a build with no changes

/usr/sbin/python3 -S ~/dev/utils/skills/skills/dispatch/scripts/launch.py prepare x-1 --name x-1-build --branch feat/research
Preparing worktree (new branch 'feat/research')
stage x-1: review -> prepare
/tmp/fm-0v5.24-probe/run-7hi2qb_u/demo/builds/x-1/brief-r2.md
```

The new stage row had `graph: "allowed"` and evidence `x-q-0000000000000001; launch.py prepare --name x-1-build --branch feat/research`. The first report was unchanged. In Herdr `t7d0`, the built release read this real Docket and dispatch evidence and predicted `prepare` for research and `review` with the research label removed. It exited 0. No runner or watcher started against a tracked repo.

## Red and green evidence

| Seam | Red observed | Green evidence |
| --- | --- | --- |
| Generation | The live blueprint against the old table reported `lib/foreman/build_machine.ex differs from pinned generation; run mix foreman.factory.generate`. The illegal-edge fixture reported `row 47 (jumped)` instead of `row 46 (jumped)`. | Regenerated both artifacts. `mix foreman.factory.generate --check` returned 11 stages, 9 workers, 0 errors. The fixture still requires rejection of the same illegal edge. |
| Pure guard | The constant-false guard failed `research send-back requires affirmative absence of all three earlier resources`: `Expected truthy, got false`. | Only three verified `:gone` facts pass. Present, missing, and unknown values all fail. |
| Drive | In `a retired research Send back prepares once and starts one fresh briefer across restart`, the unmodified driver gave `left: :reviewing; right: :briefing`. | Scratch tests assert the attempt is written before the script, count one prepare and one new briefer across restart, and rebuild two interrupted log prefixes. No send-back launch for Accept, open review, later Accept, consumed Send back, code, present resources, or unreadable Herdr. |
| Model | New table and old model: `<<"unknown model event", "research_sent_back">>`. Each guard-removal mutant is rejected with `Invariant ResearchPrepareRequiresRetiredResearch is violated.` | TLC explored 430,601 generated states, 5,846 distinct states, 0 left on queue, depth 28. All nine invariants and the deadlock check passed. |
| Watch | Before wiring, both recorded Send back cases gave `runner_to: nil` instead of `prepare` and `review`. | A research move agrees and a code move disagrees. A normal `start → select → prepare` agrees on both moves with the compiled digest. |

## Review findings

- **Standards: Ready.** The generated FSM owns the choice, with a pure guard and named effects. The Docket selector keeps the Accept ordering and validation. The diff does not change the generator, DSL, or unrelated effects. No Critical or Important findings remain.
- **Spec: Ready.** Checked the real launch form, the fresh brief and old report, the restart behavior, and the accepted-research and code paths. Corrected the test evidence to match dispatch's actual format, which omits the ticket from the command stored in the stage row. The scratch briefer test supplies the same deadline field as skills so a live briefer remains in `briefing` after restart. No open spec findings.
- **Risk: Ready within scope.** The safety fact is that a prepare call needs an exact recorded attempt and a current Send back with all three resources absent. The scratch suite proves at level 4 that the runner holds on an unconfirmed result rather than launching again. The release probe independently verifies replay on real record output. Docket, Git, and Herdr are not one transaction. Dispatch rereads the resources and decision, but no cross-process lock binds the owner answer to the transition. Foreman will not start a briefer without the corresponding dispatch receipt.

## Final gates

Passing HEAD: `1c48bc3398e9980ed74346bdfad95867da23f34b`. The exact recorded gate list is `mix precommit`. From `~/dev/utils/foreman`, Herdr `t7d7` ran:

```sh
env ERL_FLAGS='+S 2:2' FOREMAN_SKILLS_CHECKOUT="$HOME/dev/utils/skills" \
  HOUSE_GUARD_CHECK_FILE="$HOME/dev/utils/skills/pi/house-guard/check-file.py" \
  nice -n 19 python3 "$HOME/dev/utils/skills/skills/dispatch/scripts/closeout.py" \
  gate fm-0v5.24 --gate 'mix precommit'
```

Exit 0: `check_gate fm-0v5.24: ok` and `gates chore/fm-0v5.24-pin-send-back: ok`. `builds/fm-0v5.24/gates.json` pins the commit. The gate ran the parallel suite with warnings as errors. Herdr `t7gw` ran `mix test --warnings-as-errors --max-cases 1` with the same skills and guard paths and `ERL_FLAGS='+S 4:4'` on that HEAD: **308 tests, 0 failures in 1661.1 seconds**. The worktree is clean. Terminals `t7bp` (stopped probe), `t7cg` (focused tests), `t7d0` (release probe), `t7d7` (gate), and `t7gw` (serial suite) are left for coordinator removal. No push or PR.

## Follow-up work

`mix foreman.factory.generate --check` verifies the pinned Git blob and generated files, not the working checkout's live factory. A separate warning when the live file is available and its digest differs would catch Phase W drift without invalidating historical-pin checks. No generator change here.

When the typed-abandonment blueprint lands, bump the pin and wire its runner guard in the follow-up. The read is `docket instruction list --json` or its ticket-scoped form: only a row with `id`, `kind: "abandon"`, the exact `ticket`, `build.brief`, `build.terminal`, `reason`, `acceptance`, and `state: "pending"` can authorize the current build. Match the active brief and effective terminal, reread the acceptance before action, verify retirement, then record the outcome through the skills command. The installed Docket returned `[]` in the main checkout. No typed owner action was wired or exercised here.

## Not verified

No live owner decision, real Herdr builder launch, or concurrent owner change during prepare was exercised. The scratch launch used real Docket reads and Git, but stubbed the Herdr and preview effects. The briefer and interruption tests used dispatch stubs.

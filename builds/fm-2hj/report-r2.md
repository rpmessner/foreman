# fm-2hj, slice 2: Docket connection and run snapshots

## What changed

- `Foreman.Connect.step/3` consumes one Docket line or a local event. It returns the updated state, validated JSON lines, and effects as data. The caller must save any `:persist` effect before using the new state or sending its lines. No code in this slice starts a process, opens a terminal, or merges.
- `Foreman.Runs` writes one snapshot per run and reports unreadable files by name without deleting them. A reopened store supplies the runs in `hello`, the handled Docket IDs, and the unacknowledged outbound frames.
- `priv/docket_connect/` contains the byte-identical schema and conversations from Docket PR 656, pin `bae8a014017887c65593b148c23f3faf4f563d36`. No dependencies, existing modules, or old runner paths changed.

## Run state table

These are the rows in `lib/foreman/connect/run_life.ex`, in guard order for each pair. `unseen` is initial. Any pair without a matching row is invalid. The generated matrix in `test/fixtures/docket_connect/life.matrix.md` expands every group and includes each invalid pair. Tests check the matrix and Mermaid diagram against the code.

| From | Event | Guard | To | Effect |
| --- | --- | --- | --- | --- |
| `unseen` | `start` | `declined?` | `finished` | `decline` |
| `unseen` | `start` | none | `offered` | `accept` |
| `offered`, `working` | `progress` | `allowed_stage?` | `working` | `record_stage` |
| `offered`, `working` | `progress` | fallback | stay | `name_allowed_stages` |
| `working` | `ask` | `allowed_ask?` | `waiting` | `open_ask` |
| `working` | `ask` | fallback | stay | `blocked_ask` |
| `waiting` | `answer` | `matching_answer?` | `working` | `deliver_answer` |
| `waiting` | `answer` | fallback | stay | `stale_answer` |
| `offered`, `working`, `waiting` | `stop` | none | `stopping` | `stop_run` |
| `offered`, `working`, `waiting`, `stopping` | `finish` | `agent_only_done?` | stay | `foreman_only_finish` |
| `offered` | `finish` | `can_decline_offer?` | `finished` | `record_finish` |
| `working`, `waiting`, `stopping` | `finish` | `can_finish?` | `finished` | `record_finish` |
| `working`, `waiting`, `stopping` | `finish` | fallback | stay | `blocked_finish` |

## Recorded conversations

| Conversation | Docket lines passed to `step` | Foreman output compared with the recording |
| --- | --- | --- |
| Question, duplicate progress, lost answer acknowledgement | 4, 5, 8, 10, 12, 13, 16, 17, 20 | 3, 6, 7, 11, 15, 18, 19. The test copies the previously emitted line 7 as the transport duplicate at line 9. The test drops the acknowledgement returned for line 13, reopens the store at line 15, then checks the acknowledgement at line 18 and a single answer effect across both deliveries. |
| Changed PR head | 24, 25, 28, 29 | 23, 26, 27, 30. The test sets up a working run before line 23 and checks that `out_of_date` and `approved` name the respective pins. |
| Owner stop and unknown run | 33, 36, 38 | 34, 35. The test sets up a working run before line 33. Line 37 is a test-injected probe, not Foreman output. The test first proves that Foreman refuses to send progress for the missing run, then passes Docket's recorded refusal at line 38 to `step`. |

## Choices and open points

- The caller supplies one loaded default factory and allocates unique outbound frame IDs and per-run ask IDs. Foreman does not use Docket's project or checkout fields to select a factory. The factory loader is unchanged.
- Stage paths are arrays. Foreman permits a group path or its entry path, follows a nested `end` through the parent group's `to`, and treats root `end` as an exit rather than a progress stage. Without a blueprint, an empty path claims the run. Foreman accepts `done` only at a factory exit and only if both merge facts are explicitly false. An agent can send `done`, ask a question, or ask for pictures. Foreman alone can send other finishes or ask for merge approval.
- Foreman acknowledges known, valid Docket data frames and applies each ID once. It acknowledges a stray answer or stop for an unheld run without creating a record. A successful peer `hello` replays the durable outbox in order within each run. Foreman lists all held IDs in sorted order, including recorded finishes, and does not launch or rewrite runs from Docket's hello summary. This slice does not prune run records or ID history.
- Only Docket sends wire refusals. Invalid input returns a local `invalid` problem and no acknowledgement. An unsupported `hello` returns a local `out_of_date` problem and `:close_connection`. Whether Docket repeats a bad unacknowledged frame remains an open point with Docket. A null-ID refusal returns a separate grant diagnostic effect, not a run answer.
- A permanent refusal removes the outbound frame and records its ID, type, and refusal code on the run. The effect includes Docket's sentence and the rejected frame. Foreman does not roll back the run. Reconciliation is left to the executor slice. `unavailable` leaves the outbound frame eligible for retry. `merged` reports an existing merge, not permission to merge again. `unanswered` leaves no invented answer or pick.
- The caller chooses the store directory and owns its single writer. Foreman hashes each run ID for a safe filename, writes and syncs a private temp file in the same directory, closes it, and renames it over the old file. No directory handle stays open. The store ignores leftover temp files and checks each snapshot before loading it. It has no migration or pruning policy yet.

## Review notes

| Axis | Findings and verdict |
| --- | --- |
| Standards | The lifecycle uses the existing `Foreman.Fsm` DSL and returns effects as data. Added the exhaustive matrix, diagram, and randomized duplicate deliveries. No open findings. The legacy runner was not reviewed for unrelated changes. |
| Spec | The coordinator resolved the invalid-frame wire conflict, the offered-run decline exception, and the two replay exceptions above. Tests enforce the agent finish restriction and use a factory returned by `FactorySpec.load/1`. No open findings within this slice. Live agent and Docket behavior were outside scope. |
| Risk | The key safety fact is that a persisted answer survives a restart without being applied again, even if Docket did not receive the first acknowledgement. The replay drops that acknowledgement, reopens the real store, and checks both the single effect and the second acknowledgement. The store tests also prove durable retry and permanent refusal handling. These are level 4 proofs. Power loss and competing writers were not tested. No open blocking findings. |

## Verification

- Focused run: `MIX_DEPS_PATH=$HOME/dev/utils/foreman/deps ERL_FLAGS='+S 4:4' nice -n 19 mix test test/foreman/connect_test.exs test/foreman/connect_conversations_test.exs test/foreman/runs_test.exs --max-cases 4 --warnings-as-errors`. Result: **24 tests, 0 failures**.
- Red runs checked the missing response or state change at each seam. The test logs are `/var/tmp/fm-2hj-connect-{stage,finish,gates,replay,store,fixture,refusal,duplicate-refusal,review}-red.log`. For the three fixture tests, removing answer and stop acknowledgements made all three fail. For the final review tests, removing input deduplication or conditional routing, or changing a generated matrix cell, made the respective test fail.
- `cmp` passed for both vendored files against `/var/tmp/ofs/docket-wire-bae8a014/`. `git diff --check 78e4bd7a719f9a91f4f8b4feccc747c00c92cfd7...HEAD` passed. The worktree is clean.
- No live `docket connect`, agent launch, terminal launch by Foreman, GitHub operation, or live crash test. The later executor must verify or extend the persist-before-send ordering when it starts real work. This slice stores the protocol snapshot, not a durable agent launch request.

## Commits and final gate

- `63cf9c055b1ca92def01f5a5a9b51f490473f773` pins the Docket fixtures.
- `53379b1ec43f01537720c6daf903fe310a5bfd1a` adds the conversation and store.
- `e8194279f5ab57f1c5dec17661b5968297007b7e` adds replay and loaded-factory checks. This is the passing HEAD.

Gate invocation from the main checkout, in command order:

```sh
(cd ~/dev/utils/foreman && python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-2hj --gate-timeout 7200 --gate 'env FOREMAN_SKILLS_CHECKOUT=$HOME/dev/utils/skills HOUSE_GUARD_CHECK_FILE=$HOME/dev/utils/skills/pi/house-guard/check-file.py MIX_DEPS_PATH=$HOME/dev/utils/foreman/deps ERL_FLAGS='"'"'+S 2:2'"'"' nice -n 19 mix precommit')
```

Terminal `t108s` exited 0 on the first run. No test sessions were started. The receipt is `~/dev/utils/foreman/builds/fm-2hj/gates.json`.

```text
check_gate fm-2hj: ok
gates feat/fm-2hj-connect: ok
```

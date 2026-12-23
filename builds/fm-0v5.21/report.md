# fm-0v5.21 — Research close-out

## What changed

Foreman retires a single-ticket research build from review when Docket records a current Accept and the ticket is closed. It calls `closeout.py retire <id> --review`, not the code-build publish or merge path. Dispatch owns the durable close-out and end records. Foreman does not call it again after a matching end; if only close-out is on disk after a restart, it uses dispatch's documented retry to finish `end`. A returned command with no matching end enters the existing result-unknown hold, even on exit 0.

`factory.pin`:

```text
1c66e6fbb3940e5b1cd1f5000d3ee5c1ef4de67d 4abb15f3eae2e2ee51a5d9b56304bf753a11a5d39f1881dfed3f7ec9a9578b69
```

`Foreman.BuildMachine.digest/0`, `git -C ~/dev/utils/skills show 1c66e6f:factory/factory.yaml | sha256sum`, and SHA-256 of the live `~/dev/utils/skills/factory/factory.yaml` all returned `4abb15f3eae2e2ee51a5d9b56304bf753a11a5d39f1881dfed3f7ec9a9578b69`. This was skills main at launch. Its only blueprint delta was the research edge and row; no effects were deferred. The regenerated row:

```elixir
transition(:research_accepted,
  from: :reviewing,
  to: :closing,
  guard: :research_ticket,
  do: [retire_research: nil],
  notes: [actor: :owner]
)
```

Compiled both revisions side by side, comparing each pair's ordered kind, guard, target, effects and notes. All **966 existing choices were identical**; the 23 new pairs are all for `research_accepted`, with generated coverage for the other states. No file under `tickets/` changed. `docket check --json` in the main checkout reported `valid: true` and no errors.

## Docket contract

Drive reads `docket question ls --json`. It scopes rows to `kind: "review"` and this ticket, uses the same `(created, id)` order as Docket and dispatch, and requires the latest row to be `answered` with `answer.review.decision: "accept"`. It also requires a successful `docket show <id> --json` with the exact ID, `status: "closed"`, and a `labels` array containing `wayfinder:research`. It rechecks before calling retirement. Unreadable commands, malformed or unknown review status or order, no current review, wrong or missing ticket identity or label, any open review, a newer Send back, or an unclosed ticket cannot authorize retirement. The watch replay instead uses the coordinator's recorded acceptance reason and review ID as historical input and runs the table with the ticket's current verified Docket labels.

Actual answers decoded by Docket 0.1.0 from seeded scratch records:

```json
{"id":"x-q-0000000000000001","ticket":"x-1","kind":"review","created":"2026-12-19T20:00:00.101010101Z","status":"open","answer":null}
{"id":"x-q-0000000000000001","ticket":"x-1","kind":"review","created":"2026-12-19T20:00:00.101010101Z","status":"answered","answer":{"review":{"decision":"accept","comments":[]}}}
{"id":"x-q-0000000000000002","ticket":"x-1","kind":"review","created":"2026-12-19T21:00:00.101010101Z","status":"answered","answer":{"review":{"decision":"send_back","comments":[{"note":"notes/research/result.md","section":"","text":"Add a source."}]}}}
```

`docket show` returned `{"id":"x-1","status":"closed","labels":["wayfinder:research"]}` for the accepted fixture and `in_progress` for the open and sent-back fixtures. The later Send back left the earlier Accept in the question list. A read-only probe against an existing accepted ticket also returned `{"id":"docket-p9m.6","status":"closed","labels":["wayfinder:research"]}` and `docket-q-f39a3900cb8e52ff` as an answered Accept in `question ls`.

## Red and green evidence

| Seam | Red observed | Green |
| --- | --- | --- |
| Generator | Live blueprint against the old table: `lib/foreman/build_machine.ex differs from pinned generation`. The existing injected-edge fixture expected row 45; the same illegal edge was rejected as row 46. | Regenerated both artifacts; `mix foreman.factory.generate --check`: 11 stages, 9 workers, 0 errors. Snapshot mutation assertions unchanged except for the shifted row. |
| Guard | Constant-false stub: `BuildMachine.research_ticket(data, nil)` returned `false`, expected `true`. | Exact ID and research label reach `:closing`; code, absent or malformed labels, wrong ID and unreadable data fail the guard. |
| Drive | Accepted-closed fixture before wiring: expected `:closing`, got `:held`. | Script-backed tests cover no second call across a restart before observing end, recovery from a partial log, result-unknown hold, and the open, stale, wrong-ticket and code refusals. |
| Model | `<<"unknown model event", "research_accepted">>` on the new table and old model. Removing the new guard breaks `CloseoutRequiresMergeOrResearchAccept`. | TLC: 365,080 generated, 5,162 distinct, 0 queued, depth 28, eight invariants and deadlock check passed. All 20 model tests passed. |
| Watch | Research and code replay both gave `runner_to: nil`, instead of `close-out` and `review`, respectively. | The same recorded move on research agrees; on code the table refuses it and the watcher records disagreement. |

The focused runner, watch, guard and generator command finished with **26 tests, 0 failures**. The script-backed restart tests cover the boundary between dispatch's persisted end and Foreman's next poll; no separate runner result line is needed.

## Real scratch retirement

Probe: `nice -n 19 python3 -B /tmp/fm-0v5.21-probe.P771ZVZF/probe.py`. It used real Docket reads and a real, unchanged scratch Git branch and worktree. Herdr, devserve and the Docket stage writes were stubbed. The passing command ran once in `/tmp/fm-0v5.21-probe.P771ZVZF/run-myym7sx5/demo`:

```text
/usr/sbin/python3 -S ~/dev/utils/skills/skills/dispatch/scripts/closeout.py retire x-1 --review
stage x-1: review -> close-out
stage x-1: close-out -> end
check_retire x-1: ok
sync_main main: ok
ticket x-1: already closed by research Accept (x-q-0000000000000001)
build_previews x-1-build: ok
try_it_previews try-it-x-1: ok
remove_terminals t1: ok
remove_scratch x-1: ok
remove_tree /tmp/fm-0v5.21-probe.P771ZVZF/run-myym7sx5/build: ok
remove_branch feat/research: retired a build with no changes
```

Both stage rows were `allowed` with reason `owner accepted the research results` and evidence `x-q-0000000000000001`. The branch and worktree were gone, and there was no `gh` call. Two earlier isolated probe fixtures exposed stage logging requirements: a live-looking foreman address and `Tickets:` (the legacy `Ticket:` header passes retirement precheck but cannot append these stage rows). The passing fixture had both, and the runner now requires the canonical single-ticket header before acting. Herdr `t704` ran the built release against those actual Docket and dispatch records and exited 0: `release verified real Docket acceptance and dispatch end: x-q-0000000000000001`.

## Review notes

- **Standards — Ready.** The generated table chooses the transition; the guard is pure. The adapters read facts, run the effect and reconstruct only its recognized dispatch log prefix. No generator or DSL changes. No Critical or Important findings remain. Unrelated runner adapters were outside scope.
- **Spec — Ready.** The generated choice comparison, red/green seams, and actual retirement output cover the accepted research route, the code refusal and unchanged pre-existing rows. No remaining implementation work in this slice. Creating a research review or starting a new build after Send back was outside scope.
- **Risk — Ready within the brief.** The safety fact is that only a verified single research ticket with a current closed Accept can authorize the effect; success and restart use dispatch's two ordered records bound to that review ID. Proof level 4 for the scripts and failure/restart paths, and released code verified the real records. The call and owner records are not one transaction; an out-of-band owner action between Foreman's recheck and dispatch's own check is not covered. The dispatch CLI also supports cleanup on an open review, so this race could clean up without completing the log; Foreman will not accept an unrecorded end. Group retirement and live concurrent coordinator writes were outside scope.

## Final gates

Passing HEAD: `669468bbfbef200b9f0658470af6db41937096c9`. Worktree clean; `git diff --check` clean against the brief base. Exact recorded gate list: `mix precommit`. From `~/dev/utils/foreman`:

```sh
nice -n 19 env ERL_FLAGS='+S 2:2' \
  FOREMAN_SKILLS_CHECKOUT="$HOME/dev/utils/skills" \
  HOUSE_GUARD_CHECK_FILE="$HOME/dev/utils/skills/pi/house-guard/check-file.py" \
  python3 "$HOME/dev/utils/skills/skills/dispatch/scripts/closeout.py" gate fm-0v5.21 --gate 'mix precommit'
```

`t705` exited 0: `check_gate fm-0v5.21: ok` and `gates chore/fm-0v5.21-pin-research-closeout: ok`. `builds/fm-0v5.21/gates.json` pins that HEAD. The gate passed with warnings-as-errors and no warnings. On the same HEAD, `t70h` ran these in order under `nice -n 19` with the same skills and checker settings and `ERL_FLAGS='+S 4:4'`:

| Command | Result |
| --- | --- |
| `mix test --warnings-as-errors --max-cases 4 --seed 21021` | 261 tests, 0 failures (993.4 s) |
| `mix test --warnings-as-errors --max-cases 4 --seed 21210` | 261 tests, 0 failures (935.7 s) |
| `mix test --warnings-as-errors --max-cases 1 --seed 22110` | 261 tests, 0 failures (1044.8 s) |

Terminals `t704`, `t705` and `t70h` exited and are left for coordinator removal. No interactive test sessions, preview, push or PR.

## Not verified

No live owner decision, live retirement, or concurrent external record editing was exercised. The scratch run stubbed Docket stage writes and terminal/preview cleanup; it used real Docket reads, real Git cleanup, and real dispatch stage-log writes.

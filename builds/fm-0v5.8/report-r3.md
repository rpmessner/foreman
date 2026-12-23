# fm-0v5.8 — build-question answer relay

Implementation `01ff8e9`; merged HEAD `04b2a7babd1e3b59e263dda7d18ef541ebc2442c` on `feat/fm-0v5.8-relay-answers`, reviewed against main `dbd8bd899556ee0ddfde2da1b4f4d9a63cca03cd`. The launch base `f64a809` was first advanced to `b0f099e`, then merged with the announced main tip. No ticket, generated table, model or pin changes relative to merged main. No push or PR.

## Changed

Rows 15 and 16 relay a validated cited answer or the owner’s text answer and return the build to its recorded `building`, `correcting`, or `designing` state. A recorded delivery resumes without another send on restart. An attempt without delivery holds via the table with cause `result-unknown` and the underlying `return_to`. Foreman never files or answers a Docket question. Fresh holds and owner instructions take priority; a second question is still ignored with a reason.

## Contracts and fail-closed behavior

- **Answerer:** initially, `hc get <answerer> --json` must show the recorded address and matching `labels.ticket`, `labels.runner.worker: "answerer"`, and decimal-string `labels.runner.round`, plus a finished terminal or a completed turn. A still-working answerer does not authorize relay. Invalid worker/round, unavailable or failed worker, timeout, and missing or unreadable result use the existing failure rows. Only `builds/<ticket>/evidence/runner-answerer-<round>-result.md` is eligible. `validate_result.py answerer <path>` must exit 0, print one object equal to the file’s JSON, and leave the bytes unchanged. Real accepted stdout: `{"outcome": "answered", "answer": "Use the existing parser.", "citation": "brief.md#parser"}`. The other valid form is `{"outcome":"owner","question_id":"demo-q-0123456789abcdef"}`. A malformed-ID probe exited 1 and reported `bad.json: question_id must be a Docket question ID (<prefix>-q-<16 hex digits>)`. Invalid JSON, wrong round/path, refused or unavailable validator, mismatched output and changed bytes fail closed.
- **Result receipt:** `loop_record.py runner T result JSON` uses the existing `worker: "answerer"`, absolute `path`, and opaque `outcome` of `answered:<lowercase SHA-256 of result bytes>` or `owner:<question-id>:<lowercase SHA-256>`. No answer text is stored in the receipt. This records an observation without leaving `asked`. A refused or unconfirmed append cannot authorize a send. On rebuild the pinned result is revalidated and its bytes must match the receipt.
- **Owner:** the existing hold reader runs `docket question show ID --json`. The returned `id`, ticket, `kind: "text"`, and `asked_by.address` must match the answerer’s exact question and terminal. The runner waits through `open`, `needs_evidence`, and `set_aside`; only `answered` with nonblank `answer.write` authorizes relay. A malformed ID, unavailable or withdrawn question, wrong ID/ticket/kind/author, or answered record with no text fails closed. The answer is read again before send; a different question in `question ls` never substitutes. Real scratch `show` evidence (projected): `{"id":"demo-q-7475cfa91e3759df","ticket":"demo-eid","kind":"text","asked_by":{"name":"fm-0v5.8-relay-answers","address":"t732"},"status":"open","answer":null}`; after the scratch answer, `"status":"answered","answer":{"write":"Use the streaming parser."}`. A separate scratch `--not-now` probe returned `{"status":"set_aside","answer":null}`.
- **Target and priority:** the handoff packet pins the local Herdr address, launch `cwd`, root `pid`, and `created_ms`. The current Terminal/Worktree headers, ticket label and live nonblocked terminal must still match. Missing or changed pin, replaced or finished terminal, and invalid or unavailable target fail closed. Pending owner stop/instruction, Docket hold, changed loop or not driving prevent a new attempt; if conditions no longer hold after an attempt, Foreman refuses to send or retry and treats the outcome as ambiguous. It formats one header plus quoted JSON containing the answer and citation or the owner’s answer and question ID. PTY control/line separators and angle brackets are escaped, and a message exceeding 16 KiB fails before an attempt.
- **Relay receipts:** `loop_record.py runner T relay_attempt` and `relay_delivered` use only `{"relay_id":"answerer-<round>","terminal":"<exact address>"}` plus script-added `at` and `kind`. Real success replies were `demo-eid: runner result`, `demo-eid: runner relay_attempt`, and `demo-eid: runner relay_delivered`. Repeating the attempt after delivery exited 2: `loop_record: answerer-1: cannot record relay_attempt when relay is delivered`. Invalid, out-of-order, duplicate, or wrong-terminal histories cannot authorize a send. The attempt command must succeed and its exact new line must be readable on the expected loop before delivery is attempted. The two relay receipts are locked and fsynced by skills.
- **Delivered means submitted, not read:** unforced `hc send --json <pinned-terminal> <text>` must exit 0 and return `started:true`, or the unmanaged terminal form `started:null,status:null`, with a nonnegative integer `turn`. Only then is `relay_delivered` appended. Refusal, timeout, an unconfirmed reply, changed input after attempt, or failed receipt confirmation does not license retry. The standalone real Herdr probe on scratch `t734` returned `{"started":null,"status":null,"turn":0}`; its stdin printed the supplied line with a trailing newline. All feature delivery tests use stubs, not live build terminals.

## Red evidence for all seven seams

| Seam | Test and red message |
|---|---|
| Cited answer in all three states | `a cited answer is sent once and resumes <stage>`, baseline seed 907859: expected building/designing/correcting, got held (`skills validate_result.py answerer contract is unavailable`). Green checks attempt → send → delivery and none on restart. |
| At-most-once on restart | `restart holds an attempted relay and never sends it again`, mutation seed 966923: expected result-unknown hold returning to correcting, got `asked` when ambiguous-attempt observation was suppressed. The lost-ack test also checks one send and no delivery receipt. |
| Owner answer | `only the answerer's Docket question can supply the owner's text after restart`, seed 966923: expected `building`, got `asked` when an answered ask was left waiting. Covers unrelated answers and waiting across restart; separate tests reject malformed/wrong IDs, wrong ticket, kind and author. |
| Bad result | `rewritten_after_validation holds without sending`, seed 966923: comparing only the receipt path accepted changed bytes and reached the send boundary (`result-unknown` instead of `agent-failed`). Also tests invalid JSON, validator refusal, rewrite during validation, wrong result filename and wrong Herdr worker round. |
| Pinned terminal | `replaced_process build terminal cannot receive a relay` and `changed_address ...`, seed 966923: ignoring the saved pin reached the send boundary (`result-unknown`, expected `agent-failed`). Also tests refusal of a finished terminal. |
| Hold and owner priority | `hold/stop/ordinary wins over a result already ready to relay`, seed 966923: bypassing priority in `asked` left all three `asked` instead of `held`. The final suite also tests an instruction arriving during validation and preserves existing hold/recovery/second-question tests. |
| Rebuild from the loop | `the loop alone rebuilds every answerer checkpoint`, seed 966923: projecting delivered back into `asked` failed the expected `designing`. No result file is needed to reconstruct the worker, owner wait/result receipt, attempt, and delivery; a duplicate history is refused. |

The mutation suite intentionally returned 13 tests, 9 failures. All mutations were reverted.

## Built release evidence

`MIX_ENV=prod nice -n 19 mix release foreman --overwrite`, then ran the built `bin/foreman eval` in Herdr `t74s` on the final HEAD. Both scratch runs booted the release and drove the normal wake/poll seam through `building → asked → building`; after restarting the runner each stayed `building` with exactly one total send. The owner run also verified no send before the answer. The validator, loop recorder, and house guards were real, with stub launcher, Docket observations and Herdr delivery. Repro: `_build/relay-probes/smoke.py` prepares the two nested scratch Git repos; run the release eval with `FOREMAN_RELAY_SMOKE` set to either `cited` or `owner` under that directory and evaluate `Code.eval_file("<absolute worktree>/_build/relay-probes/smoke.exs")`. Full stub logs are at `cited/repo/calls` and `owner/repo/calls` under the same directory. Filtered call logs and real receipts (`<packet>` shortened):

**Cited**

```text
launch.py worker answerer demo-1 --round 1 --packet <packet>
- Runner: {"at": "2026-12-23T04:34:47Z", "kind": "relay_attempt", "relay_id": "answerer-1", "terminal": "t9"}
hc send --json t9 [Answer to demo-1 question answerer-1] {"answer":"Use the existing parser.","citation":"brief.md#parser"}
- Runner: {"at": "2026-12-23T04:34:48Z", "kind": "relay_delivered", "relay_id": "answerer-1", "terminal": "t9"}
```

**Owner**

```text
launch.py worker answerer demo-1 --round 1 --packet <packet>
docket question show demo-q-0123456789abcdef --json
docket question show demo-q-0123456789abcdef --json
docket question show demo-q-0123456789abcdef --json
docket question show demo-q-0123456789abcdef --json
- Runner: {"at": "2026-12-23T04:35:08Z", "kind": "relay_attempt", "relay_id": "answerer-1", "terminal": "t9"}
hc send --json t9 [Answer to demo-1 question answerer-1] {"answer":"Use streaming.","question_id":"demo-q-0123456789abcdef"}
- Runner: {"at": "2026-12-23T04:35:10Z", "kind": "relay_delivered", "relay_id": "answerer-1", "terminal": "t9"}
```

The first smoke harness run `t73c` failed before exercising relay because its Docket stub intercepted the guard’s `docket guard paths`. Fixed the harness to inject the stub only into runner calls; `t73f` and final `t74s` passed. Nothing was filed or answered in a real project; CLI wire probes used a nested scratch Git repo.

## Review notes

- **Standards — Ready.** The generated machine still owns build transitions; `Records` replays receipts and `Question` interprets the declared effect. The existing hold query is reused. No new suppressions, test sleeps or design/try-it changes.
- **Spec — Ready.** Fixed gaps identified in review by pinning terminal identity at handoff, validating worker/round labels, and rechecking owner/hold/instruction state before delivery. All seven seams have failing evidence. The old pin, table, and `tickets/` are unchanged on this branch.
- **Risk — Ready.** The load-bearing fact is that only a newly locked attempt can authorize a send, and even a lost acknowledgment cannot license replay. Proven by runner restart tests, the real recorder’s duplicate refusal, and the built release exercise with stubs. Docket state and terminal checks are fresh, not atomic with `hc send`; an ambiguous send holds for recovery. Pre-existing part-1 packets have no target pin and are refused rather than guessing. No open Critical or Important findings.

## Final gates

Passing HEAD: `04b2a7babd1e3b59e263dda7d18ef541ebc2442c`. Exact recorded command list: `mix precommit`. In labelled terminal `t73v`, from `~/dev/utils/foreman`, ran `nice -n 19 python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.8 --gate 'mix precommit'`, with `FOREMAN_SKILLS_CHECKOUT=~/dev/utils/skills`, `HOUSE_GUARD_CHECK_FILE=~/dev/utils/skills/pi/house-guard/check-file.py`, and `ERL_FLAGS='+S 2:2'` (default ExUnit max-cases 4). `builds/fm-0v5.8/gates.json` pins the HEAD with exit 0. The superseded pre-merge gate `t73g` was cancelled upon the announced main move (exit 143); its subprocess was supervised and the final gate ran on the merged tree.

```text
check_gate fm-0v5.8: ok
gates feat/fm-0v5.8-relay-answers: ok
```

With the same skills/checker and `ERL_FLAGS='+S 4:4'`, ran `nice -n 19 mix test --warnings-as-errors --max-cases 4` and `nice -n 19 mix test --warnings-as-errors --max-cases 1` sequentially in `t743`. Parallel: 287 tests, 0 failures, seed 257470, 1174.3 s. Serial: 287 tests, 0 failures, seed 962890, 1180.2 s. Both exited 0, no warnings. This is two parallel passes including precommit and one serial pass. `docket check --json` in main: `valid:true`, `errors:[]`. Clean diff check, clean worktree, no ticket changes relative to merged main.

Scratch terminals retained for coordinator removal: real probe `t734`, focused `t737`, mutation `t73b`, smoke `t73c`, `t73f`, final smoke `t74s`, full suites `t743`. They are stopped. Gate terminals `t73g` and `t73v` have exited. No child agents started.

## Not verified

No real answerer model or live build was driven. The release observes stub worker turns, Docket state, and Herdr delivery; a separate scratch terminal proves the installed `hc send` JSON/PTY contract. Delivery means confirmed submission, not proof the recipient read the reply. No browser work or preview was required.

# fm-0v5.8 — round 2 partial: explain ignored questions

Head `398f3814e494dd07061aea7ed057c94d991250ba` on `feat/fm-0v5.8-answerer`, against base `932d5e4827acf0b8ea86d41c6b7658d2fce43ddd`. Round 1 commit: `97e4dbdc7e03818d6fa5da64c4fdbb9282954cc1`. Round 2 addresses the review finding only. Keep the ticket open: answer relay still depends on skills tickets `sk-xr6.45` and `sk-xr6.47`.

## What changed

A question the runner cannot admit now prints one `QUESTION ignored: <reason>` line with the ticket when known (`?` otherwise). Routing covers missing or ambiguous tickets and malformed messages. Admission explains when the repo cannot drive, the ticket already has an open Docket question, the build is ineligible, or a file-form message cannot be read from the recorded worktree. Losing drive permission during the fresh claim also produces a reason. These refusals neither run the question row nor persist the message, create a packet, or hold the build. Non-question messages still only wake the runner.

Eligible questions still start one answerer, preserve the interrupted state as `return_to`, and use the current phase’s agent receipt to recover `asked` without another launch. Rows 15–16 still fail closed. No live repo was driven, and no real Docket question or answer was filed.

## Red → green

Each new `test/foreman/runner_test.exs` test below ran red against round 1 (seed 441819). All five failed at `assert [line] = drain_lines()` with `right: []`: no diagnostic existed. The green tests assert one diagnostic and no answerer launch or packet. Negative variants share a runner within each test.

| Test | Round 2 evidence |
| --- | --- |
| `an unrouteable question names the missing or ambiguous ticket` | No repo and two repos; neither launches. |
| `malformed question messages explain why they were ignored without holding` | Oversize, invalid ticket, empty text and mismatched file path. A report, a Docket notice and ordinary text emit no question diagnostic. |
| `a non-driving repo explains why it ignored the build's question` | Watching, parked and live-coordinator cases preserve `building`. |
| `an already open Docket question blocks a second question with a reason` | Open status blocks admission without changing the build state. |
| `ineligible build states explain why the question cannot start an answerer` | `trying` remains unchanged; the restart test also checks that an already `asked` build prints one reason and does not launch again. |

Focused green: 13 tests, 0 failures (seed 724821), including the three row 14 cases, the stdin path form, restart and mode/park/coordinator changes between the first read and claim. Round 1’s original seam evidence still applies: the three row 14 tests expected `asked` but saw their original stages (seed 664911); restart expected `asked` but saw `building` (744526); the fresh-read mutation expected `building` but saw `held` / `repo_no_longer_clear` (540276). The restart proof covers exactly one launch, not exactly one relay. The checked-in tests do not pretend to validate an answer or wait for an owner answer before skills ships its contract.

## Scratch release and final gate

Herdr `t5ff` ran `mix test --max-cases 4 --warnings-as-errors` twice (seeds 848270 and 733386), then `mix test --max-cases 1 --warnings-as-errors` (seed 218489), then `MIX_ENV=prod mix release foreman --overwrite`. All three suites passed 158 tests with zero failures; the release built successfully. All ran under `nice -n 19` with `ERL_FLAGS='+S 4:4'`.

Ran that release in `t5gh` with scratch dispatch and Docket stubs. The release warned that the live skills digest differs from its pin, so it would not select new builds; the two fixture builds had already reached `build`. One brief answers the parser question and the other leaves the format to the owner. The stubs returned opaque results, not an invented result protocol. Terminal evidence (PTY input echo omitted):

```text
16:39:41 runner missing-1 QUESTION ignored: no tracked repo records this ticket
16:39:45 scratch settled-1 QUESTION ignored: question file does not match the recorded worktree
16:39:49 scratch settled-1 AGENT answerer t200
16:39:52 scratch owner-1 AGENT answerer t201
16:39:52 scratch settled-1 HOLD missing-rule: skills validate_result.py answerer contract is unavailable; no answer relayed
16:39:54 scratch owner-1 HOLD missing-rule: skills validate_result.py answerer contract is unavailable; no answer relayed
```

The two ignored inputs preceded the two valid questions. The stub log has only one launch and one agent receipt per eligible question, and no `hc send` to a builder (absolute packet paths and receipt fields shortened):

```text
launch.py worker answerer settled-1 --round 1 --packet …/settled-1/evidence/runner-answerer-1.md
loop_record.py runner settled-1 agent {… "terminal":"t200","worker":"answerer"}
launch.py worker answerer owner-1 --round 1 --packet …/owner-1/evidence/runner-answerer-1.md
loop_record.py runner owner-1 agent {… "terminal":"t201","worker":"answerer"}
hc get t200 --json
hc get t201 --json
```

Full log: `~/dev/utils/fm-0v5.8-answerer/_build/fm-0v5.8-scratch-r2/scratch/calls`. `t5gh` was killed; removal belongs to the coordinator. No child agents were started. 
Exact gate list: `mix precommit`. From the main checkout, `t5gf` ran `nice -n 19 python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.8 --gate 'mix precommit'` with `ERL_FLAGS='+S 2:2'`, `FOREMAN_SKILLS_CHECKOUT=~/dev/utils/skills`, and `HOUSE_GUARD_CHECK_FILE=~/dev/utils/skills/pi/house-guard/check-file.py`. Exit 0; `builds/fm-0v5.8/gates.json` pins the passing gate to `398f3814e494dd07061aea7ed057c94d991250ba`. The gate compiles with warnings as errors.

```text
check_gate fm-0v5.8: ok
gates feat/fm-0v5.8-answerer: ok
```

Round 2 terminals for coordinator close-out: suites and release build `t5ff` (exited 0), scratch release `t5gh` (killed), final gate `t5gf` (exited 0).

## Real contracts checked

- `hc send <terminal> <text>` delivers one line to the plain release stdin. Dispatch sends `[<ticket> question] <text>` or the absolute `<recorded worktree>/builds/<ticket>/question.md` path. Reports and other notices remain wake-ups. The runner uses `hc get ADDRESS --json` (`address`, `state`, `status.state`, `turn`) to know when an agent ended, not the terminal screen.
- `launch.py worker WORKER T --round N --packet PATH` reports `address`, `worker`, `harness`, `model`, `round`, `timeout_seconds`. The worker file specifies a 900-second answerer timeout. The launcher owns agent argv, parent and labels. `loop_record.py runner T agent JSON` accepts `worker`, `harness`, `model`, `terminal`, `round`, `head`, and `inputs`; `result` accepts `worker`, `path`, and `outcome`. That schema does not yet provide the relay boundary.
- Round 1’s read-only Docket probe observed `question ls --json` returning an array and `question show ID --json` returning a row with `id`, `ticket`, `kind`, `status` and `answer`. An answered text question carries `answer.write`; legacy confirms can be strings and choice/multi can carry `answer.pick`. Withdrawn rows had no answer. `question new` takes `--ticket`, `--kind`, `--title`, `--ask` and is the worker’s job, not the runner’s.
- Round 2 rechecked `validate_result.py --help`: only `verdict` and `recovery` are available. No answerer schema is defined in the worker prompt.

## Requested contract

`sk-xr6.45`: `validate_result.py answerer PATH` should reject missing, malformed or ambiguous input and output one validated outcome as JSON. Requested forms (not implemented here): `{"outcome":"answered","answer":"<nonblank answer>","citation":"<nonblank approved path or ticket reference, with a section when available>"}` or `{"outcome":"owner","question_id":"<filed Docket question ID>"}`. The worker must not decide for the owner. Have it use a `text` question if the worker needs to ask the owner. The runner must still verify that the ID belongs to the current ticket and read its status before trusting `answer.write`. A reopened or open question cannot authorize relay.

`sk-xr6.47`: a restart-safe relay record must distinguish a confirmed delivery from an attempt with unknown outcome. A lost `hc send` reply cannot authorize a retry. The committed round does not introduce a new record kind or provisional format.

## Unavailable effects and guard facts

- **fm-0v5.8:** `relay_answer` and the answerer result/owner-answer observations. Rows 15–16 already narrow `return_to`; no new pure guard is required.
- **fm-0v5.9:** `log_end`, `retire_keep`, `log_hold`, `docket_hold`, `start_recovery`, `docket_release`, `log_recovery`, `wait`; recovery target facts for `return_to_only`.
- **fm-0v5.10:** `start_presenter_for_images`, `start_mockup_reviewer`, `retire_design_round`, `start_design_question_writer`, `launch_round` (design/try-it), `start_build_briefer`, `launch_design_round`, `log_try_it`, `start_presenter`, the design variants of `launch_prepare`, `launch_fill`, and `launch_start`, and the try-it variant of `log_publish`. Pick/design facts for `visible_and_not_picked` and `not_visible_or_picked_or_specified` remain missing.

## Review

- **Standards:** Rejections are observations, not transitions. The Poller handles the routing result; the repo and build observers explain their own refusals using one terminal-line helper. No record, new stage, or change to existing `return_to` handling. The two prior Minor notes did not fall out of this change and were left alone.
- **Spec:** Fixed the sole Important finding; the five rejection tests and row 14 regressions cover the requested scope. No out-of-scope relay implementation. `docket check` returned `valid: true`, no errors, and `git diff --check` passed. `factory.pin`, the generated table and diagram, and `tickets/` are unchanged.
- **Risk:** Diagnostics use fixed reasons, never the question body or supplied path. File-form validation now runs before the table step; a mismatch cannot create an answerer packet or hold. The five passing runner tests check no launch and no packet, with a dedicated same-terminal restart check for the previously launched answerer. Stdin still supplies no authenticated sender metadata; route ambiguity fails closed. No new Critical or Important finding.

## Not verified

Acceptance 17 remains incomplete. No cited-answer relay, owner-answer relay, reopened-question wait, real validator rejection, or restart-after-delivery test has run. Neither scratch exercise proves a real worker makes the right decision or a real builder receives the answer. Once skills ships both contracts, demonstrate the relay paths with stub calls first and then verify each delivered answer with `hc read` on a real build during approved rollout.

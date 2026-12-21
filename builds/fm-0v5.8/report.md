# fm-0v5.8 — partial: row 14 built; answer relay blocked

Commit `97e4dbdc7e03818d6fa5da64c4fdbb9282954cc1` on `feat/fm-0v5.8-answerer`, against `932d5e4827acf0b8ea86d41c6b7658d2fce43ddd`. The coordinator widened scope to pass the question from stdin through the Poller and directed this round to stop short of rows 15–16. No live repo was driven and no real question or answer was filed. Keep the ticket open.

## What changed

- `lib/foreman/runner.ex` forwards the real question line to the repo reader. A report line or other notice still only wakes the runner. A question must identify one tracked repo with the ticket’s loop record; an ambiguous ticket is not routed.
- `lib/foreman/runner/question.ex` supplies the answerer with the question, current brief, ticket file and local spec paths named in those records. The path form can read only the recorded worktree’s `builds/<ticket>/question.md`, not a path supplied by itself. Regular-file checks, a size limit, and the recorded coordinator/terminal are required.
- Row 14 takes `designing`, `building` or `correcting` to `asked` without changing the Docket stage. The phase’s existing `loop_record.py runner ... agent` receipt reconstructs `asked` and its `return_to`; no database, new record kind or stage. The builder’s question text stays in the packet, not the loop receipt. Claim, launch and receipt append reread the repo’s current drive permission and holds through the existing guards.
- The runner waits on the answerer's recorded terminal and uses the worker timeout. A present result after the turn ends holds with `skills validate_result.py answerer contract is unavailable; no answer relayed`. Missing results and worker failures still use the table’s existing failure events. `relay_answer` cannot send anything in this round.

## Red → green at the runner seam

File: `test/foreman/runner_test.exs`. Focused green: 8 tests, 0 failures, seed 990308 (`mix test test/foreman/runner_test.exs:1263 test/foreman/runner_test.exs:1284 test/foreman/runner_test.exs:1300 test/foreman/runner_test.exs:1315 --max-cases 4`).

| Seam | Test | Observed red |
| --- | --- | --- |
| 1 — row 14, all three states | `a question in build starts one answerer with the approved records`, same for `correct` and `design` | Seed 664911, baseline: wanted `%{state: :asked, return_to: ...}`, got `:building`, `:correcting` or `:designing`. Green checks the four packet inputs and one exact sample launch per test. |
| 2 — cited answer or rejected result | `stdin accepts the build's path form; result files never authorize a relay yet` | This is a partial guard test, not a red-first test of the missing validator. It checks a result left by a working agent is ignored, and after turn end the same opaque result is held, not relayed. |
| 3 — wait for owner's answer | Not implemented | No fabricated skills result is used. The same guard test also covers an open Docket question during the missing-contract hold; it does not prove eventual relay. |
| 4 — restart in `asked` | `restart reattaches the recorded answerer without starting another` | Seed 744526, baseline after row 14: wanted `:asked` after restart, got `:building`. Green also resends the same question and compares the stub log: one launch, subsequent polls read `t91`. The exactly-once *relay* portion remains open. |
| 5 — fresh read | `question claim rereads mode before starting an answerer`, same for `park` and `coordinator` | Seed 540276, deliberate mutation bypassing the claim’s fresh read: wanted `:building` with no attempt, got `:held` / `:repo_no_longer_clear` from the inner effect guard. Mutation removed. Green confirms the repo pauses or watches before the claim and no launcher runs. |

Acceptance 17 is only covered up to handoff to an answerer and refusal to relay without validation. Its cited-answer, owner-answer and restart-after-delivery checks still need this ticket’s next round.

## Scratch release

Built with `MIX_ENV=prod mix release foreman --overwrite` in `t5d7`, then rebuilt the committed sources in `t5dq`. Ran the final release in Herdr `t5ds`, with Docket, worker launch, loop-record writes and worker observations all stubbed. The live skills factory digest differs from the pin; the release warned that it would not select new builds. This test resumed fixture builds already in `build`. The scratch brief for `settled-1` names the existing parser; `owner-1` has no preference recorded. The stubs deliberately returned opaque output rather than an invented wire format. `hc send` to the release was real, no send to a builder was attempted.

```text
foreman 0.1.0 started
scratch ready for question lines
[settled-1 question] /parse: Which parser should I use?
[owner-1 question] Which format should we support?
16:09:57 scratch settled-1 AGENT answerer t200
16:09:59 scratch owner-1 AGENT answerer t201
16:10:00 scratch settled-1 HOLD missing-rule: skills validate_result.py answerer contract is unavailable; no answer relayed
16:10:01 scratch owner-1 HOLD missing-rule: skills validate_result.py answerer contract is unavailable; no answer relayed
```

Stub call log excerpt (absolute packet paths shortened):

```text
launch.py worker answerer settled-1 --round 1 --packet …/settled-1/evidence/runner-answerer-1.md
loop_record.py runner settled-1 agent {… "terminal":"t200","worker":"answerer"}
launch.py worker answerer owner-1 --round 1 --packet …/owner-1/evidence/runner-answerer-1.md
loop_record.py runner owner-1 agent {… "terminal":"t201","worker":"answerer"}
hc get t200 --json
hc get t201 --json
```

Full log: `~/dev/utils/fm-0v5.8-answerer/_build/fm-0v5.8-scratch-final/scratch/calls`. The final packet contains the literal `/parse: Which parser should I use?`; neither slash-prefixed inline text nor ordinary inline text was treated as a file. Both smoke terminals, `t5db` and `t5ds`, were killed. Removal belongs to the coordinator. No test agent terminals were started.

## Real contracts checked; skills work needed

- `hc send <terminal> <text>` pastes text and presses Enter. Dispatch supplies `[<ticket> question] <text>` or that prefix with the absolute `question.md` path. Decision 9 uses stdin; the real release smoke confirms the question reaches the app. Native Herdr `get ADDRESS --json` supplies `address`, `state`, `status.state` and `turn`; the runner does not read terminal screen contents to infer results.
- `launch.py worker WORKER T --round N --packet PATH` returns `address`, `worker`, `harness`, `model`, `round`, `timeout_seconds`. Worker config supplies the answerer’s 900-second wait. The launcher, not the runner, owns agent argv, the parent and labels. Checked help and source, no real launcher invocation beyond help.
- `loop_record.py runner T agent JSON` accepts `worker`, `harness`, `model`, `terminal`, `round`, `head`, `inputs`; `result` accepts `worker`, `path`, `outcome`. It rejects extra keys and has no dedicated relay receipt. A reliable restart boundary for `hc send` is still needed: distinguish confirmed delivery from an ambiguous attempt; never resend merely because the reply was lost.
- `docket question new --help` requires `--ticket`, `--kind`, `--title`, `--ask`. The *worker* files the question. `docket question ls --json` returns an array, and `question show ID --json` returns a question with `id`, `ticket`, `kind`, `status` and `answer`. Observed `status: answered` with `answer: {"write": <string>}` for text; confirm can be a string and choices can carry `answer.pick`. Withdrawn examples had `answer: null`. No question or reopen was performed.
- The real `validate_result.py --help` lists only `verdict` and `recovery`. `python3 ~/dev/utils/skills/skills/dispatch/scripts/validate_result.py answerer /dev/null` exits 2: `argument kind: invalid choice: 'answerer' (choose from 'verdict', 'recovery')`. `factory/workers/answerer/worker.md` has no machine-readable format.

**Requested contract, not implemented here:** `validate_result.py answerer PATH` should reject missing, malformed or ambiguous input and output exactly one validated outcome as JSON: `{"outcome":"answered","answer":"<nonblank answer>","citation":"<nonblank approved path or ticket reference, with the relevant section when available>"}` or `{"outcome":"owner","question_id":"<filed Docket question ID>"}`. The worker instructions should describe the same shape and require a `text` Docket question for the latter outcome. The runner will still check that the ID belongs to the current ticket and read its current status before trusting `answer.write`; a reopened or open question cannot authorize relay. If skills chooses another shape, give Foreman the exact output and test fixtures before proceeding.

## Unavailable effects and guard facts

- **fm-0v5.8:** `relay_answer` and the answerer result and owner-answer observations. No new pure guard is needed by rows 14–16; the generated table narrows `return_to` to the three eligible states.
- **fm-0v5.9:** `log_end`, `retire_keep`, `log_hold`, `docket_hold`, `start_recovery`, `docket_release`, `log_recovery`, `wait`; recovery target facts for `return_to_only`.
- **fm-0v5.10:** `start_presenter_for_images`, `start_mockup_reviewer`, `retire_design_round`, `start_design_question_writer`, `launch_round` (design/try-it), `start_build_briefer`, `launch_design_round`, `log_try_it`, `start_presenter`, design variants of `launch_prepare`, `launch_fill`, and `launch_start`, and the try-it variant of `log_publish`. Pick/design facts for `visible_and_not_picked` and `not_visible_or_picked_or_specified` remain missing.

## Review and gates

- **Standards:** Admission and failure use the existing build table. `asked` on restart is reconstruction from the receipt, not a new transition or factory stage. Fixed the input distinction so an inline message beginning with `/` (such as a question about a slash command) is not mistaken for a file unless it has the conventional `/question.md` suffix. No remaining Critical or Important finding for this round.
- **Spec:** Row 14 and restart/no duplicate launch are supported. Rows 15–16 explicitly refuse. This is the agreed intermediate slice, not completion of the ticket. Design/try-it and hold recovery were not reviewed.
- **Risk:** It is safe to restart a *recorded* `asked` build because the latest phase’s answerer receipt suppresses a second launch. Level 4 proof: restart test asserts one stub launch and a lookup of the same terminal. Level 5 for both plain-stdin question messages reaching real release code without any answer relay. Plain stdin carries no authenticated sender metadata; routing only binds a known, unambiguous ticket to its recorded build. An unclaimed question is not persisted if the repo loses permission before the claim. A subsequent question after an uncertain launch cannot overwrite the exclusive packet; the round has no automatic recovery of an unreceipted launch.
- `docket check` in main returned `valid: true`, no errors; `git diff --check` passed. `factory.pin`, the generated table and diagram, and `tickets/` are unchanged.
- Full suites in `t5dd` under `nice -n 19`, `ERL_FLAGS='+S 4:4'`: `mix test --max-cases 4 --warnings-as-errors` passed twice, 153 tests and zero failures per run (seeds 545829 and 684668); `mix test --max-cases 1 --warnings-as-errors` then passed all 153 (seed 186125). The first run loaded the question module before the final slash-text fix; the second and serial runs loaded the committed code.
- Exact gate list: `mix precommit`. Ran `nice -n 19 python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.8 --gate 'mix precommit'` from `~/dev/utils/foreman` in `t5dr`, with `ERL_FLAGS='+S 2:2'`, `FOREMAN_SKILLS_CHECKOUT=~/dev/utils/skills` and `HOUSE_GUARD_CHECK_FILE=~/dev/utils/skills/pi/house-guard/check-file.py`. Exit 0. `builds/fm-0v5.8/gates.json` records passing HEAD `97e4dbdc7e03818d6fa5da64c4fdbb9282954cc1`. The gate checks formatting, compiles with warnings as errors, checks the generated table and model, and runs the suite with warnings as errors.

```text
check_gate fm-0v5.8: ok
gates feat/fm-0v5.8-answerer: ok
```

Terminals for coordinator close-out: smoke `t5db` and `t5ds` (killed), release builds `t5d7` and `t5dq` (exited 0), suites `t5dd` (exited 0), gate `t5dr` (exited 0).

## Not verified

Neither relay outcome, invalid or citation-less result validation through the real skills contract, reopened-question handling, nor exactly-once relay on restart can be verified yet. The release does not prove that a real answerer can make the two decisions or that the real build receives the answer. Finish the scratch stub flow after the contract ships, then check the delivered cited and owner answers with `hc read` on a real build during approved rollout.

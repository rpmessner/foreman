# Review: fm-0v5.9 round 1

Reviewed `c0b8822` on `feat/fm-0v5.9-holds` against base `932d5e4` (12 files, 1,326 lines added; about 760 outside tests). Reviewer: repo coordinator `t5cj`. Partial by agreement: the abandon retirement, an owner resume after a stop, owner-authorised abandon and the window before `approved` writes its receipt fail closed on skills gaps (sk-xr6.46, sk-xr6.48).

## Standards

- **Important: none.** The table still chooses every transition that has a row. A fault raised by a failed effect is mapped to its table event and stepped from the interrupted state, so the hold effects come from the table, not from the adapter. A hold row reached while already held is refused before any effect runs, which closes the finding carried over from fm-0v5.7.
- **Minor:** the owner-hold path (`Hold.owner/2`) writes the hold event and, for a stop, runs `instruct.py stop` although table row 36 lists no effects. Decisions 22 and 25 require both and the coordinator directed it, so it stands; the row should list them (passed to skills with sk-xr6.48).
- **Minor:** `Hold.observe/2` decides release from the hold event's `fact` text (`stop instruction <id>`, `instruction <id> (owner)`, `, waits on <target>`). The runner wrote that text itself and the record has no typed field for it, but it is a wire format in prose. A typed reference in the hold event would remove it (the report asks skills for one).
- **Minor:** `enter_hold/6` and `hold/5` each carry a cause-to-event mapping; one map would do.

## Spec

- Acceptance 18 is shown in scratch: a pull request closed without merge holds with `missing-rule`, docket is asked to hold, one recovery agent starts with the build record, and a resume continues on the recorded edge to end.
- A held build takes no step but recovery, release or abandon; a second build in the same repo keeps moving.
- Recovery resumes only at the interrupted state; a result naming another state, an abandon on free text, or a resume while an instruction outcome is pending prints a notice and stays held.
- Five of the seven cause tests (timeout, agent-failed, launch-failed, result-unknown, install-failed) were not seen red on their own; they passed first time once the shared hold interpreter existed. Accepted: the interpreter was seen red through `missing-rule` and `usage-limit`.
- No scope creep. `factory.pin`, the generated table and `tickets/` are unchanged.

## Risk

- The load-bearing fact is that resuming after an uncertain publish, approval or merge does not repeat the call. The four interrupted-call tests and the restart test assert the stub call log.
- `docket release` has no compare-and-release token; a change between the runner's last hold read and its release is not covered. The runner reads the hold fresh and compares it immediately before releasing.
- No repo is set to drive, so none of this runs outside tests today.

## Blocking

The branch does not merge with main `135fe1d`: conflicts in `lib/foreman/runner/build.ex`, `drive.ex` and `records.ex` against fm-0v5.8 part 1 (question intake, `asked`, `Build.observe/4`). The overlap is behavioural, not only textual: a hold that interrupts `asked` must keep the question's own `return_to`. Sent back as round 2 for the merge.

## Result

Findings: Standards 0 Important (3 Minor); Spec none blocking; Risk none blocking. Sent back for the base conflict.

# Review: fm-0v5.9 round 2

Reviewed `aaad170` (merge `89ecb39` of `c0b8822` and main `135fe1d`, plus one test tag). Reviewer: repo coordinator `t5cj`. Read: the merge commit's combined diff under `lib/` (what the build resolved by hand), the report, the gate record.

## Standards

- **Important: none.** The resolution keeps both sides and changes no row. The two cause maps from round 1 are now one (`@hold_causes`).
- Round 1's Minor notes on row 36's effects living in the adapter and on prose facts in the hold event stand; skills has shipped typed forms for both (`294f39e`), taken up in fm-0v5.20.

## Spec

- A question to a held build prints `QUESTION ignored: build is held` and starts no answerer; a stop or ordinary instruction in the same read wins and the refusal names it.
- A hold that interrupts `asked` records the underlying state (`interrupted_state/2`), and a restart rebuilds the same target; after a recovery resume the old answerer receipt no longer reopens `asked`.
- Four overlap tests were red on the mechanical merge and pass now; main's no-relay test still passes.
- The 150-second tag is on the one full-flow test only. The timing table shows identical stub-call counts on main, the branch and the merge.

## Risk

- Unchanged from round 1. Suites: 189 of 189, twice parallel and once serial; scratch release smoke exit 0; `mix precommit` exit 0 at `aaad170`.

## Blocking

Merges cleanly with main `135fe1d`, but conflicts with fm-0v5.19 (pull request 17, published and awaiting approval) in `lib/foreman/runner/drive.ex` and `records.ex`. Publishing now would leave one of the two pull requests unmergeable. Held for one more merge round once pull request 17 has merged.

## Result

Pass on the code. Not published yet: waits for pull request 17, then a merge round.

# Review: fm-0v5.9 round 3

Reviewed `75e3250` (merge of main `1d12701` into `aaad170`). Reviewer: repo coordinator `t5cj`. Read: the merge commit's combined diff under `lib/`, the report's change, test and "Not verified" sections, the gate record.

## Standards

- **Important: none.** Both sides kept; no row changed. Pin, generated files, model, replay and tickets equal main.

## Spec

- `Records` derives the internal state (stage, worker receipts, skip-path writer) first and applies the durable recovery record after, so a hold recorded while the skip-path writer runs rebuilds as held with `return_to: writing_pr`.
- Main's `no_row` from the publish recheck goes through the hold interpreter: one `missing-rule` hold event, one docket hold, one recovery start, no publish; a restart repeats none of them. A held build does not query routing.
- The new test was red on the mechanical merge (`:building`, expected held) and passes; an interrupted skip-path publish is not replayed.

## Risk

- Suites 207 of 207 (twice parallel, once serial); scratch release smoke exit 0; `mix precommit` exit 0 at `75e3250`. Merges cleanly with main `89724b6`; the publish gate runs on that merged tree.
- Still failing closed, by agreement: abandon retirement, typed owner resume, an owner wait without a linked question, and the window before `approved` writes its receipt. Skills has shipped the first three; fm-0v5.20 takes them at the next pin.

## Result

Pass. No findings. Publish.

# Review: fm-0v5.9 after the failed publish gate

Reviewed `743220d` (one line in `test/foreman/runner_test.exs`) on top of the merge of main `89724b6`. Reviewer: global coordinator `t1dx`, who also wrote the fix.

- Cause: fm-0v5.17 names a build from its ticket and title. The deferred-pickup test still stubbed `--name demo-1`, so prepare missed the stub and the build was held. It failed alone too, so it was not a timing failure.
- Fix: the stub expects `demo-1-build`, the fallback for a ticket with no title. No runner code changed.
- Static gate steps exit 0; 213 of 213 tests pass in four parallel shards. `publish` runs `mix precommit` in full on the committed head.

## Result

Pass. No findings. Publish.

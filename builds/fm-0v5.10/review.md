# Review: fm-0v5.10 round 1

Reviewed `457baf4` on `feat/fm-0v5.10-design-tryit` against base `932d5e4` (10 files, 1,390 lines added; about 800 outside tests). Reviewer: repo coordinator `t5cj`. Partial by agreement: row 7 (retire the design round, start the question writer), a design fix round (row 8), the split relaunch after a pick (rows 10-12) and the PR writer after a try-it (row 22) stop on skills gaps sk-xr6.50, .51, .52 and .53.

Depth: `design.ex`, `build.ex`, `records.ex`, `repo.ex`, `repo_facts.ex` and `effects.ex` were read in full. `drive.ex` (537 changed lines) was read at the level of which effect runs which script, not line by line; its behaviour is taken from the runner tests and the two release checkpoints.

## Standards

- **Important: none found.** Every new step is an effect the table names, run through a dispatch script; no row, state or event was added. Row 22 runs `log_publish` only and starts no writer, as directed.
- **Minor:** `Records.stage_state/2` rebuilds `design_review`, `design_pick` and `rebriefing` from the first element of an agent record's `inputs` (`"mockups"`, `"picked build"`) and from a `Retiring design tip` loop field. The runner wrote those itself and the record has no typed field for a job, but it is a tag carried in a list meant for paths. A typed job field on the agent line would remove it (worth asking skills alongside sk-xr6.52).
- **Minor:** `Design.current_captures/3` decides whether mockups belong to the current round by comparing file modification times with the round brief's. It fails towards waiting, which is the safe side.

## Spec

- Rule 5: a visible ticket with no pick goes to design, never to build; a pick is read from docket (`design_approved`, a 64-hex proposal, the approved option matching the single picked option) and copied verbatim; an open or unverifiable question moves nothing; an already picked or owner-specified ticket goes straight to build only when the brief's Design line matches docket's current decision.
- Rule 6: a passing review of a visible build logs try-it and starts the presenter; only a presenter result for the current head logs publish; an older or failed result sends one round; a corrected head cannot reuse the earlier try-it.
- The scratch release is two runs by design: select to the row 7 stop, and a separate record of an already-retired design from pick to `writing_pr`. No single run goes select to end.
- The initial build name still uses the old shape; fm-0v5.17 owns it.
- No scope creep. `factory.pin`, the generated table and `tickets/` are unchanged.

## Risk

- The two load-bearing checks are that a wrong or stale Design line cannot reach `launch.py start`, and that a stale try-it cannot reach publish. Both have runner tests asserting the exact stub argv, and a mutation of the fills check turned its tests red.
- `RepoFacts` now treats a `needs_design` ticket as startable for a design round on a matching grant; where the capacity report has no `granted` key it falls back to free capacity, as the existing unclaimed path does.
- No repo is set to drive, so none of this runs outside tests today.

## Blocking

The branch does not merge with main `135fe1d`: conflicts in `README.md`, `lib/foreman/runner/drive.ex` and `records.ex`, and the hold work in fm-0v5.9 (now in its own merge round) edits the same files again. The merge round for this build is sent once fm-0v5.9 has merged, so it merges once.

## Result

Findings: Standards 0 Important (2 Minor); Spec none blocking; Risk none blocking. Waiting to be sent back for the base conflict after fm-0v5.9 lands.

# Review: fm-0v5.10 round 2

Reviewed `644e00a` (merge `325f0da` of `457baf4` and main `135fe1d`, plus one test tag). Reviewer: repo coordinator `t5cj`. Read: the merge commit's combined diff under `lib/`, the round 2 report's merge, question and "Not verified" sections, the gate record.

## Standards

- **Important: none.** The resolution keeps both sides: main's `start_answerer`, the fail-closed `relay_answer` and row 29 with `approved` only; the branch's design, pick and try-it effects. No `regate` handler came back. Round 1's two Minor notes stand.

## Spec

- `Records` rebuilds the design substate first and then applies main's question overlay, so an answerer receipt in a design round rebuilds `asked` with `return_to: designing`; design observations do not run while `asked`.
- The new test was red on the mechanical merge (the overlay was dropped for `designing`) and passes now. The return to designing uses a relay stubbed in the test only; production relay still refuses.
- Pin, generated table, question module, replay module and `tickets/` are identical to main.

## Risk

- Unchanged from round 1. Suites: 178 of 178, twice parallel and once serial; both scratch release checkpoints passed; `mix precommit` exit 0 at `644e00a`.

## Blocking

Merges cleanly with main `135fe1d`, but conflicts in `lib/foreman/runner/drive.ex` with fm-0v5.19 (pull request 17, awaiting approval) and with fm-0v5.9 (reviewed, next to publish). Held for one more merge round after both have merged.

## Result

Pass on the code. Not published yet: waits for pull request 17 and fm-0v5.9, then a merge round.

# Review: fm-0v5.10 round 3

Reviewed `53589ca` (merges of main `1d12701` and `89724b6` into `644e00a`, plus the visibility fix). Reviewer: repo coordinator `t5cj`. Read: the report's change, docket-record and red/green sections, the `design.ex` diff in full, the gate record.

## Correction to rounds 1 and 2

Both earlier reviews passed a defect: `Design.initial/2` read `visual` from `docket ls` rows, which the real command does not return, and its last clause treated a row without the key as not visible. Against the real docket a visible ticket would have skipped the design round. The stubs returned a richer shape than the real command and I did not check them against it. Found by the build while merging fm-0v5.19, which reads `docket show`.

## Standards

- **Important: none remaining.** `Design.ticket/3` reads `docket show T --json`, checks the id, and accepts only `no`, `yes` or `specified`; anything else is an error. The catch-all clause now refuses. Initial design, the product-review verdict and publication all use it.
- Fixtures' `ls` rows now omit `visual` and `visual_quote`, matching a real row quoted in the report.

## Spec

- A visible ticket takes the review row even when routing says no review, then try-it; it cannot publish from a writer result without a try-it for the current head.
- A non-visible skip-path writer is rebuilt as the skip path, not as a try-it publish.
- `Records` order: stage and design substate, then `internal_state/3`, then the question overlay.
- Five checks were red with real-shaped rows before the fix; eight focused tests pass.

## Risk

- Suites 198 of 198 (twice parallel, once serial) at `16c8adb`; after the second merge, nine focused checks, both release checkpoints, and `mix precommit` exit 0 at `53589ca` (the gate reruns the whole suite).

## Blocking

Does not contain fm-0v5.9 (holds), which publishes first and overlaps in `drive.ex`. One last merge round after it merges.

## Result

Pass on the code. Not published yet: waits for fm-0v5.9.

# Review: fm-0v5.10 round 4

Reviewed `b362314` (merge of main `8d79ab5`, fm-0v5.9, into `53589ca`). Reviewer: repo coordinator `t5cj`. Read: the merge commit's combined diff under `lib/` (small: `drive.ex`, `packet.ex`, `records.ex`), the report's change, hold and "Not verified" sections, the gate record. As in round 1, `drive.ex` as a whole (571 changed lines against main) was read for which effect runs which script, not line by line; its behaviour is taken from the runner tests and the release checkpoints.

## Standards

- **Important: none.** No `Hold` code or generated row changed. The branch contains main.

## Spec

- The four known stops in the visual path (row 7's unavailable pair, a refused design fix round, a refused split relaunch, no writer after try-it) now go through main's hold row: a recorded hold with `return_to` `design_review`, `design_review`, `rebriefing` and `writing_pr`, a docket hold and one recovery start each.
- A hold during `designing` or `trying` records that state, starts one recovery worker, resumes there and survives a restart; an owner stop during try-it records `trying` and starts no recovery worker. A mutation of the return target turned all three red.
- A held build runs no design or try-it observation.
- `Records` order: stage and design substate, `internal_state/3`, question overlay, then the recovery record.

## Risk

- Suites 235 of 235 (twice parallel, once serial); both scratch release checkpoints; `mix precommit` exit 0 at `b362314`, a tree that already contains main.
- Partial: on the current pin, row 7, a design fix round, the relaunch after a pick and the writer after try-it still stop (now as holds). Skills has shipped all four; they arrive with fm-0v5.20's pin and a follow-up build on this ticket.

## Result

Pass. No findings. Publish.

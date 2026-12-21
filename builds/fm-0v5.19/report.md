# fm-0v5.19: Pin the skip-review report rows

## What changed

`factory.pin` now contains:

```text
07ac1ce87acdef92ee3ef9590092029100a8d27b 44f709c8f8f9b188c54e7d10136f7a864ac7de0a1ee61ffc2a4e614ff7cb2bb5
```

`Foreman.BuildMachine.digest/0`, `git show 07ac1ce:factory/factory.yaml | sha256sum` in skills, and `sha256sum` of the live skills blueprint at launch all returned `44f709c8f8f9b188c54e7d10136f7a864ac7de0a1ee61ffc2a4e614ff7cb2bb5`. Skills main moved during the build to `294f39eed2995a17b6c57935484dbd6220c9ece0` (`4014001acd5e60b79f7ee13e68da45d17f7c1e22a87f178644699d9898c58b61`). Per brief, this build does not take the owner-resume row 40, owner-hold row 36 effects, `retire --abandon` contract or `hold-recovery` label. Those belong to fm-0v5.20. The runner's existing live-digest selection check will refuse new selections against that newer blueprint until the next pin.

Drive asks Docket for the project route when it sees a stopped builder's report. Only a literal `needs_review: false` plus an explicitly non-visible ticket sends the report to the PR writer. The writer packet uses the verified branch head, report and gates, with no review document. Runner reconstruction recognizes the writer's agent record while the logged stage is still `build`. It announces `publish` only after dispatch records the move. At writer completion, the runner checks routing and visibility again. If the skip is no longer justified, it holds without calling publish; the table has no `writing_pr → reviewing` row for that case. Correction reports still go to review.

### Routing reads

`RepoFacts.needs_review/2` runs `docket repo review-routing --json` through the read-only command runner in the project checkout. This is the command used by dispatch's `closeout.py`, not a rule copied from Docket. Real replies:

```text
foreman: {"project_type":null,"needs_review":null}
skills:  {"project_type":"production","needs_review":true}
```

`needs_review` must be a JSON boolean in a successful object response. A failed or timed-out command, invalid JSON, a missing or null field, or any non-boolean value (including `0`) is unknown. Even a nonzero exit with `false` on stdout is unknown. For a false route, `Drive` reads `docket show <ticket> --json` and checks the returned ticket ID before applying the existing visibility mapping. Real sample: `docket show fm-0v5.19 --json | jq -c '{id,visual}'` returned `{"id":"fm-0v5.19","visual":"no"}`; `docket ls --json` returned the ticket without a `visual` field. A failed or unrecognized visibility read cannot authorize a skip.

The watcher does not use today's routing to assert a past decision. A direct `build → publish` record with dispatch's exact `gates pass; publishing` reason and a head, on an explicitly non-visible ticket, agrees but is marked inferred. Dispatch does not save the raw routing reply. A visible, unclassified or unexplained skip still disagrees.

### Generated diff against `135fe1d`

`lib/foreman/build_machine.ex`, the two declared rows in order:

```diff
   transition(:reported,
     from: :building,
     to: :reviewing,
+    guard: :review_required_or_visible,
     do: [log_review: nil, start_reviewer: nil],
     notes: [actor: :world]
   )
+
+  transition(:reported,
+    from: :building,
+    to: :writing_pr,
+    guard: :review_not_required_and_non_visible,
+    do: [start_pr_writer: nil],
+    notes: [actor: :world]
+  )
```

`docs/machines/build_machine.md`, complete transition-matrix diff:

```diff
-| building | reported | -> reviewing (actor: world) | log_review(), start_reviewer() |
+| building | reported [review_required_or_visible] | -> reviewing (actor: world) | log_review(), start_reviewer() |
+| building | reported [review_not_required_and_non_visible] | -> writing_pr (actor: world) | start_pr_writer() |
+| building | reported | -> held (generated_from: "spec row 35") | log_hold(), docket_hold(), start_recovery() |
```

The generated source also updates pin metadata, declares the two guards and wrappers, moves `start_pr_writer` to its first-use position, and splits the generated `reported`/`question` fallback grouping to include `building` for `reported`. The diagram reflects the same edge and grouping changes and renumbers its set IDs. A compiled comparison against the base found **797 other state/event choices unchanged**, comparing ordered kinds, guards, destinations, effects and notes. A separate matrix comparison found **861 other entries unchanged**.

## Red and green evidence

| Seam | Red observed | Green evidence |
|---|---|---|
| Generator | Comparing the live blueprint to the old compiled table, then running `mix foreman.factory.generate --check` with the new pin but stale artifacts, both returned `lib/foreman/build_machine.ex differs from pinned generation`. | Regeneration and `--check` passed: `11 stages, 9 workers, 0 errors`. The pinned-digest assertion passed. |
| Guards | `report guards are complementary and skip only for a known non-visible no-review build`: old unconditional behavior gave `{true, false}` instead of `{false, true}`. | The test checks both guard results and actual `BuildMachine.step/3` output across the visibility/routing combinations. |
| Runner | `a non-visible no-review report starts only its selected worker`: expected `:writing_pr`, got `:reviewing`. `restart holds a direct-path writer if routing is no longer known`: expected `:held`, got `:publishing`. | Script-backed fixtures check exact worker and review-log calls for both branches, null and malformed replies, nonzero with false stdout, visible/specified and unknown visibility, restart, head binding, and no publish-stage announcement before gates. |
| Model | The regenerated table against the old model failed with `<<"unknown model guard", "review_required_or_visible">>`. Widening the modeled skip guard to admit a visible build violates `PublishOnlyReviewedHead` and `VisibleTriedBeforePublish`. | TLC holds all six rules without deadlock: **114,820 generated, 1,906 distinct, 0 queued**, depth 26. The review waiver is tied to the current head and cleared on head changes. The illegal-edge mutant still violates `StepsFollowBlueprint`; approval and changed-head mutants now have a shorter, eight-step witness via the lawful skip. |
| Watch | All four `watch replays a … skip` cases initially saw `runner_to: nil` and `input unrecognised` instead of a table decision. | The dispatch skip agrees with an inference marker; the unexplained, visible and unclassified skips disagree and produce the expected bug in scratch. |

The focused runner, watcher, generator and TLC run passed **40 tests** (`t5pw`); the subsequent mutation-table run passed **9 tests** including the retained illegal-edge check. Initial full gate `t5pz` failed on two stale snapshot mutation fixtures (the removed-edge fixture was a no-op and the injected edge shifted to row 41), plus `script-backed scratch build goes from select to end once` exceeding 60 seconds. The corrected snapshot fixtures and scratch lifecycle passed **4 tests in 63.3 seconds** (`t5qh`). The final commit uses the same per-test `150_000` ms cap as fm-0v5.9; no global timeout changed.

## Review findings

- **Standards: Ready.** The generated state machine chooses the destination and effects; the guards stay pure. Drive measures inputs and restarts from existing agent records rather than adding a second transition table. Fixed the two stale snapshot fixtures without weakening their checker assertions. Other runner machines were outside review.
- **Spec: Ready.** Only `building / reported` changes in the compiled table. Scratch calls prove the PR writer starts without opening review in the one eligible case; the fallback cases still log review and start the reviewer. Pre-publish refusal uses the existing hold row. Sibling design and recovery behavior was outside review.
- **Risk: Ready within the brief.** Proof level 4: real offline Docket reads and the real runner wired to scratch command stubs show that only a successful literal false plus explicit non-visibility selects the direct route, and that a changed or unavailable reply prevents publication. No record schema or Docket policy changed. There is still an upstream window between this check and `closeout.py`'s own read after gates: if the route changes there, dispatch can synthesize review stages without running a reviewer. The coordinator took this as separate skills work; this build did not change dispatch.

## Final gate

Commits: `20369d4b9d244e51cd0c6f1c35102918dc72b362` (implementation) and `6006003c6d83436646d476250b69dbd8369eb7c4` (fixture and timeout corrections). The worktree is clean; `git diff --check` is clean and no `tickets/` paths changed. Offline `docket check` returned `valid: true`, no errors and an unrelated fm-0v5.10 warning.

From the main checkout, with `FOREMAN_SKILLS_CHECKOUT` and `HOUSE_GUARD_CHECK_FILE` pointing at the skills checkout and checker, and `ERL_FLAGS='+S 2:2'`:

```sh
nice -n 19 python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.19 --gate 'mix precommit'
```

Exact command list: `mix precommit`, in `~/dev/utils/fm-0v5.19-pin-skip-review`. `gates.json` records exit 0 at HEAD `6006003c6d83436646d476250b69dbd8369eb7c4`. Terminal `t5qk` exited 0:

```text
check_gate fm-0v5.19: ok
gates chore/fm-0v5.19-pin-skip-review: ok
```

No child agents, previews, pushes or PRs. Scratch command terminals `t5p7`, `t5pf`, `t5pj`, `t5pk`, `t5pn`, `t5pv`, `t5pw`, `t5pz`, `t5qh` and `t5qk` have exited and are left for coordinator cleanup.

## Not verified

No live launch, publication or merge ran. The false route and publication effects were exercised through scratch scripts; the real Docket probes here returned null and true. The in-closeout routing race is not fixed or verified by this slice.

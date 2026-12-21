# fm-0v5.14: Pin recovery to the interrupted state

Commit: `90ea8f5775c1e7537ef71c57d5d4d746434da2cb` on `chore/fm-0v5.14-pin-bump`. The worktree is clean. No files under `tickets/` changed.

## What changed

`factory.pin` now points at skills `e74714941c9915f64af6933a58939f9c992dc14b`, the cached `origin/main` tip at launch and a descendant of `a24705c`. The SHA-256 of its `factory/factory.yaml` blob is `0b340d3d4ed3edcda2f8ea15ee25ff0330f745a4071f462c9e0d55d7bb4a624f`. The compiled `Foreman.BuildMachine.digest/0` and `sha256sum ~/dev/utils/skills/factory/factory.yaml` both returned that digest. The live skills blueprint matches the pinned blob.

The blueprint diff changes only row 37. The complete generated diff in `lib/foreman/build_machine.ex` and `docs/machines/build_machine.md` is:

- The Elixir header and `pin/0` and `digest/0` carry the new pin and digest.
- The guard declaration, row guard, and guard wrapper change from `return_to_or_edge` to `return_to_only`.
- The `held` / `recovery_resume` destination changes from `{:data, :target, ...}` to `{:data, :return_to, ...}`. The same 16 staged states remain in the destination list. `done` and `abandoned` are removed. The generated diagram and matrix show the new guard and data key on those 16 edges and remove the two end-state edges.
- No other transition, fallback, state or event declaration, actor, or effect changed. Row 37 still emits `docket_release` and `log_recovery`.

`BuildGuards` checks equality against a known `return_to` state. The destination list separately rejects states outside the staged states. The model keeps the requested `target` as guard input, so it still models mismatches. The destination reads only `return_to`. `BuildModel` already renders both data keys and needed no change. Replay sends the same `return_to` and `target` data through the table for both paths. No log fields changed.

## Evidence

- `mix foreman.factory.generate --check` failed after the pin update and before regeneration, identifying the stale generated file. It passed after regeneration. The pinned-blob digest test passed.
- The new end-state regression failed on the base: `BuildMachine.step/3` returned `{:done, [docket_release: nil, log_recovery: nil]}`. It now rejects `:done` as an invalid `return_to` destination. The same-state test resumes at `:reviewing` and returns both effects.
- TLC initially failed on the unmodelled `return_to_only` guard after regeneration. `mix foreman.model.check` now holds all six rules with no deadlock: **63,129 generated, 1,065 distinct, 0 left**, search depth 26.
- A focused ExUnit run covered the generator, TLC and watcher: **43 tests, 0 failures**. An earlier combined run hit the shell tool's 90-second limit. The Herdr rerun completed in 108.4 seconds. In the scratch watcher test, a request to recover from `building` into `reviewing` recorded `runner_to: nil` and `agree: false`. A direct replay probe also confirmed that a same-state resume lets the next normal move proceed. Both the removed guard name and an unrecognised name raised in a runtime probe.

| TLC mutant | Violated rule | Steps |
|---|---|---:|
| `merge_without_approve` | `MergeOnlyApprovedHead` | 9 |
| `visible_skips_design` | `VisibleDesignFirst` | 4 |
| `visible_skips_try_it` | `VisibleTriedBeforePublish` | 11 |
| `keeps_changed_head` | `PublishOnlyReviewedHead` | 9 |
| `report_straight_to_publish` | `StepsFollowBlueprint` | 5 |
| `select_without_go` | `NoBuildWithoutGo` | 1 |
| `recovery_by_edge` | `VisibleDesignFirst` | 4 |
| `recovery_by_stage_row` | `VisibleDesignFirst` | 6 |

Both recovery mutants redirect the destination to the requested `target` and widen the guard. Widening the guard alone cannot make row 37 jump to `target`. Both mutants also still break `PublishOnlyReviewedHead` and `VisibleTriedBeforePublish` when TLC checks those rules separately.

## Review notes

- **Standards:** Removed the obsolete guard comment and kept recovery policy in the generated DSL and pure guard. No open findings. No review of other machines or the runner's drive path.
- **Spec:** Only row 37 changed. The retained `target` is required by `return_to_only`; it is not read by the destination. No open findings. No work on the Phase W bar or sibling tickets.
- **Risk:** No persistence or record format changes. Scratch watcher integration exercised the rejection path and a direct call exercised the normal move after a valid resume. No open findings. No live runner against real repos, per the brief.

## Final gate

Ran from the ticket checkout with `FOREMAN_SKILLS_CHECKOUT` and `HOUSE_GUARD_CHECK_FILE` set and `ERL_FLAGS='+S 2:2'`:

```sh
nice -n 19 python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.14 --gate 'mix precommit'
```

Exact gate command list: `mix precommit`, run in `~/dev/utils/fm-pin-bump`. The warnings-as-errors gate passed at `90ea8f5775c1e7537ef71c57d5d4d746434da2cb`. Receipt: `builds/fm-0v5.14/gates.json`. Terminal `t56x` exited 0:

```text
check_gate fm-0v5.14: ok
gates chore/fm-0v5.14-pin-bump: ok
```

`docket check` passed in the main checkout. No remaining build work. Focused test terminal `t56t` and final gate terminal `t56x` have exited. No child agent sessions or previews were started.

# fm-0v5.18: Pin the single-regate merge rows

Commit `15a7221bfef6da4733bece7b8e2329875f9ae6c7` on `chore/fm-0v5.18-pin-regate`. The worktree is clean. No files under `tickets/` changed. No remaining build work.

## What changed

The new `factory.pin` line is:

```text
7257323592d19c166c84a448be9e0b176471813b 38529f9bad57fefe271a927eeea88c5180e7a354eaa11948c9d9872f13a2af3e
```

The compiled `Foreman.BuildMachine.digest/0`, `git show 7257323:factory/factory.yaml | sha256sum` in skills, and `sha256sum` on the live skills file all returned `38529f9bad57fefe271a927eeea88c5180e7a354eaa11948c9d9872f13a2af3e`. The cached skills `origin/main` is newer (`688856728f4619296871f8d74da8689bf3dfc8e1`) but differs from `7257323` in neither `factory/factory.yaml` nor `docs/specs/factory-runner.md`.

Regenerated rows 29 and 30, in order:

```elixir
  transition(:merge_failed,
    from: :merging,
    to: :merging,
    guard: [:clear, :regate_passes],
    do: [approved: nil],
    notes: [actor: :runner]
  )

  transition(:merge_failed,
    from: :merging,
    to: :reviewing,
    guard: [:clear, :regate_fails],
    do: [log_review: nil, start_reviewer: nil],
    notes: [actor: :runner]
  )
```

`Drive` drops the obsolete no-op `:regate` effect handler. The runner already calls `Integration.probe_regate/2` once before stepping the machine and passes that measured result to both guards. Neither guard nor the replay prediction changes. `BuildModel` reads the compiled rows, and `Runner.tla` already models one pass-or-fail payload for the event. The model abstracts effects by event, and none of its mutants names the old effect list. No model edits were needed.

### Generated diff against `932d5e4`

Only row 29 changes in the compiled table. Row 30 retains the same guard and effects because the shared-result note is a YAML comment.

```diff
diff --git docs/machines/build_machine.md docs/machines/build_machine.md
index c67c8a4..855080a 100644
--- docs/machines/build_machine.md
+++ docs/machines/build_machine.md
@@ -40 +40 @@ stateDiagram-v2
-    merging --> merging: merge_failed [clear and regate_passes] (actor: runner) / regate(), approved()
+    merging --> merging: merge_failed [clear and regate_passes] (actor: runner) / approved()
@@ -721 +721 @@ stateDiagram-v2
-| merging | merge_failed [clear and regate_passes] | -> merging (actor: runner) | regate(), approved() |
+| merging | merge_failed [clear and regate_passes] | -> merging (actor: runner) | approved() |
diff --git lib/foreman/build_machine.ex lib/foreman/build_machine.ex
index d6eecfc..a96ffb4 100644
--- lib/foreman/build_machine.ex
+++ lib/foreman/build_machine.ex
@@ -1,2 +1,2 @@
-# Generated from skills e74714941c9915f64af6933a58939f9c992dc14b. Do not edit; run mix foreman.factory.generate.
-# Blueprint SHA-256: 0b340d3d4ed3edcda2f8ea15ee25ff0330f745a4071f462c9e0d55d7bb4a624f
+# Generated from skills 7257323592d19c166c84a448be9e0b176471813b. Do not edit; run mix foreman.factory.generate.
+# Blueprint SHA-256: 38529f9bad57fefe271a927eeea88c5180e7a354eaa11948c9d9872f13a2af3e
@@ -6,2 +6,2 @@ defmodule Foreman.BuildMachine do
-  def pin, do: "e74714941c9915f64af6933a58939f9c992dc14b"
-  def digest, do: "0b340d3d4ed3edcda2f8ea15ee25ff0330f745a4071f462c9e0d55d7bb4a624f"
+  def pin, do: "7257323592d19c166c84a448be9e0b176471813b"
+  def digest, do: "38529f9bad57fefe271a927eeea88c5180e7a354eaa11948c9d9872f13a2af3e"
@@ -107 +106,0 @@ defmodule Foreman.BuildMachine do
-    :regate,
@@ -332 +331 @@ defmodule Foreman.BuildMachine do
-    do: [regate: nil, approved: nil],
+    do: [approved: nil],
```

## Evidence

- Against the old pin, generating in memory from the `7257323` blueprint and comparing with the checked-in table exited 1: `lib/foreman/build_machine.ex differs from pinned generation`. The compiled digest was still `0b340d3d…`. After the pin edit but before regeneration, `mix foreman.factory.generate --check` reported the same stale file. After `mix foreman.factory.generate`, the precommit generator check passed with `11 stages, 9 workers, 0 errors`.
- The new `a passing regate retries approval without a regate effect` regression failed on the base at `test/foreman/factory_generator_test.exs:96`: `BuildMachine.step/3` returned `{:merging, [regate: nil, approved: nil]}` instead of `{:merging, [approved: nil]}`. The same test passed after regeneration.
- Focused run: `mix test test/foreman/factory_generator_test.exs test/foreman/runner_test.exs:1066 test/foreman/runner_test.exs:1167 --trace --max-cases 4`. Result: 14 tests, 0 failures. The passing-regate test asserts the exact sequence `approved, merge, regate, approved, merge`: one regate and one approval retry. The other four assert `approved, merge, regate` with no second merge. The five test names are:
  - `a failed merge regates once before retrying the guarded line`
  - `a regate gate failure never runs a second merge`
  - `a regate conflict never runs a second merge`
  - `a regate refusal never runs a second merge`
  - `a regate unclassified failure never runs a second merge`
- The direct `mix precommit` run passed: 146 tests, 0 failures, no compile warnings. TLC held all six rules without deadlock: 63,129 generated states, 1,065 distinct, 0 queued, depth 26. All eight mutant tests still detected their expected invariant violations.
- `git diff --check` passed. Offline `docket check` in the main checkout returned `valid: true` with no errors.

## Review findings

- **Standards: Ready.** No findings. The DSL still decides the transition and emits effects as data. The hand-written diff removes one dead clause, and the test checks the pure public `step/3` output. Unrelated runner code was outside the review.
- **Spec: Ready.** No findings. The generated diff matches decision 20 and changes no other row. The shared input and both branch destinations were checked against the compiled machine. Sibling tickets were outside the review.
- **Risk: Ready.** No findings. The removed handler performed no work. The script-backed runner tests prove that one regate call supplies the result and that the retry still uses the guarded merge path (proof level 4, real runner with external commands stubbed). A live merge was outside the review.

## Final gate

Ran in Herdr terminal `t5hc` from the main checkout with `FOREMAN_SKILLS_CHECKOUT` and `HOUSE_GUARD_CHECK_FILE` set to the skills checkout and checker, and `ERL_FLAGS='+S 2:2'`:

```sh
nice -n 19 python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.18 --gate 'mix precommit'
```

Exact gate command list: `mix precommit`. It ran in `~/dev/utils/fm-0v5.18-pin-regate`. `hc wait t5hc` returned exit 0. `builds/fm-0v5.18/gates.json` records the same command and passing HEAD `15a7221bfef6da4733bece7b8e2329875f9ae6c7`.

```text
check_gate fm-0v5.18: ok
gates chore/fm-0v5.18-pin-regate: ok
```

Terminals `t5g2`, `t5g5`, `t5gb`, and `t5hc` have exited. No child agents or previews were started.

## Not verified

No live forge merge or real regate ran, per the brief. The regression tests count calls through scratch command stubs, not production services.

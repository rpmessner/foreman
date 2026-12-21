## Summary

```diff
 verified merge catch-up: merge-approval → integrate
-  approval head unrecoverable → disagreement
+  same published PR and a recoverable head → use the published head, mark it inferred
```

A different PR or a near-match reason still disagrees. `closeout.py approved` still supplies the explicit head without an inference marker. The README now says that in-flight builds are followed from their next stage change and only builds followed from `select` count toward the 10.

## Evidence

The fixture copies the `sk-xr6.33` stage log verbatim. Its seventh stage change went red on the base (`1 test, 1 failure`), reproducing the real watch line, then agreed after the fix (`1 test, 0 failures`).

**Before — fixture replay on the base:**

```text
- Runner: {"agree":false,"at":"2026-12-21T16:38:32.164755+00:00","coordinator_to":"integrate","entry_at":"2026-12-21T02:29:00Z","factory_digest":"0b340d3d4ed3edcda2f8ea15ee25ff0330f745a4071f462c9e0d55d7bb4a624f","facts":["stage log index 6","input approved","state awaiting_approve","clear true","visible false (current ticket; past labels not recoverable)","approval head unrecoverable","published head 99b7cd1100d8f9c3e2a0aa88828cdd4a6d4badba"],"from":"merge-approval","kind":"watch","runner_to":"merge-approval","runner_version":"0.1.0"}
```

**After — fixture replay with the fix:**

```text
- Runner: {"agree":true,"at":"2026-12-21T16:39:35.973020+00:00","coordinator_to":"integrate","entry_at":"2026-12-21T02:29:00Z","factory_digest":"0b340d3d4ed3edcda2f8ea15ee25ff0330f745a4071f462c9e0d55d7bb4a624f","facts":["stage log index 6","input approved","state awaiting_approve","clear true","visible false (current ticket; past labels not recoverable)","approval head 99b7cd1100d8f9c3e2a0aa88828cdd4a6d4badba","published head 99b7cd1100d8f9c3e2a0aa88828cdd4a6d4badba","input inferred from coordinator destination","approval inferred from verified merge catch-up row"],"from":"merge-approval","kind":"watch","runner_to":"integrate","runner_version":"0.1.0"}
```

The mismatched PR, near-match reason, and explicit approval were pinned before the change (`3 tests, 0 failures`). Afterward, `mix test test/foreman/runner_test.exs:215:225:235:243 --max-cases 4` passed all four cases; the whole runner module passed 24 tests. Removing the new branch's PR equality check made the mismatched-PR test fail with `agree: true`; restoring it returned the test to green. `docket check` in the main checkout returned `valid: true`.

Final gate command list: `mix precommit` only. Ran on committed HEAD `8398098b0c7eae2f311f32d4a500e83e7076d39b` via:

```sh
hc run --bg --label ticket=fm-0v5.16 --label scratch=1 --cwd ~/dev/utils/foreman env ERL_FLAGS='+S 4:2' FOREMAN_SKILLS_CHECKOUT=~/dev/utils/skills HOUSE_GUARD_CHECK_FILE=~/dev/utils/skills/pi/house-guard/check-file.py nice -n 19 python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.16 --gate 'mix precommit'
```

```text
check_gate fm-0v5.16: ok
gates fix/fm-0v5.16-watch-catchup: ok
```

Herdr terminal `t5h1` exited 0; `builds/fm-0v5.16/gates.json` records the passing HEAD and exit 0. No preview or browser checks apply; the replay is the runnable check.

## Merge Danger

**Door:** two-way

**Blast Radius:** watcher

Only future watch decisions for this exact catch-up row change. Existing watch lines are not rewritten.

## Review notes

Reviewed against `1556ac50115c54e186af5ce1361bac446a1c6f7f` in order:

- **Standards — Ready, no findings.** Replay derives input; `BuildMachine` still decides the transition. Changes to the runner test file form one contiguous block.
- **Spec — Ready, no findings.** Only replay, its fixture/tests, and one README sentence changed. The exact script reason and matching published PR are required; the catch-up uses the shared marker and adds a source fact. No forge or Docket pull lookup, pin change, or baseline behavior change.
- **Risk — Ready, no findings.** The persisted watch-line shape is unchanged. The key safety check is PR equality: the production watcher replay rejects the mismatched PR, and the mutation run proves the test detects removal of that check. The tally already reads the shared marker from `facts`; its existing eligibility filter is unchanged.
- **Not verified:** No live watcher or merged-main run. The live watcher was left untouched, and the coordinator owns publication and merging the newer main. All test/gate command terminals finished: `t5g6`, `t5g9`, `t5gg`, `t5gj`, `t5gt`, `t5gv`, `t5gw`, `t5h1`. No child agent sessions started.

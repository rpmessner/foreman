# fm-0v5.38 build report

**Partial; stopped by owner direction.** The new runner replaces this work. The branch `feat/fm-0v5.38-settings-guards` is clean at `8a89e12135cc89fcf7c4a687fcf4ffa51c742d3d`. Nothing was pushed or merged.

## What changed

- Pinned skills to `03cb231e47213be7c738b73fec8695fcb15d24d2`, verified the YAML SHA-256 `69ed32c268b9114a4209926bd6e2b73856e9e5a5b6cca7a784f0e1ad6ef228f5`, and regenerated the machine and diagram. The generator collapses equivalent event sources without losing row actor notes and refuses conflicting event kinds by name.
- Added the six settings guards and their model. The driven runner only skips a visible stage on affirmative docket evidence. Legacy review routing still applies without a review row; it cannot waive review for visible work. The writer rechecks settings on the direct publish route and omits `install.json` only when a fresh install skip was recorded and the file is absent.
- Left skills, replay, `settings_refusal`, the follows marker, dispatch scripts and tickets untouched.

## Verification

Focused runner, generator and TLC suite: **50 tests, 0 failures** (`/var/tmp/fm-0v5.38-focused-r2.log`). The new review-skip, both-skipped, design-skip, reviewed-but-no-try-it and install input cases failed before their fixes. Missing, failed and malformed rules cases failed under an explicit fail-open/default-denial guard mutation, then passed after restoring the fail-closed route. Both generator source tests went red first. The snapshot regression check passed separately: **4 tests, 0 failures**.

The recorded closeout command, from `~/dev/utils/foreman`, was:

```sh
export FOREMAN_SKILLS_CHECKOUT=$HOME/dev/utils/skills
export HOUSE_GUARD_CHECK_FILE=$HOME/dev/utils/skills/pi/house-guard/check-file.py
export ERL_FLAGS='+S 4:4'
nice -n 19 python3 "$FOREMAN_SKILLS_CHECKOUT/skills/dispatch/scripts/closeout.py" gate fm-0v5.38 \
  --gate-timeout 7200 \
  --gate 'mix foreman.factory.generate --check' \
  --gate 'mix foreman.model.check' \
  --gate 'mix precommit --max-cases 4'
```

- `b7b6f50`: generator and model passed. `mix precommit` ran 364 tests with two failures: fixed-position row assertions in `test/foreman/factory_snapshot_test.exs`. Fixed in `8a89e12`; diagnostics still have to name a numbered row, the event, and the missing edge.
- **Last completed full gate, `8a89e12`:** generator and model passed. `mix precommit` ran 364 tests with one failure: the existing `an open pictured question waits; its owner pick supplies the real brief after restart` test hit the 60,000 ms ExUnit timeout under load. Closeout exited 1 and did not record a passing receipt. Logs: `/var/tmp/fm-0v5.38-gate-r2.log` and `~/dev/utils/foreman/builds/fm-0v5.38/gate-fail-2.log`.
- Same-HEAD retry `t105s` was stopped on owner direction before completion. Its log (`/var/tmp/fm-0v5.38-gate-r3.log`) ended at `check_gate fm-0v5.38: ok`. There is **no passing full gate** for this HEAD.

## Review notes

- **Standards:** The generated table owns transitions; guards remain pure and commands stay in the interpreter. The direct-route recheck now uses the table rather than copying its conditions. Fixed the hard-coded snapshot row numbers. No other open Standards finding.
- **Spec:** Covered driven routes, generator conflicts, model invariants and mutants, and the install writer input. Replay was explicitly left unchanged; the finding below is for any successor that keeps watch mode.
- **Risk:** The writer test with a revoked review skip confirms it routes back to review without writing `pr.md` or invoking publish. A probe against pinned skills `closeout.py:612–623` confirmed an upstream limitation: launch accepts a design-labelled visible ticket with the canonical No Design line when passed `skipped=[ticket]`, but `publication_design` calls `check_approval` without that skip and rejects it before publishing. Coordinator notified. No live driven project, release restart, PR publication or merge was attempted.

### Watch replay finding

From the build worktree, using the compiled test beams, the following exact call showed that replay does not use the recorded settings skip:

```sh
ERL_FLAGS='+S 2:2' elixir -pa _build/test/lib/foreman/ebin -e 'alias Foreman.Runner.Replay; skip = %{"kind" => "event", "event" => "skipped", "skipped" => "design", "setting" => "design", "value" => "never"}; move = %{"kind" => "stage", "at" => "2026-12-28T00:00:00Z", "from" => "prepare", "to" => "build"}; [{^move, context}] = Replay.contexts(%{log: [skip, move]}); {prediction, _} = Replay.predict(move, context, %{"labels" => ["design"]}, {"/tmp", "demo-1", "demo-1"}, true); IO.puts("Recorded #{move["from"]} -> #{move["to"]}; watch predicts #{prediction}")'
```

```text
Recorded prepare -> build; watch predicts design
```

Commits: `db961f2` equivalent event sources; `b7b6f50` pin, runner and model; `8a89e12` snapshot diagnostics. Scratch terminals: `t1046`, `t1048`, `t104b`, `t1050` exited; `t105s` stopped. No interactive child sessions or preview.

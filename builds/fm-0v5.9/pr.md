## Summary

The runner can now hold a build, start one recovery agent for it, and continue or wait for the owner, all from the table's hold rows (decision 20 rows 33 to 39). Until now a fault only printed a local hold line and stopped.

```text
fault or missing rule in state S          (timeout, agent-failed, launch-failed,
                                           install-failed, result-unknown, usage-limit, no row)
  table: S --fault--> held  [log_hold, docket_hold, start_recovery]
    loop_record.py event T hold --cause C --state S ...
    docket hold T --reason "C: ..."
    launch.py worker recovery T ...        # exactly one

held build
  takes no step except recovery, release or abandon
  other builds in the repo keep moving
  a build question is logged and ignored

recovery result (validated)
  resume at S only  -> release docket hold, log recovery, continue from S
  owner             -> log it, wait for the owner
  abandon           -> refused: free text never authorises it

owner
  docket hold on a build   -> held, no recovery agent; release continues
  stop instruction         -> held; instruct.py stop owns the interrupt
  other instruction        -> live build: held for recovery; held build: stays pending
```

- A hold that interrupts an uncertain publish, approval or merge resumes without repeating the call.
- A hold that interrupts a build waiting on an answer records the underlying state, not `asked`.
- On the skip-review path, "routing no longer allows the skip" becomes a recorded hold with `return_to: writing_pr`.
- New module `lib/foreman/runner/hold.ex`; the rest is in `build.ex`, `records.ex`, `drive.ex`, `repo.ex`, `repo_facts.ex`.

Partial: abandon retirement, a typed owner resume, an owner wait with no linked question, and a crash before `closeout.py approved` writes its receipt all fail closed. Skills has since shipped the first three; fm-0v5.20 takes them with the next pin.

Tickets: fm-0v5.9

## Evidence

Nothing to try by hand: no repo is set to drive, and the release refuses new selections while the live blueprint is ahead of the pin.

- **Before:** `a closed pull records a missing-rule hold and starts one recovery worker` failed with `{:not_implemented, :log_hold}` and no `return_to`.
  **After:** passes; the built release in a scratch repo printed

  ```text
  HOLD missing-rule: pull closed before integration
  AGENT recovery t80
  merge-approval → integrate (approved)
  integrate → close-out (merge_verified)
  close-out → end
  ```

- **Before:** the four `interrupted … holds and does not replay after recovery or restart` tests re-held.
  **After:** pass; the stub call log shows each call once.
- **Before:** `unknown routing holds a direct-path writer once and rebuilds the hold after restart` got `:building`.
  **After:** held, cause `missing-rule`, `return_to: :writing_pr`, one hold, one recovery start, no publish.
- Suites: 207 tests, 0 failures, twice in parallel and once serial.
- **Gate:** `mix precommit` exit 0 at `75e3250`. After main `89724b6` was merged in, it failed on one test, `a pending instruction defers Go pickup before there is a loop`, which still expected the build name from before fm-0v5.17. `743220d` corrects that expectation; no runner code changed. With it, the static steps and all 213 tests pass (run as four parallel shards), and `mix precommit` runs again in full before this branch is pushed.
- Five of the seven cause tests (timeout, agent-failed, launch-failed, result-unknown, install-failed) were not seen red on their own; they passed once the shared hold interpreter existed, which was seen red through `missing-rule` and `usage-limit`.

Not verified: a live hold in docket's window, a real recovery agent, any real repo in drive mode.

## Merge Danger

**Door:** two-way

**Blast Radius:** contained

Reverting restores the local-hold behaviour. Nothing runs outside tests until a repo is set to drive. Once one is, this code places and releases docket holds and starts recovery agents: `docket release` has no compare-and-release token, so a hold changed by someone else between the runner's fresh read and its release is not covered.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

## Summary

The pin moves to skills `4ab2ad2`, and the owner's stop, resume and abandon now run from the table.

```text
owner stop instruction (row 36)
  held  [log_hold, instruct_stop]        # the stop call is a table effect now

owner resume instruction (row 40, new)
  held --owner_resume [matching_owner_stop]--> the interrupted state
    [instruct_resume, log_recovery]

  matching_owner_stop is true only when
    the hold was placed by this build's stop instruction
    that stop is recorded done, for this terminal and round
    the resume follows it in note order, with no newer stop
    docket's hold still waits on that stop
    the return target is the state the hold recorded

owner abandon (row 34)
  [log_end, retire_keep]                 # closeout.py retire T --keep REASON --abandon
  needs a verified abandonment fact; after a recorded end, a restart finishes retirement once

recovery (rows 35, 38-39)
  the recovery agent's address is linked to its hold after launch
  "ask the owner" must name the docket question or step it waits on
```

Tabled and modelled on this pin, with effects that refuse by name and become recorded holds until their own builds: the design question in three steps (rows 7, 7a, 7b), the PR writer after try-it (row 22), the route back to review (row 24a), answer relay (rows 15-16).

Unchanged: the design fix round (row 8) and the relaunch after a pick (row 11) keep their existing adapters.

Tickets: fm-0v5.20

## Evidence

Nothing to try by hand: no repo is set to drive.

- **Before:** the generator check against the live blueprint failed with `lib/foreman/build_machine.ex differs from pinned generation`.
  **After:** 11 stages, 9 workers, 0 errors; compiled digest `0d214acd…7116` equals the blueprint's SHA-256 at `4ab2ad2`.
- **Model:** TLC holds all seven rules, 2,353 distinct states. Removing the resume guard, or changing its return target, violates `OwnerResumeMatchesStop`.
- **Before:** with the guard forced false, a resume produced another hold.
  **After:** valid facts return to `:building`; a missing or wrong hold, wrong round or ticket, wrong return state, newer stop, bad order and an already-done resume are each refused.
- **Before:** a restart after a logged but unattempted stop made 0 stop calls.
  **After:** 1; and restarts at each resume outcome (recorded, seen, acting, done) continue correctly.
- Built release in a scratch repo: `closing → held → closing → done` for stop and resume; a synthetic typed abandon gave `end` and one retirement.
- Real scripts in scratch repos: `instruct.py stop` and `outcome`, `loop_record.py event … hold-recovery`, `closeout.py retire … --keep … --abandon` each ran as the runner calls them.
- Suites: 248 tests, 0 failures, twice in parallel and once serial.
- **Gate:** `mix precommit` exit 0 at `1246276`, based on the current main.

Not verified: a live stop and resume; a live abandon (docket has no typed abandonment record yet). Reviewer note: `hold.ex` was read on its stop, resume and abandon paths, not every line.

## Merge Danger

**Door:** two-way

**Blast Radius:** contained

Nothing runs outside tests until a repo is set to drive. Two things to know once one is:

- `instruct.py` records a resume as done before it releases the stop hold and cannot replay done (reproduced; skills ticket sk-xr6.76). If the runner dies in that gap the build stays held with a diagnostic, and the hold needs releasing by hand.
- Instruction notes are read from the ticket body in the format `instruct.py` writes. Neither the script nor the runner checks who wrote a note; the runner additionally requires the pending-instructions read and docket's hold to agree.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

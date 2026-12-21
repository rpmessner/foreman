## Summary

In watch mode the runner now follows builds a coordinator runs. For each stage change the coordinator logs, it replays the records, asks its own table what it would have done, and appends a `watch` line to that build's `loop.md` through `loop_record.py runner`. A disagreement files one bug in the watched repo. `foreman tally` reports the phase W bar. The runner takes no build step here.

```text
poll (watching repo)
  for each build's loop.md
    already there at start, no watch line  -> baseline, nothing written
    appeared while watching, or has a watch line -> follow through end, also after a restart
      Replay: records as they stood -> state, input, facts
      Foreman.BuildMachine.step     -> runner_to (effects discarded)
      loop_record.py runner <ticket> watch {from, coordinator_to, runner_to, agree, facts, ...}
      agree false -> docket new (bug, discovered from the build's ticket), once

foreman tally <repo>
  loop_record.py tally output
  + followed from select to end: N of 10
  + last 5 agreed, Phase W bar: met / not met
  + agreed on inferred inputs: N of M changes
  + review timing and recovery, fallback, hold counts (acceptance 14)
```

Three things a reader should know:

- **No archive replay.** Past builds are never written to: replaying them could meet the bar from old work and file bugs for it. The bar counts only builds followed from select to end.
- **Inferred inputs are marked.** Where the records lack a fact (for example a review verdict with no check or review document), the replay takes the input from the coordinator's own destination, so that change agrees by construction. Each such line carries the fact `input inferred from coordinator destination`, and tally reports how many agreements in the last 5 followed builds rest on it. They still count toward the bar; whether they should is an open owner decision.
- **Skills only for now.** A repo with no mode key is watching, so a start with default discovery would write watch lines and file bugs in every such repo. The README gives the start command scoped to the skills checkout and warns against the default. Restricting this before discovery widens is noted on fm-0v5.12.

All table guards now have an implementation in `Foreman.BuildGuards`, used here to judge watched changes. Production effects still refuse to run, so nothing can be driven. The table, its document and `factory.pin` are unchanged.

Tickets: fm-0v5.6

## Try it

Build the release and run tally against a repo's main checkout (read-only):

```sh
export FOREMAN_SKILLS_CHECKOUT="$HOME/dev/utils/skills"
MIX_ENV=prod mix release foreman --overwrite
_build/prod/rel/foreman/bin/foreman tally "$HOME/dev/utils/skills"
```

You should see skills' own tally output followed by `followed from select to end: 0 of 10` and `Phase W bar: not met`, since nothing has been watched yet. Starting the watcher on skills is a separate step after merge and is not part of this change.

## Evidence

- **Before:** the built release answered `ERROR: Unknown command tally`; a watching repo read the pickup queue and wrote nothing.
  **After:** the built release on a scratch repo with ten fixture builds printed:

```text
runner watch: 90 agree, 0 disagree (0 with no matching row)
followed from select to end: 10 of 10
last 5 agreed: yes (5 of 5 consecutive followed builds)
Phase W bar: met
last 5 followed builds — agreed on inferred inputs: 5 of 45 changes
last 5 watched builds — reviews: 5 entries, 0 missing or repeated entry times, 0 same-second exits
last 5 watched builds — events: 0 recovery, 0 fallback, 0 hold
```

- The built release, started with discovery rooted at one scratch repo and the same stage change seeded in it and in a sibling, wrote exactly one watch line in the first and made no docket call and no write in the sibling.
- Each of the seven test seams was seen failing first, plus two for the inferred-input marker and its tally line. They cover: one line per change and none on a second read or restart; agreement at every stage from select to end; a change with no row writing `agree: false` and filing one bug; the count and its reset; review timing; and watching-only isolation.
- `mix precommit`: 94 tests, 0 failures, no warnings, on the build branch before the base merge.

Not verified: no real repo was watched and no real ticket was filed; the bug filing is checked against a stub. Facts that the records cannot give for a past change (Go, claim, capacity, labels at the time) are named in each line's facts.

## Merge Danger

**Door:** two-way

**Blast Radius:** records

Merging changes nothing that runs. Once the watcher is started on skills it appends lines to `loop.md` files there and can file bug tickets; replays with missing facts could produce false disagreements, each one a ticket.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

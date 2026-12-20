## Summary

The runner now has its processes around the generated build machine. On start it rebuilds every build from the records, each tracked repo is watching, driving or paused, and that is read again before every claimed step. It does not launch agents or run any build effect yet: the production effect interpreter refuses every effect, so a release started today only reads.

```text
Foreman.Runner (supervisor)
├── Poller                    # startup, every 60 s, and each stdin line -> one read; the line is never evidence
│     ready-repos.py + docket repo status   # tracked = found under the discovery root and added to docket
└── per repo: Foreman.Runner.Repo
      ├── Reader              # Foreman.RepoMachine: watching | driving | paused
      │     facts: x-house.runner in .factory/imports/house.yaml (missing = watch),
      │            docket coordinator --json (parked, live repo coordinator)
      └── per build: Foreman.Runner.Build     # steps Foreman.BuildMachine
            rebuilt from loop.md stage log, report and review documents, docket and Herdr answers
            records that disagree -> HOLD rebuild (in memory, nothing guessed)
```

A claimed step, in order:

```text
poll says the repo is driving and the build has an event
  read owner holds again                    # held -> no step
  read mode, park and coordinator again     # not clear -> no step
  go_ready only: read Go, pickup and slot again, and compare the live factory digest
  check loop.md is byte-identical to what was read
  BuildMachine.step -> effects handed to the interpreter by name
    effect not implemented -> build held locally, row never replayed
```

- **Digest stop (decision 34):** when the live `factory/factory.yaml` differs from the compiled digest, the runner prints one line, lets in-flight builds continue on the compiled machine and selects nothing new until restarted with a matching pin.
- **Guards:** `clear` and `go_unclaimed_slot_free_and_digest_matches` are implemented in `Foreman.BuildGuards`; the generator now emits guard functions that delegate there. All other guards still raise. The table's rows, states, events and order are unchanged.
- **Lines (decision 16):** `HH:MM:SS <repo> <ticket> <from> → <to> (<reason>)`, `… HOLD <cause>: <reason>`, `… AGENT <worker> <address>`.
- **Commands:** every external command goes through `Foreman.Command.run/2`. Docket's ready, hold, capacity and pull queries are declared may-act, because they can retire expired holds as upkeep.

Tickets: fm-0v5.5

## Try it

```sh
export FOREMAN_SKILLS_CHECKOUT=/path/to/skills
export HOUSE_GUARD_CHECK_FILE=/path/to/check-file.py
mix precommit
```

Expect `81 tests, 0 failures`. To see the release read without touching real repos, point `FOREMAN_DISCOVERY_ROOT` at an empty scratch folder and start it as the README shows; it prints `foreman 0.1.0 started`, and a line sent with `hc send` causes one more read.

## Evidence

- **Before:** the release only printed its start line; no process read any record.
  **After:** `mix precommit` at `cc431f5`: `81 tests, 0 failures`, no warnings; also passes with `--max-cases 4` and `--max-cases 1`. Re-run by the coordinator: `81 tests, 0 failures` for both `mix precommit` and `--max-cases 1`, and regenerating from the pin left the checkout clean.
- Restart (acceptance 5): two starts in drive mode against the same scratch records put one build at review and one at merge-approval, ran no effect, and left both `loop.md` files byte-identical.
- Rebuild hold: a live reviewer plus a verdict for the same head holds only that build with cause `rebuild`.
- Fresh read: a mode change between the poll and the step means no step and no effect (the design pack's mutant fails the test).
- Park and unpark (acceptance 8), the mode key (acceptance 10) and a live repo coordinator (acceptance 19) each take effect within one poll, with a second scratch repo unaffected.
- Digest stop (acceptance 9): one notice, the in-flight build reaches `done` with stub effects, the ready build stays `waiting`.
- Built release in a scratch Herdr terminal with an empty scratch registry: `foreman 0.1.0 started`, and the registry stub's call count rose from 1 to 2 after one `hc send` line. The terminal was removed.
- Each test was seen red first; the red messages are in the build report.

## Merge Danger

**Door:** two-way

Nothing is deployed and no repo is set to `drive`; reverting removes the runner processes.

**Blast Radius:** release

- The release now needs `FOREMAN_SKILLS_CHECKOUT` and `HOUSE_GUARD_CHECK_FILE` to boot, and once started it polls every docket repo under the discovery root (default `$HOME/dev`) every 60 seconds with read commands. It was not started against the real tracked repos in this build.
- The suite takes about a minute, because each stub command passes the real house hooks.

Not verified or not built here:

- Real effects for every row, and all guards but the two above (fm-0v5.7 to fm-0v5.10).
- Durable holds: a hold made by the runner is in memory and on the terminal only until fm-0v5.9.
- Herdr's `hc events` subscription from decision 9: waits use the poll and stdin lines only.
- A repo registered with docket but outside the discovery root is not found.
- Watch lines in the records (fm-0v5.6).

🤖 Generated with [Claude Code](https://claude.com/claude-code)

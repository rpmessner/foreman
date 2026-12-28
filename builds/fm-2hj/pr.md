## Summary

Second slice of the new runner (fm-2hj): foreman speaks docket's connection format and remembers its runs across a restart. It starts no agent, opens no terminal and merges nothing: effects come back as data for a later slice to carry out. The old runner is untouched.

```text
Foreman.Connect.step(state, line from docket | local request, context)
  -> {new state, lines to send, effects}
     check the line against docket's schema (vendored from docket PR 656)
     look up the run, step its life table, name what to do
       start    -> ack, {:start, offer}      (or decline with stopped/failed)
       answer   -> ack, {:answer, frame}     (applied once, even if redelivered)
       stop     -> ack, {:stop, frame}
       refusal  -> stop repeating the frame, record the code on the run
     {:persist, record} comes first; the caller saves before sending

Foreman.Runs.open(folder) / put(folder, record)
  one file per run, written to a temp file, synced, renamed
  an unreadable file is reported by name and skipped
```

Rules held in the table (`lib/foreman/connect/run_life.ex`):

- `done` is refused unless the run is at a factory exit with no unmerged commits and no open pull request.
- An agent may ask `question` or `pictures` and finish only with `done`. Only foreman asks `merge` or sends `merged`, `stopped` or `failed`.
- A stage the factory does not allow next is refused, and the allowed ones are named.

## Evidence

- **Before:** foreman has no code for docket's connection.
  **After:** `mix test test/foreman/connect_test.exs test/foreman/connect_conversations_test.exs test/foreman/runs_test.exs`: 24 tests, 0 failures, each seen failing first. The three conversations docket recorded are replayed line by line, including a lost acknowledgement across a restart of the real store.
- `mix precommit` passed on `e819427`, first run.
- The vendored schema and conversations are byte-identical to docket commit `bae8a014` (`cmp`), and the installed docket's `docket connect --schema` prints the same schema.
- Nothing to try: no command or screen changes in this slice.
- Not verified: a live `docket connect`, starting an agent, power loss, two writers on one store.
- Known next step: docket's next schema (docket-583) moves the connection to version 2 and lets foreman refuse a line. This slice is on version 1 and logs a bad line without answering it.

## Merge Danger

**Door:** two-way

New, separate modules, tests and two vendored files. Nothing calls them yet. Reverting removes them.

**Blast Radius:** none

No existing module, command or dependency changes.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

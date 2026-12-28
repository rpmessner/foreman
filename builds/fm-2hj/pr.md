## Summary

Third slice of the new runner (fm-2hj): the process that holds the connection to docket. Nothing starts it yet, so foreman still starts no agent and merges nothing. The old runner is untouched.

```text
Foreman.Connect.Session (not started by anything yet)
  open the runs folder, start the child: docket connect
  send hello, wait for docket's hello, then replay what was never acknowledged
  for each line from docket
    Foreman.Connect.step
    save every changed run          (a failed save sends nothing, acknowledges nothing)
    adopt the new state, write the lines, hand the other effects to the handler
  child exits -> runs untouched, start it again after a growing delay (250 ms to 30 s)
  unacknowledged frame -> repeated every 5 s until docket acknowledges or refuses it
  a start is accepted only if the handler says so; otherwise declined with failed
```

Two fixes to slice 2's code from its review:

- A local request that reuses an id still in the outbox is refused instead of queued twice.
- A `merged` finish is refused unless the last answer was `approved` or `merged` for that same commit.

## Evidence

- **Before:** nothing in foreman can hold docket's connection.
  **After:** `mix test` on the five connection test files: 43 tests, 0 failures, each new test seen failing first. Docket's three recorded conversations run end to end through the session with the store reopened between connections. No test waits on real time.
- Moving the write ahead of the save made the "failed save sends nothing" test fail, and restoring the order made it pass.
- The real child-program transport is exercised against `head -n 1`.
- `mix precommit` passed on `84e9ae1` when run with `--max-cases 1`. The first parallel run had one failure in an existing slice 1 test that shares Mix's build lock with another test; that flake is older than this change.
- Nothing to try: no command or screen changes, and nothing starts the session.
- Not verified: a live `docket connect`, starting an agent, a merge, power loss, two writers on one runs folder, a child that never reads its input.
- Still on connection version 1. Docket's merged version 2 (with foreman's refusals) is the next slice and must land before foreman connects to a real docket.

## Merge Danger

**Door:** two-way

New modules and tests, plus two small guards in code that nothing calls yet. Reverting removes them.

**Blast Radius:** none

Not in the supervisor, the release commands or any mix task.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

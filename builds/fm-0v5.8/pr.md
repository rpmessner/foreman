## Summary

First part of build questions: in a repo set to drive, a build's question now reaches the runner and starts a fresh answerer. Relaying an answer back to the build is not in this change; it waits on two skills tickets. Nothing is switched on: no repo is set to drive.

```text
build sends "[<ticket> question] <text or question.md path>" to the runner terminal
  Poller        passes the line through (other lines still only wake)
  Question      matches the ticket to one tracked repo, validates text or file form
  Repo reader   repo must be driving; fresh read before the claim
  Build         designing | building | correcting -> asked, return_to = the state it came from
  Drive         launch.py worker answerer <ticket> --packet … (question, brief, ticket, spec paths)

answerer's turn ends with a result
  -> HOLD: "skills validate_result.py answerer contract is unavailable; no answer relayed"

a question the runner cannot act on
  -> one line "QUESTION ignored: <reason>", no step, nothing written
```

- A restart rebuilds `asked` from the answerer's recorded start and starts no second answerer.
- The file form reads only `<recorded worktree>/builds/<ticket>/question.md`; inline text that starts with `/` is not read as a file.
- `lib/foreman/runner.ex` was added to the build's scope by the coordinator so the poller can carry the line (spec decision 9).

Not built here, by design: rows 15 and 16 (relay a cited answer; relay the owner's answer). They need an answerer result format with a validator (skills sk-xr6.45) and a durable record that a relay was sent (skills sk-xr6.47). The ticket stays open for them.

Tickets: fm-0v5.8

## Evidence

Nothing to try by hand yet: every run used a scratch repo and stub scripts, and no real question was filed or answered.

- **Before:** the runner discarded every input line, and a build in `building` that asked a question stayed in `building` (three tests red: wanted `asked`, got `building`, `correcting` or `designing`).
  **After:** the production release, in a scratch repo against stub scripts, with two bad inputs followed by two valid questions:

```text
runner  missing-1  QUESTION ignored: no tracked repo records this ticket
scratch settled-1  QUESTION ignored: question file does not match the recorded worktree
scratch settled-1  AGENT answerer t200
scratch owner-1    AGENT answerer t201
scratch settled-1  HOLD missing-rule: skills validate_result.py answerer contract is unavailable; no answer relayed
scratch owner-1    HOLD missing-rule: skills validate_result.py answerer contract is unavailable; no answer relayed
```

  The stub call log shows one answerer launch and one agent record per valid question and no send to a build.

- Ignored questions, each a runner test seen red first (no line printed) then green with one line and no launch: no repo or two repos record the ticket; oversize, invalid ticket, empty text, mismatched file path; repo watching, parked or with a live coordinator; ticket already has an open docket question; build in a state that cannot ask, including already `asked`.
- Restart with a build in `asked`: one launch in the stub log, later reads look up the same terminal.
- Mode, park and coordinator are read again before the claim; a change in between means no answerer starts.
- 158 tests pass twice in parallel and once serially; `mix precommit` passed at `398f381`.

Not verified: either relay outcome, validation of an answerer's result, a reopened question, exactly-once relay across a restart, and anything on a real build. Those are the rest of this ticket and the live rollout (fm-0v5.11).

## Merge Danger

**Door:** two-way

**Blast Radius:** none today

No repo is set to drive, so the question path does not run outside tests. The one change that reaches watch mode is that the poller now inspects each input line for the question prefix before waking; lines without it behave as before. The watcher on skills picks this up only after the release is rebuilt and restarted.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

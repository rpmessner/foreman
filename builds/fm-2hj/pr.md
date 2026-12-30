## Summary

Foreman now notices an agent that finished its turn and sits idle with its terminal still open. Before, it only noticed a terminal that ended, so a quiet agent left a run stuck with nobody told. Owner instruction 7fd1d46c6a7f.

```text
every liveness sweep (5 s after the last one ends), for the run's active worker only:
  Herdr reports native `done`, same turn and timestamp, for 30 s
  and the run is not waiting on the owner, a lead question, a child, a foreman step or an undelivered notice
    1st time -> reminder typed into that agent's terminal
    2nd time -> the same reminder again
    3rd time -> a child:  its direct lead is told, and may now `abort` (only then)
                the lead: one owner question, "Foreman is waiting on <ticket>"
  an accepted stage, ask, ask-lead or answer-child from that agent clears the count
```

- The count and the message are saved with the run before sending; a restart never repeats a reminder or the owner question, and starts a fresh 30 second watch.
- Reminder: "You finished your turn without handing off this run. Continue the work, or use the appropriate Foreman command from your start prompt: stage, ask, done, ask-lead, answer-child, or abort."
- Herdr 0.1.23 cannot send "only if still done", so foreman rechecks the exact status, turn and timestamp just before sending. A reminder can still reach an agent that started a new turn in that instant; it only says continue or hand off.

Tickets: fm-2hj

## Evidence

- **Before:** with a live terminal reporting `done` on every lookup, foreman looked again and sent nothing (five of the six new session cases fail on `origin/main`).
  **After:** `mix precommit` at the head: 265 tests, 0 failures (run by the coordinator).
- Tests cover: sustained and brief `done`, working at the pre-send recheck, repeats and the progress reset, each not-quiet case (owner, lead question, child, child launch, pending notice, checks, merge, records, install), direct-lead-only escalation, no abort before escalation, a restart during a send, the owner question replayed under the same id, and the owner's answer reaching the lead.
- The builder ran the built release in scratch Herdr terminals with stand-in `docket` and `gh`: a stand-in agent reporting `done` got exactly two reminders, then one question was recorded for the scratch run; after a reconnect on the same saved run there was still one question and two reminders.
- Nothing can be tried by hand: foreman stays off. Not verified: live docket or GitHub, a real model, the Herdr delivery race.

## Merge Danger

**Door:** two-way

**Blast Radius:** foreman

Foreman types a reminder into a run's own agent terminal. It never types into a terminal it did not start for that run.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

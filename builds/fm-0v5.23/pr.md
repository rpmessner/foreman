## Summary

The runner reads the history of stop and resume instructions from skills' `instruct.py status <ticket> --json` instead of parsing the ticket's notes with its own copy of the note format.

```diff
 owner stop / resume checks (Hold)
-  RepoFacts.instruction_notes(ticket record)       # regex over the ticket body
+  RepoFacts.instruction_notes(opts, repo, ticket)  # instruct.py status <ticket> --json, every row checked

 facts handed to the guard (unchanged shape)
-  first = index of the creating note, last = index of the latest note (counted by the regex)
+  first = created_order, last = order (skills PR 345)

 guard (unchanged)
   resume.first > stop.last, stop done, same terminal and round, no newer stop, docket hold on that stop

 unreadable or malformed history
   no resume (as an unreadable ticket body before)
```

## Evidence

Nothing for a person to try: drive is not enabled anywhere.

- **Before:** on the old code both new tests failed: a valid history from the command with notes the old parser cannot read stayed held, and a malformed history with readable notes resumed.
  **After:** 22 stop, resume and instruction tests, 0 failures, warnings as errors; `mix precommit` passes at publish.
- Malformed answers never resume: 13 cases (command fails, not a list, no `created_order`, `created_order` after `order`, negative or repeated indices, repeated id, unknown kind or status, malformed id, stop without a round, resume created before its stop completed).
- Real skills script: where a test gives no canned history, the stub runs the real `instruct.py status` over the stubbed ticket, so the existing stop, resume, refusal and replay tests go through skills' note reader.
- No copy of the note format remains in `lib/`.
- Not verified: a live Herdr stop and resume; the serial suite.

## Merge Danger

**Door:** two-way

**Blast Radius:** contained

Only the owner stop and resume path of the runner, which no repo runs yet. Needs a skills checkout at or after skills PR 345.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

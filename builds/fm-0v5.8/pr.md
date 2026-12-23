## Summary

A build's question is now answered without anyone retyping: the runner relays the answerer's validated answer, or the owner's answer to the question the answerer filed, to that build's terminal once, and the build carries on.

```text
asked
  answerer result at builds/<ticket>/evidence/runner-answerer-<round>-result.md
    validate_result.py answerer <path>        # bytes unchanged before and after
    record result receipt (outcome + SHA-256) # stays in asked
  answered ............ text = answer + citation
  owner ............... wait on that exact docket question; text = owner's answer
  relay_answer
    hold, owner stop, pending instruction?  -> no send
    terminal still the one pinned at ask?   -> else no send
    append relay_attempt, read it back
    hc send --json <pinned terminal> "[Answer to <ticket> question answerer-<n>] {json}"
    append relay_delivered
  -> building | correcting | designing (the state it asked from)

restart with relay_attempt and no relay_delivered -> held (result unknown), never resent
```

No table, pin, model or ticket changes.

## Evidence

Nothing to try by hand: no repo is in drive mode, so no build's question reaches the runner yet.

- **Before:** an answerer result: build held, `skills validate_result.py answerer contract is unavailable; no answer relayed`.
  **After:** one `hc send`, both receipts, build back in `building`, `correcting` or `designing`; no second send after a restart.
- Built release in a scratch repo, real validator and loop recorder, stub docket and Herdr:

```text
- Runner: {"kind": "relay_attempt", "relay_id": "answerer-1", "terminal": "t9"}
hc send --json t9 [Answer to demo-1 question answerer-1] {"answer":"Use the existing parser.","citation":"brief.md#parser"}
- Runner: {"kind": "relay_delivered", "relay_id": "answerer-1", "terminal": "t9"}
```

  The owner run sent nothing until the docket question was answered, then sent once.
- No send for: a result changed after validation, invalid JSON, a wrong round or file name, a changed or replaced terminal, another question's answer, a wrong ticket, kind or author, a hold, an owner stop or a pending instruction.
- `mix precommit` exit 0 at `04b2a7b` on the tree merged with main; 287 tests, 0 failures in two parallel runs and one serial run.
- Not verified: a real answerer model or a relay into a live build. Delivered means submitted to the terminal, not read.

## Merge Danger

**Door:** two-way

Revert to return to holding on every answerer result. Relay records already written to a loop record would then be rejected as unknown Runner lines; none exist outside scratch repos.

**Blast Radius:** small

Runner question path only. No repo runs in drive mode yet. A build that asked before this change has no pinned terminal and is refused rather than guessed.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

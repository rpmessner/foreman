## Summary

A child worker in a foreman run can now ask its lead agent a small question and get the answer in its own terminal, with nothing sent to docket. The start prompts also say that only one agent edits the worktree at a time.

```mermaid
sequenceDiagram
    participant Child
    participant Foreman
    participant Lead
    Child->>Foreman: foreman ask-lead '<question>'
    Foreman->>Lead: notice with the question and its ID
    Lead->>Foreman: foreman answer-child <id> '<answer>'
    Foreman->>Child: notice with the answer
```

- One open question per child. Asking does not block `stage`, `ask` or `done`.
- Finishing the child stage closes its unanswered question; a late answer is refused.
- Each message is saved with the run before it is sent, so a restart loses none and repeats none.
- One writer: the lead's prompt says to stop editing before it enters a child stage, the `stage` command that starts a child repeats it, and the child's result says the lead may edit again. This is an instruction, not a file guard.

Tickets: fm-2hj

## Evidence

- **Before:** the new tests failed (`ask-lead` unknown; prompt and handoff wording absent).
  **After:** `mix precommit` at the head: 208 tests, 0 failures (run by the coordinator).
- The tests kill and restart the session with each send in flight and again after delivery, and cover nested children, wrong terminals and IDs, and `stage`, an owner `ask` and `done` while a lead question is open.
- The builder ran the built release in scratch Herdr terminals with a stand-in docket: a question reached the lead, a wrong ID was refused, the answer reached the child, and the stand-in docket saw only the offer acknowledgement and first progress frame.
- Nothing can be tried by hand yet: foreman stays off until the next trial. Not verified: a live agent obeying the editing rule, or a real docket connection.
- Known gap: a crash during the `hc send` itself can repeat one notice as a labelled reminder. This was already so.

## Merge Danger

**Door:** two-way

**Blast Radius:** foreman

Foreman is not running for everyday use. The matching sentences for the factory's worker files are in `builds/fm-2hj/report-r13.md` and go into skills in a later pull request.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

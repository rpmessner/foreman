# fm-2hj round 13: child questions and the editing handoff

Commit `500c612` on `feat/fm-2hj-r13-lead`. Not pushed.

From the child terminal, run `foreman ask-lead 'Where should I publish the pictures?'`. From its immediate lead's terminal, run `foreman answer-child <question-id> 'Use the pr-assets branch.'` with the ID in the notice. Use the full release path if the start prompt gives one. Neither command sends anything to Docket. Asking does not block `stage`, `ask` or `done`.

One unanswered question per child. Nested children can each have one. Finishing the child stage closes its unanswered question and discards unsent lead messages for that stage. A late answer is refused. Foreman saves each message before sending it. A restart after confirmed delivery does not send it again. If Foreman dies during `hc send`, Herdr cannot tell Foreman whether it typed the message, so Foreman retries as a reminder with the same notice ID, as it does for other notices.

The lead's prompt says to stop editing before entering a child stage, including waiting without editing after handing off for a merge check. A `stage` command that starts a child repeats the rule; the child's result tells the lead it may edit again. This is an instruction, not a filesystem guard. Foreman's Herdr liveness check knows which terminals are alive, not which process wrote a file. A Git status or HEAD snapshot would add subprocesses and worktree scans without attributing changes. Reliable enforcement would require per-worker write isolation or process-attributed filesystem monitoring; neither is a small addition to the existing checks.

## Factory wording to carry over

- Lead worker: “Once you start a child stage, do not edit the shared worktree until Foreman delivers the child's result. Answer routine questions with `foreman answer-child <question-id> '<answer>'`. Only send a question to the owner when the owner has a real choice to make. While your child is active, ask it to send that question with `foreman ask question`.”
- Child worker: “Use `foreman ask-lead '<question>'` for questions about files, publishing, and who edits what. You can continue working or wait for the reply. Edit only while your stage is active; if you start a child, stop editing until Foreman delivers its result.”

## Verification

- Before the change, the CLI test failed because `ask-lead` was unknown. The prompt and handoff tests also failed before their wording changes. On the final code, `ERL_FLAGS='+S 4:4' nice -n 19 mise exec -- mix precommit`: 208 tests, 0 failures. The tests kill and restart the session with each send in flight and again after delivery. They cover nested routing, wrong terminals and IDs, one open question per child, and `stage`, owner `ask` and `done` with a lead question open.
- In scratch Herdr terminals, the built release delivered a child question, refused a wrong ID, delivered the correct answer, and returned the child's result with permission to edit. The stand-in Docket log contained only the offer acknowledgement and first progress frame. The release used a separate lock and socket namespace, a throwaway repo, and shells in place of agents. Scratch terminals and repos were removed. This smoke test preceded the final internal ID-generation move and prompt wording tweak; the final suite covers both.
- Not tested: a live Pi or Claude agent obeying the editing rule, a release-process restart in Herdr, or any real Docket connection. No factory files or real runs were touched.

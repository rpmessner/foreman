# Review: fm-2hj slice 8 — child runs, and answers reaching the agent

Reviewed `18bc704` on `feat/fm-2hj-child-runs` against `origin/main` (`aa8db72`) by the coordinator (t109g). Read every changed file under `lib/`; ran `mix test test/foreman/connect_runner_test.exs test/foreman/connect_test.exs` (49 tests, 0 failures). The full checks run once, just before the merge.

## Standards
No critical or important findings.
- The child's life is its own table (`ChildLife`: pending, launching, active, retiring, returned) with its matrix and diagram fixtures; the run's table gains two guarded `finish` rows. Git and `hc` stay behind `RunnerCommands`. No script was added.
- Minor: when a child calls `foreman done` while its own question is still open, the refusal says it "has not reached an exit of its child stage". It is refused correctly; the sentence names the wrong reason.

## Spec
No critical or important findings.
- Matches the brief. A stage owned by another worker pushes a child onto the run's saved stack, the first stage included. Only the agent on top may act (`authorize`). A child's `done` is turned into a handed-back result and never reaches docket. The parent cannot route through a foreign stage to something inside it (`scoped_next` treats it as one stage). Docket still sees one run and one stage path.
- Answers: the asking terminal is saved with the ask, and the notice is saved in the same write that acknowledges docket. Merge answers go to no agent.
- Minor: an agent with an undelivered notice is refused every command with "Wait for Foreman to deliver your pending notice." until delivery succeeds; a Herdr outage therefore pauses the run, which is the safe side.

## Risk
Touches saved run records and live terminals.
- Saved data: runs started by this code carry `execution` (stack, the offer's text, notices). `Runs` checks the stack against the recorded terminals on load. Records without `execution` behave as before.
- Double start: the child's name is derived from the worktree and the frame id and saved as `pending`, then `launching`, before `hc run`. A restart in `launching` adopts the single live terminal with that label, name and folder, or fails the run. Covered by tests.
- Duplicate notice: Herdr cannot confirm delivery across a crash, so a crash between the send and the save can type the notice twice. The second copy is labelled "Reminder of the same notice" with the same ID, and both the notice and the start prompt say to act once per ID. This rests on the agent honouring it. Accepted for now; a duplicate cannot become an approval, because merge answers never go to an agent.
- Important to carry forward, not a defect of this slice: nothing notices an agent terminal that dies or is closed by hand. The run would wait for ever with its slot held. The slice that switches foreman on needs a decision on this.
- Not proven: a real model as parent or child, `hc send` from a foreman that is not itself inside a Herdr terminal, power loss, an interrupted Herdr daemon.

Findings: Standards 0 critical, 0 important, 1 minor. Spec 0 critical, 0 important, 1 minor. Risk: no blocking finding; one item carried to the switch-on slice.

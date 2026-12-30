# Brief: fm-2hj round 17 — no switch for the docket-uba.11 behaviour, and a corrected finish after a refusal

Read `~/dev/utils/skills/skills/dispatch/builder.md` first: it is your rule page. Then read, in `tickets/fm-2hj.md` in the main checkout, owner instruction dd0da79179ac (parts 1 and 2 are this build) and `builds/fm-2hj/report-r15.md` and `report-r16.md` (the two rounds you are changing).

## This build
- Ticket: fm-2hj
- Coordinator: Herdr terminal t109g
- Worktree: /home/rpmessner/dev/utils/foreman-worktrees/fm-2hj-r17-finish on feat/fm-2hj-r17-finish (cut from origin/main, which holds rounds 12 to 16)
- Main checkout (ticket repo): /home/rpmessner/dev/utils/foreman
- Report: /home/rpmessner/dev/utils/foreman/builds/fm-2hj/report-r17.md

## Goal
1. Remove the `docket_uba_11` setting. Its on behaviour is the only behaviour: foreman always sends `checks`, runs the records round and sends `after_merge`. Docket with docket-uba.11 is merged and installed; the owner rejected finished work sitting behind a switch. A settings file that still has the key is refused or ignored by whatever rule the other unknown keys follow; say which in the report. Delete the code paths, tests and README words that exist only for the off case.
2. A corrected finish. Today, when docket refuses a `finish` with `not_allowed` because `after_merge` misses a step docket knows, foreman shows the refusal and stops; its first finish has already marked the run finished locally and dropped the saved work approval (your predecessor's note in report-r16: a fix must keep the verified work pull request and approval pin, the install result, and the ability to send a new finish id, without running a completed install again). Required:
   - The run is not finished locally until docket acknowledges the finish. A refused finish leaves the run open with everything needed to finish again.
   - On that refusal foreman runs each missing command docket names, in the project checkout, by the same rules as the install step (checkout already at the merged commit or fast-forwarded, 30 minute limit, never forced, nothing stopped or signalled by foreman), then sends a new `finish` with a new frame id, the same approved head in `commit`, and `after_merge` holding every command it has now run and verified: the earlier ones plus the missing ones. A command that already succeeded in this run is never run again.
   - If a missing command fails, times out, or foreman died while it ran (result unknown), foreman does not retry it by itself. It tells the owner once, in plain words, through the run's own question route (an owner question on the board naming the command, what happened and the end of its output), and finishes the run `failed` with that reason. Not a loop: one refusal round per finish is corrected; if docket refuses the corrected finish again for further commands, correct once more only if the newly named commands were not named before, otherwise report to the owner as above.
   - All of it survives a foreman restart at every step, replaying the same frame ids, and never sends two different finishes for one run that docket could both accept.
   - Foreman replays docket's recorded conversation lines 96 to 102 of `priv/docket_connect/connect.conversations` in full, including the corrected finish `f-16`; replace the test that asserts it cannot.

   The refusal message format is being agreed with the docket coordinator now. Today docket sends `Required after-merge commands not reported: {"task install"}.` (a Rust debug print of a set of strings). Put the reading of that message in one small function with its own tests, and expect me to send you the final agreed form (likely one JSON string per command) while you work. Never run anything that is not an exact command string taken from that message.

## Limits
- Keep the six docket messages. No docket command except `docket connect`. No script may be added to the repo.
- Do not change the lead-question commands, the saved-run commands, the checks or the records rules beyond what the two goals need. One-writer stays an instruction; add no guard.
- Never run `foreman run` against the real `docket connect`, and never run a real project's install. If you run the release, use stand-in `docket` and `gh` first on `PATH`, a separate lock and runs folder, scratch Herdr terminals labelled `scratch=1` and throwaway repos; remove them afterwards.
- Fetch deps in your own worktree (`mise exec -- mix deps.get`). `mix precommit` is the done gate. Do not push.

## Done when
- No occurrence of `docket_uba_11` remains in the repo outside build records.
- Tests that fail before your change for each bullet of goal 2, in real temporary git repos where the install tests already use them, including: a refused finish then the missing command run once then an acknowledged corrected finish; a missing command that fails; a restart between the refusal and the corrected finish, and mid-command; an already-run install not run again.
- The report says what was tested, what was not, each choice this brief left to you, and exactly what the owner sees when a step cannot be completed. Send the report path to the coordinator with `hc send t109g`.

# fm-2hj round 12 report

Commit `d8a2c08` on `feat/fm-2hj-r12-answers`. Nothing pushed.

## Behavior and choices

- A set-aside question returns the run to `working`. Foreman tells the asking worker what the owner said and to continue with its recommendation or use `foreman abort '<reason>'`. Only the active worker can abort a working run. It ends the whole run with the existing `stopped` finish and saves the reason. `abort` avoids replacing the release's built-in `stop` command.
- A send-back must match the merge ask and its pinned head. It drops the merge intent and any saved approval without checking or merging the pull request. Foreman follows the sole blueprint route other than `end` or a self-loop. If there is no single route, it tells the root instead of guessing. The root gets a notice if it owns the retry stage. If a child owns the stage, the comments and reason go into its persisted launch prompt. The run must reach a merge exit again; Foreman refuses the last sent-back head and makes a new ask at the new head.
- Foreman saves the answer, closes the ask (even if the ask's own ACK was lost), and saves the notice or child launch before acknowledging the answer. A replay gets only an ACK. Herdr does not have an idempotency key for `hc send`: a crash during the send itself can repeat the same notice as a labeled reminder. It does not create a second answer or repeat a completed delivery on replay.

## Verification

- Red on the original production code: `mix test test/foreman/{connect_runner,agent_cli}_test.exs` had five expected failures. The question notice lacked instructions, the local stop command did not exist, and send-backs gave the root a generic error instead of restarting the build or passing on the reason.
- Green: `mix precommit`, 206 tests, 0 failures. The session tests crash the runner after the answer is saved and before any agent delivery, reconnect and replay, then restart again after delivery. They cover a child continuing through `stage`, a later ask and `done`, ending the run with `abort`, retrying as a root or child worker, a missing route, a wrong pin, a fresh ask at the new head, and refusal to merge on a send-back or a late approval of the old ask.
- `MIX_ENV=prod mix release foreman --overwrite` built the release. A scratch Herdr terminal ran the built `foreman abort` without a reason: exit 1, `Use foreman abort followed by one reason.` The test used an inert `docket` on `PATH`, a separate lock and namespace, and a throwaway checkout. I removed that terminal and checkout. The release smoke checked command dispatch only. No real `foreman run`, Docket, GitHub write or owner trial was run.

## When docket-uba.10 merges

Re-copy Docket's `crates/docket-cli/tests/fixtures/connect.conversations` byte-for-byte into `priv/docket_connect/connect.conversations` and update `priv/docket_connect/PROVENANCE.md` for the new source. Wire version and schema stay unchanged; no schema re-copy is needed if the upstream bytes are unchanged. The draft inserts conversations before existing sections, so update the line-indexed replay tests in `test/foreman/connect_conversations_test.exs` and check the `recorded(...)` references in `test/foreman/connect_session_test.exs`. This branch leaves `priv/docket_connect/*` untouched; the new session tests use the agreed answer frames.

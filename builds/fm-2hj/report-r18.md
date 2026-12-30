# fm-2hj round 18: remove the legacy refusal reader

Commit `ae32463` on `feat/fm-2hj-r18-cleanup`. Not pushed.

- Foreman now reads missing commands only from trailing `missing: <JSON string>` lines. Removed the Rust debug-set reader and its tests; the runner test now uses Docket’s current refusal format.
- Copied Docket’s recorded conversations and updated the replay indexes. The tests replay both omitted and incomplete `after_merge` reports, their refusals, and the corrected finish and ACK.
- Fetched deps with `mise exec -- mix deps.get`. Ran `ERL_FLAGS='+S 4:4' nice -n 19 mise exec -- mix precommit`: 257 tests, 0 failures. The first run caught two stale Session replay indexes; updating those indexes fixed both failures without a runtime change.
- `cmp` verified both fixture files byte for byte against Docket `c7df535515139a895a89c61644eb248913da18e5`. `git diff --check` passed, and the legacy form is absent from `lib/` and `test/`.

To replay the conversations locally, run `mise exec -- mix test test/foreman/connect_conversations_test.exs test/foreman/connect_session_test.exs` in the worktree. No live `docket connect` run.

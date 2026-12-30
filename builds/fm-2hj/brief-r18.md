# Brief: fm-2hj round 18 — drop the old refusal reader and re-copy docket's recorded conversations

Read `~/dev/utils/skills/skills/dispatch/builder.md` first: it is your rule page. This is a small clean-up round after `builds/fm-2hj/report-r17.md`.

## This build
- Ticket: fm-2hj
- Coordinator: Herdr terminal t109g
- Worktree: /home/rpmessner/dev/utils/foreman-worktrees/fm-2hj-r18-cleanup on feat/fm-2hj-r18-cleanup (cut from origin/main)
- Main checkout (ticket repo): /home/rpmessner/dev/utils/foreman
- Report: /home/rpmessner/dev/utils/foreman/builds/fm-2hj/report-r18.md

## Facts
Docket with docket-uba.12 is merged and installed (docket origin/main `c7df535515139a895a89c61644eb248913da18e5`). Docket now refuses a finish that misses an after-merge step, an absent or empty `after_merge` included, with code `not_allowed` and a message ending in one `missing: <JSON string>` line per command. The schema is unchanged from foreman's copy. The recorded conversations changed from line 98 on.

## Goal
1. Delete the legacy reader in `Foreman.Connect.MissingCommands` (the Rust debug-set form) and its tests. Only the trailing `missing: ` lines are read.
2. Re-copy `crates/docket-cli/tests/fixtures/connect.conversations` from `~/dev/utils/docket` at `origin/main` byte for byte into `priv/docket_connect/connect.conversations` (`git -C ~/dev/utils/docket show origin/main:<path>`), confirm the schema copy still equals docket's, and update `priv/docket_connect/PROVENANCE.md` to that commit.
3. Foreman replays every recorded conversation, the new or changed ones included (a refused finish with `missing:` lines and its corrected finish; a refused finish with an empty or absent `after_merge`). Update the line-indexed replay tests. If a conversation does not replay, tell the coordinator which before changing foreman's behaviour to fit it.

## Limits
- Nothing else changes. No script may be added to the repo.
- Never run `foreman run` against the real `docket connect`.
- Fetch deps in your own worktree (`mise exec -- mix deps.get`). `mix precommit` is the done gate. Do not push.

## Done when
- `mix precommit` passes, both files under `priv/docket_connect/` equal docket's at that commit, and no legacy form remains in `lib/` or `test/`.
- The report is short: what changed, what was run. Send its path to the coordinator with `hc send t109g`.

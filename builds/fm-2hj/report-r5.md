# fm-2hj, slice 5: wire v2 and delivery refusals

Commit `ebf8452` on `feat/fm-2hj-wire-v2`. Not pushed. The session is still opt-in; no handler, supervisor, command, agent launch, or merge path was added.

## Choices

- Use the pinned docket PR 658 schema and conversations at `2efa72828a76411028ecc1288cda4533bf172933`. The Rust source is a reference, not a third vendored file.
- Use `schema` for decoded JSON that fails validation, even if it has no string ID. Use the top-level string ID when present, otherwise use the session's 1-based line number. Only one locator is set; the unused field is `null`. Do not salvage IDs from invalid JSON, invalid UTF-8, or over-long input: these are `unparseable`. A pure caller that supplies neither an ID nor a line number gets only the local problem.
- Enable ordinary wire refusals after a valid peer v2 hello. Before hello, report locally only. Read a recognizable hello's unsigned 32-bit version before validating the rest of its payload, since a newer version can use a different shape. An unsupported v2-or-newer hello gets a locator-free refusal before close; v1 gets only the local problem and close. Reconnect resets peer knowledge and line count. Run files and outboxes are unchanged by a refusal.
- Refuse decoding and schema failures before run handling. Existing handling of valid but stale frames, and of Docket's own refusals, is unchanged. A refused answer does not enter the handled-ID set, so a readable replay with the same ID can apply once.

## Verified

- `cmp` matched both vendored files against `/var/tmp/ofs/docket-wire-2efa7282/`. `git diff --check` passed.
- Before the fix, the session regression received an `:invalid` problem for blank line 3 but no refusal. After the fix, `mix test test/foreman/connect*_test.exs` passed all 44 tests. All four recordings replay through the pure step and through the session. The fourth recording contains expected output only, so the tests supply the input lines. Tests cover all three reasons, ID and line routing, blank lines and acks in the count, over-long lines, reconnect reset, v1 silence, and a refused answer that stays waiting and applies once on replay.
- `ERL_FLAGS='+S 4:4' nice -n 19 mix precommit` passed: 107 tests, 0 failures. The first run exposed two storage tests still using v1 greetings; their assertions now use v2 and still check the saved runs and replayed outbox.
- Built with `MIX_ENV=prod mix release foreman` under the same scheduler limit. In Herdr scratch terminal `t109z`, the built release used its real port transport with a stand-in child. The child recorded the outbound v2 hello and the locator-free `unsupported_version` refusal after advertising v3.

Not tested against a live docket, real ticket, agent, or merge. To try the slice without starting work, run `ERL_FLAGS='+S 4:4' mix test test/foreman/connect*_test.exs` in the worktree; expect 44 passing tests.

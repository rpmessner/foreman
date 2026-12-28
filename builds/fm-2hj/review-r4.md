# Review: fm-2hj slice 4, `feat/fm-2hj-delete-old-runner` at `b40721d` against `757e853`

Reviewed by the coordinator (t109g) on 2026-12-28. Read the list of deleted files, every modified file's diff and the new README.

## Standards

No critical or important findings.

- No script added. `AGENTS.md` now points at the ticket instead of the skills spec for the old runner.

## Spec

No critical or important findings.

- Everything from slices 1 to 3 is still there: `factory_spec`, `connect`, `runs`, `fsm`, their tests, `priv/open_factory_spec/` and `priv/docket_connect/`. The only deleted file under `priv/` is the old watcher's `watch_disagreement.txt`.
- `mix precommit` no longer runs the factory generator check or the model check; both belonged to the old runner.
- The flaky test is fixed by testing `Foreman.FactorySpec.Check.run/1` in process; `main/1` still sets the exit status for the command.
- Minor: the README is short. It says what works, what does not, and how to check; it grows when there is something to run.

## Risk

No critical or important findings.

- The fact that makes it safe: nothing ran the old runner. The watcher was stopped for good on 2026-12-27, the supervisor only started it when configured, and no other repo's code calls the deleted commands (`rg` over skills, docket and dotfiles outside tickets and build records finds only skills' own spec documents for the old runner).
- The release loses its `tally` command. Nothing calls it.
- `~/.local/bin/foreman` is the older ticket tool from the legacy branch, not this release, and is untouched.
- The kept branch `feat/fm-0v5.38-settings-guards` now sits on code that no longer exists on main. It was kept by the owner's instruction and is not touched here.

Findings: Standards 0 critical / 0 important; Spec 0 / 0; Risk 0 / 0.

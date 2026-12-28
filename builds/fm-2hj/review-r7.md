# Review: fm-2hj slice 7 — start and stop a run's agent through Herdr

Reviewed `9d52df8` on `feat/fm-2hj-start-agent` against `origin/main` (`2677fb8`) by the coordinator (t109g). Read every changed file under `lib/`; ran `mix test test/foreman/connect_runner_test.exs` (19 tests, 0 failures). The full checks run once, just before the merge.

## Standards
No critical or important findings.
- Minor: `Foreman.Connect.Runner` builds its prompt with two sentences that are only true for now ("Child runs and merge approval are not wired up yet"). The slice that adds them must remove the sentences.
- The run's life stays a table: one new event, `recover_workspace`, with its rows in `life.matrix.md`. Git and `hc` sit behind one behaviour (`RunnerCommands`) with a test double. No script was added.

## Spec
No critical or important findings.
- Matches the brief: an offer is taken only when the session is given `runner:`; the default session still declines. Nothing in production passes `runner:`.
- The agent is the blueprint's worker. The real factory's `foreman` worker declares `claude-code` with no model, so a real run would start `claude --model sonnet`. The fallback for a worker with no harness is Pi on Sol. No top-tier model is a default; a factory that names one (the reviewer names `claude-opus-5-5`) is the factory's choice and is not started in this slice.
- Minor: the whole prompt, ticket body included, is one command argument. Linux limits one argument to 128 KiB; a larger ticket would fail to start and the run would finish `failed` with the reason. Not a concern at today's ticket sizes.
- Minor: a Claude worker started this way opens in its normal permission mode. How it gets through permission prompts unattended belongs to the slice that switches foreman on.

## Risk
Touches saved run records, git worktrees and live terminals.
- Saved data: a record may now carry `launch` (before the agent exists) or `claim` (first progress not yet acknowledged). `Runs` refuses a `launch` whose branch or worktree is not derived from its own name, so a damaged file cannot point the cleanup at another folder.
- Deleting: rollback removes only the worktree whose path and branch match the saved launch, and deletes the branch only while it still sits at the pinned commit (`git update-ref -d <branch> <pin>`). An unregistered leftover folder at that exact path is removed with `File.rm_rf`; the path carries a 16-hex random name. Stop and finish never remove a recorded worktree or branch, so an agent's commits survive.
- Terminals: foreman kills only addresses it recorded, or, for an interrupted start, terminals matching its own `foreman.launch` label, name and folder.
- Double start: the terminal request is saved before `hc run`; a restart finding it rolls the start back and reports `failed` instead of starting again. Covered by tests and by the build's release run (killed between Herdr's reply and the workspace save).
- Not proven: power loss, a kill at every point inside a git command, and two foremen on one runs folder.

Findings: Standards 0 critical, 0 important, 1 minor. Spec 0 critical, 0 important, 2 minor. Risk: no blocking finding.

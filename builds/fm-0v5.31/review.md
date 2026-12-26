# fm-0v5.31 review

Verdict: pass

Self build by the coordinator (Claude Code, Fable 5.2). Reviewed my own diff on `feat/fm-0v5.31-changed-stages` (`c73cba5`) against `2bef493`.

Checks run in the build worktree:

- Red first: the five new refusal tests failed on the old code (the runner called `launch.py prepare demo-1`).
- Green: 6 of 6 new tests with `--warnings-as-errors`; `mix format` clean.
- Probe against the installed docket (PR 608): `RepoFacts.settings_refusal` returns `nil` for skills (nothing changed from the production template) and "docket cannot say…" for foreman, which is not in docket's project settings.

## Standards

No findings.

## Spec

- Minor: the ticket says "stages"; the check counts every setting docket lists (go, design pick, design, review, visual skips review, try it, approve, checklist, size) and any custom step. Each one changes which stages run or wait, and the runner reads none of them. This is the stricter reading; stated in the PR.
- The two checklist items hold: no usable answer (command fails, unreadable settings, unknown format version, malformed rows) starts nothing; the check runs only on the start event, so a build already driven carries on.

## Risk

- A machine whose docket has no `settings` command starts no runner builds at all. The installed docket has it.
- One or two more docket reads per poll while a build waits to start in a driving repo.

Not verified here: a live driven repo with changed settings (no project has saved settings yet), and the full suite, which the publish gate runs.

Findings: 1 minor (Spec), no blockers.

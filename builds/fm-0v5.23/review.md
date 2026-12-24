# fm-0v5.23 review

Verdict: pass

Self build by the coordinator (Claude Code, Fable 5.2), after skills merged `created_order` (sk-xr6.86, PR 345). Reviewed my own diff on `feat/fm-0v5.23-instruction-status` against `e781097`, axes in order.

Checks run in the build worktree:

- Red first: on the old code both new tests failed. With a ticket body the old parser cannot read and a valid history from the command, the build stayed held; with a valid body and a malformed history from the command, it resumed.
- Green: every test that touches `instruct.py`, pending instructions or the completed-resume fixture: 22 tests, 0 failures, warnings as errors.
- Real skills script: with no canned history, the test stub runs skills' real `instruct.py status <ticket> --json` over the stubbed ticket, so the existing stop, resume, refusal and replay tests exercise the real note reader. Real output on this repo (`instruct.py status fm-0v5.26 --json`) shows the fields read: `id`, `kind`, `status`, `round`, `terminal`, `order`, `created_order`; prose instructions report kind `ordinary`.
- `rg '\[instruction|stop round' lib` finds nothing: no copy of the note format remains.

## Standards

No Critical or Important findings.

- Minor: `RepoFacts.ticket/3` had no caller left and is removed with the parser.

## Spec

No Critical or Important findings. `first` is `created_order` and `last` is `order`, so the guard's "resume follows the stop" is still `resume.first > stop.last` and "no newer stop" is still a later `first`. `BuildGuards` is unchanged.

- Minor: the command's rows carry no ticket id, so "wrong-ticket answer" cannot be checked from the answer itself; the ticket is the one the runner asked about. Not verified against a live Herdr stop or resume.

## Risk

No Critical or Important findings. Fail closed: a failed command, a non-list, a row without `created_order`, `created_order` after `order`, negative or repeated indices, repeated ids, unknown kind or status, a malformed id, or a stop without round and terminal each give no history and so no resume (13 cases in one test, including a resume created before its stop completed). Cost: one more read-only script call per poll for a build under an owner stop.

- Not verified: the serial suite.

Findings: Standards 1 Minor, Spec 1 Minor, Risk 0.

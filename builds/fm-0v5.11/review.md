# fm-0v5.11 review

Verdict: pass

Self build by the coordinator (Claude Code, Fable 5.2). Reviewed my own diff on `feat/fm-0v5.11-skills-drive` (`6778646`) against `7fc4280`, axes in order. This is the first part of the ticket: the runner side of decision 28. The mode change in skills and the five runner builds come after.

Checks run in the build worktree:

- New tests, red first: on the old code the four refusal cases failed (`:driving` where `:watching` was expected). After the change all six pass with warnings as errors.
- Probe against the real skills checkout: `RepoFacts.notes/2` returns its three `build` notes in file order; `RepoFacts.read/2` still reports `mode: :watch` (skills has no drive key).
- `mix format` clean.

## Standards

No Critical or Important findings.

- Minor: `Drive` now calls `Build.stage_name/1` while `Build` already aliases `Drive`. Both are runtime calls, so there is no compile cycle, but the state-to-stage map could live in a module of its own.

## Spec

No Critical or Important findings. Notes reach the packet of the worker on that stage. The builder has no packet of its own, so the briefer carries the notes for prepare, design, build and correct and is told to copy them into the brief and list gate commands in Done when. A repo set to drive does not drive while a note sits on select, publish, merge-approval, integrate or close-out.

- Important to know, not a defect in this diff: the spec says a new note on such a stage holds the build at that stage. Here the whole repo stops driving and prints one line; in-flight builds wait with no docket hold. A per-stage hold needs a new event in the shared factory table, which is skills' to add.
- Minor: the recovery worker's packet gets no notes, because its target state is the hold, not a stage.
- Minor: an unknown stage name, a multi-line note or a non-list `differences` also stops driving. That is stricter than the spec, which only names the five stages.

## Risk

No Critical or Important findings. No repo is in drive mode, and watch mode starts no workers, so the packet change runs nowhere today. The mode read is the same YAML read as before with one more check; a repo with no `differences` behaves as it did.

- Not verified: a live runner-driven build whose briefer and builder act on the notes; the full runner test file and the serial suite (the publish gate runs `mix precommit`).

Findings: Standards 1 Minor, Spec 2 Minor, Risk 0.

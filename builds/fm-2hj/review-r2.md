# Review: fm-2hj slice 2, `feat/fm-2hj-connect` at `e819427` against `78e4bd7`

Reviewed by the coordinator (t807) on 2026-12-28. Read every new file under `lib/`; ran the three new test files (24 tests, 0 failures); compared the vendored files byte for byte with the pin.

## Standards

No critical or important findings.

- Minor: the run's life is a table in `lib/foreman/connect/run_life.ex` on the house `Foreman.Fsm` helper, with a pure step and effects as data, as the root rule asks. `Foreman.Fsm` is also used by the old `BuildMachine`; the slice that deletes the old runner must keep the helper.
- No reference to `Runner`, `BuildMachine`, `BuildGuards`, Python, `System.cmd`, ports, `loop.md` or `x-` keys in the new code (`rg` over `lib/foreman/connect*` and `lib/foreman/runs.ex`).

## Spec

No critical or important findings.

- The five settled points are enforced in `step`: `done` needs a factory exit and both merge facts false; an agent may ask only `question` or `pictures` and finish only with `done`; a stage is a path; the factory is passed in by the caller; a stage not allowed next is refused and the allowed ones are named.
- Minor: a `merged` finish from foreman is accepted without checking that an `approved` answer for that commit was received. Nothing merges in this slice; the slice that carries out the merge must hold that guard.
- Minor: a local send repeated with an id already in the outbox is queued twice. The module doc tells the caller to use `{:retry, id}`; the caller slice should refuse a reused id.
- Minor: `handled` ids and finished run records are never pruned, and finished runs stay in `hello`. Left for a later slice, as the report says.

## Risk

No critical or important findings.

- The fact that makes it safe: nothing here runs. No process, port, terminal, git or network call exists in the new code, and no existing module changed, so the installed foreman behaves as before.
- The store writes a temp file, syncs it and renames it. The folder itself is not synced, and power loss and two writers are untested; the report says so.
- The pin is version 1. Docket's next schema (docket-583, commit `2efa7282`) requires version 2, so the pin must move before foreman is connected to a live docket.

Declined to judge: whether docket repeats a line foreman cannot read (settled with docket as docket-583, not part of this slice).

Findings: Standards 0 critical / 0 important; Spec 0 / 0; Risk 0 / 0. Worst issue on each axis is minor and belongs to a later slice.

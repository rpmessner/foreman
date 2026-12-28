# Review: fm-2hj slice 3, `feat/fm-2hj-session` at `84e9ae1` against `d1f5211`

Reviewed by the coordinator (t807) on 2026-12-28. Read every new file under `lib/foreman/connect/` and the diff to `connect.ex` and `run_life.ex`; ran the five connection test files (43 tests, 0 failures); checked the `merged` guard against docket's own finish check on docket main.

## Standards

No critical or important findings.

- The session's phases are a table (`session_life.ex`) on the house `Foreman.Fsm` helper; the GenServer only carries out its effects. No `Process.sleep` in the new tests (`rg`).
- Minor: the effect handler runs inside the session process, so a slow handler delays reading docket's lines. The module doc says so; the slice that adds the real handler must keep handlers quick or hand work off.

## Spec

No critical or important findings.

- Order holds as briefed: `step`, save every `:persist`, then adopt the state, write lines, then notify. A failed save sends nothing.
- A `start` is accepted only when the handler returns `:accept`; with no handler it is declined with `failed`. Nothing starts the session.
- The `merged` guard compares the finish's commit with the last `approved` or `merged` answer. That is the approved head, which is what docket itself checks (`connect/actions.rs` "Merged needs the approved head").
- Minor: the guard reads the run's last answer. If another ask were answered between the approval and the merge, `merged` would be refused. Foreman merges straight after the approval, so this does not arise yet; note for the merge slice.
- Minor: docket refuses `done` for a run that ever asked to merge; foreman does not check that locally and would learn it from docket's refusal.

## Risk

No critical or important findings.

- The fact that makes it safe: nothing starts the session. It is not in the supervisor, the release commands or any mix task, and no existing module changed besides the two guarded fixes in slice 2's own code.
- The first gate run failed once on an existing slice 1 test: `Foreman.FactorySpecTest` and the snapshot tests both start Mix against `_build/test`, and one saw "Waiting for lock on the build directory" in its expected output. It passes serially. This is a flake from slice 1, not from this change, and wants its own fix.
- Not tested: power loss, two writers, a child that never reads its input.

Declined to judge: none.

Findings: Standards 0 critical / 0 important; Spec 0 / 0; Risk 0 / 0. Worst on each axis is minor; the flaky slice 1 test is the one to fix soon.

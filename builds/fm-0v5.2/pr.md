## Summary

The runner's per-build machine is now generated from the blueprint instead of written by hand. `mix foreman.factory.generate` reads the `x-runner` rows of `factory/factory.yaml` at the skills commit named in `factory.pin` and writes the `Foreman.BuildMachine` table plus its Mermaid diagram and matrix. `mix precommit` runs skills' own factory check on the pinned factory and fails if either generated file differs from a fresh generation.

```text
factory.pin                      # <skills commit> <SHA-256 of factory/factory.yaml at that commit>
mix foreman.factory.generate [--check]
  git show <pin>:factory/factory.yaml, scripts/check_factory.py    # from $FOREMAN_SKILLS_CHECKOUT, never its working tree
  run the pinned check_factory.py on the pinned factory             # fails with the checker's own message
  parse x-runner with the checker's parser (Python -> JSON)         # no new dependency
  generate lib/foreman/build_machine.ex                             # pin/0, digest/0, 39 blueprint rows
  render   docs/machines/build_machine.md                           # Mermaid and matrix
  --check: compare both files, rewrite nothing
```

To express the blueprint rows as written, `Foreman.Fsm` gains three opt-in additions (owner pick, question fm-q-d1ef0e1dcc613215):

```diff
 transition :answered, from: :asked,
-  to: :building
+  to: {:data, :return_to, [:designing, :building, :correcting]},   # read from data, limited to this list
+  guard: [:clear, :visible],                                        # all must pass
+  notes: [actor: :agent, via: "select"]                             # rendered, never executed
```

A data value outside the declared list returns `{:error, {:invalid_destination, key, value}}` with no effects. Existing machines and their tests are unchanged.

How blueprint rows map to the table:

- `runner` events are claimed; `agent`, `owner` and `world` events are observed. Each row keeps its actor as a note.
- An observed event with no blueprint row, in any state but `waiting` and the end states, gets a generated row to `held` marked `generated_from: "spec row 35"`. Missing claimed pairs, and misses in `waiting` or an end state, are invalid.
- Guards and effects are names only. Generated guard functions raise until later tickets implement them.

Tickets: fm-0v5.2

## Try it

```sh
export FOREMAN_SKILLS_CHECKOUT=/path/to/skills
mix precommit
mix foreman.factory.generate && git status --short
```

Expect `factory: 11 stages, 9 workers, 0 errors`, `68 tests, 0 failures`, and an empty status after regenerating. With the variable unset, the gate stops with `set FOREMAN_SKILLS_CHECKOUT to a skills checkout containing <pin>`. Nothing changes in the running release yet.

## Evidence

- **Before:** the pinned rows did not compile against the helper (`fsm: undeclared state :return_to`, `fsm: undeclared guard [:clear, :visible]`, `fsm: unknown transition option :via`), and no generator existed.
  **After:** `mix precommit` at `cd15d06`: `68 tests, 0 failures`, no warnings. Re-run by the coordinator with the same result; regenerating left the checkout clean, and the unset-variable case stopped with the message above.
- The digest in `Foreman.BuildMachine.digest/0` equals the SHA-256 of the pinned blob (`46ff9cc3…2bbd`).
- On a copy of the pinned factory, the pinned checker names each fault: `row 13 (reported): no blueprint edge 'build' -> 'review'`, `row 40 (jumped): no blueprint edge 'build' -> 'integrate'`, `state 'building' has no stage`.
- Removing one generated transition fails compilation with the coverage check, naming `(:briefing, :brief_written)`.
- A stale table or stale diagram fails `--check` with the file name and the regenerate command.
- Each test was seen red first; the red messages are in the build report.

## Merge Danger

**Door:** two-way

Nothing calls the generated machine yet; reverting removes it and the helper additions together.

**Blast Radius:** gate

`mix precommit` now needs `FOREMAN_SKILLS_CHECKOUT` pointing at a skills checkout that contains the pinned commit, and `python3` on the path. Without them the gate fails rather than skipping.

Not verified: guard and effect behaviour, the runtime comparison with the live blueprint, and the model check; those belong to later tickets. One thing for those tickets: under spec row 35 an unexpected observed fact while already `held` runs the hold effects again.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

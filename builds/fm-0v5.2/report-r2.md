# fm-0v5.2 — Generated build machine

## What changed

`mix foreman.factory.generate` reads `factory/factory.yaml` and `scripts/check_factory.py` with `git show` at the pin in `factory.pin`. It runs that checker against a temporary copy of the pinned factory tree, then generates `lib/foreman/build_machine.ex` and `docs/machines/build_machine.md` (Mermaid and matrix). `mix precommit` runs the same pinned checker and compares both artifacts without rewriting them. Missing checkout or pin fails with instructions to set `FOREMAN_SKILLS_CHECKOUT` to a checkout containing the pin.

- Skills pin: `82c2f470fbc7cfda7088d7bba3d2c1c4e6a0656b`
- Raw blueprint SHA-256: `46ff9cc38ef56aeccc40a49d29c1a4561d92bf0c84da92c99dc649477b812bbd`
- YAML parsing uses the pinned checker's standard-library parser. A small Python adapter sends ordered declarations and rows as JSON to Elixir. This keeps the generator and checker on the same parser without adding a dependency. `factory.pin` is the only hand-maintained pin and digest; update its one line and regenerate.

All 39 blueprint rows compile with the three additions to `Foreman.Fsm`:

| Blueprint detail | Generated table |
| --- | --- |
| `runner` vs. `agent`, `owner`, `world` | Claimed vs. observed. Each blueprint row preserves its actor in `notes`. |
| `return_to` and `target` | `{:data, key, allowed_states}`. Questions can return to their question-source states, holds can return to staged states, and recovery's structural `target` list contains staged and end states. The named `return_to_or_edge` guard will enforce the actual stage edge when runtime guards are wired. Disallowed destinations return an error tuple without effects. |
| Guard lists | The FSM checks all named guards in order; a failed guard falls through. Generated guards raise if called before implementation rather than approving a transition or silently choosing a fallback. Effects are names with `nil` arguments, not implementations. |
| `via` and `reenter` | Row notes carried through to the renderer; no execution behavior. |
| `*` and missing pairs | `*` selects the staged states plus interrupts, not `waiting` or the end states. An observed event with no matching row there gets a fallback marked `generated_from: "spec row 35"`, using the pinned `no_row` effects; this includes guarded-only pairs whose guards fail. Missing claimed pairs and misses in `waiting` or end states are explicitly invalid, not ignored, so the caller can distinguish an unsupported pair from an intentional no-op. |

## Evidence

All required tests were run red first against a missing behavior or before restoring a deliberate mutation. They pass in the final suite.

| Test | Red evidence |
| --- | --- |
| `a data destination moves to a declared state and renders the possible moves` | `fsm: undeclared state {:data, :return_to, [:working, :reviewing]}` |
| `a data destination outside its list fails without effects` | Same undeclared-data-destination diagnostic before the DSL could accept the fixture. |
| `a guard list falls through if a guard fails` | `fsm: undeclared guard [:ready?, :confirmed?]` |
| `row notes render without changing step behavior` | `fsm: unknown transition option :notes` |
| `pinned factory text generates byte-identical Elixir in blueprint order` | The empty generator result did not contain `defmodule Foreman.BuildMachine do`. |
| `stale generated source reports the file and regeneration command` | The compare stub returned `:ok` instead of the named file and `mix foreman.factory.generate` diagnostic. |
| `the pinned checker names a removed blueprint edge` | Checker stub returned empty output, missing `row 13 (reported): no blueprint edge 'build' -> 'review'`. |
| `the pinned checker names a new cross-stage row without an edge` | Empty output, missing `row 40 (jumped): no blueprint edge 'build' -> 'integrate'`. |
| `the pinned checker names a state that lost its stage` | Empty output, missing `state 'building' has no stage`. |
| `removing a generated transition fails FSM coverage` | With a deliberately overbroad fallback masking the removed row, ExUnit reported `Expected exception CompileError but nothing was raised`. Restoring exact fallback generation made the compiler name `(:briefing, :brief_written)`. |
| `the generated machine exposes the pinned blob's SHA-256` | A deliberately mutated getter returned the skills commit instead of the expected SHA-256. |
| `the machine keeps each blueprint actor and classifies its event` | A mutated `go_ready` declaration reported `:claimed` instead of `:observed`. |

`mix foreman.factory.generate` left `git status --short` empty on the final clean checkout. CLI probes with a stale table, a stale Markdown artifact, an unset checkout, and a checkout without the pin all exited 1 with the expected guidance. `docket check` in the main checkout was valid with no errors; it reported existing ticket-format and Go warnings unrelated to this diff. No `tickets/` files changed.

## Review

- **Standards:** Fixed a formatter round-trip mismatch in generated multiline declarations and removed a duplicated test pin. Existing FSM tests pass unchanged. No open findings.
- **Spec:** Verified all pinned rows compile, the renderer shows bounded destinations and notes, and a removal is not masked by coverage generation. Fixed declaration ordering to follow the blueprint and verified the gate catches both source and docs drift. No open findings.
- **Risk:** The FSM extensions are opt-in; existing fixtures and tests passed unchanged (including rendering). The gate fails closed on unavailable pinned input and never rewrites stale artifacts in check mode. Both were exercised through the CLI. No open findings for this slice. Runtime guard/effect implementations, live digest checks, and TLC were not evaluated; they belong to later tickets.

## Commits and final gate

- `83ebf5418e812ea6501122a7d2209339e3a2ec0a` — extend FSM destinations, guards, and row notes.
- `cd15d0662f5494e135d722eb82775980a8dc28f0` — generate the per-build machine from the pinned factory.

Recorded command list: `mix precommit`. Passing HEAD: `cd15d0662f5494e135d722eb82775980a8dc28f0`. The `closeout.py gate fm-0v5.2 --gate 'mix precommit'` invocation, from the main checkout with `FOREMAN_SKILLS_CHECKOUT` set and `ERL_FLAGS='+S 4:2'`, returned:

```text
check_gate fm-0v5.2: ok
gates feat/fm-0v5.2-generated-machine: ok
```

A direct run at that HEAD printed `factory: 11 stages, 9 workers, 0 errors` and `68 tests, 0 failures`, with no warnings. The checkout is clean. No child sessions, browser checks, or remaining work within this ticket.

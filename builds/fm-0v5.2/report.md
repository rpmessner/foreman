# fm-0v5.2 — blocked before implementation

The pinned blueprint has transitions that `Foreman.Fsm` cannot express as written. The brief explicitly says to stop in this case and puts the DSL, compiler, and runtime off limits. No branch files or tickets changed. No commits or child sessions.

## Evidence

I ran focused `Code.compile_string/1` probes against the actual DSL with `ERL_FLAGS='+S 4:4' nice -n 19 mix run --no-start -e …`. The probes caught and printed the DSL's `CompileError` descriptions:

| Pinned row(s) (decision 20 numbering) | Compiler result |
| --- | --- |
| 15 `answered`, 16 `owner_answered`, 39 `owner_released` / `owner_answered` | `fsm: undeclared state :return_to`. `return_to` is data, not a blueprint state. |
| 37 `recovery_resume` | `fsm: undeclared state :target`. The target is selected from data and constrained by a guard. |
| 3–4 `started` | `fsm: every row for (:asked, :started) is guarded; add an unguarded fallback` in the minimal probe (`:asked` was its fixture state; the real pair is `:launching, :started`). The same requirement applies to the other guarded-only pairs. No fallback rows are supplied by the blueprint. |
| 3, 4, 29, 30 | `fsm: undeclared guard [:clear, :visible]` for a representative conjunction. The DSL accepts one guard name and requires that guard to have a public `/2` definition. |
| 1 `go_ready` | `fsm: unknown transition option :via`. The row names the `select` stage as an intermediate hop. |
| 10 `revise` | `fsm: unknown transition option :reenter`. The row marks the explicit design-stage self-edge. |
| All source labels | `fsm: event source must be :claimed or :observed` when declaring `:runner`; the blueprint uses `runner`, `agent`, `owner`, and `world`. |

The first two failures are sufficient blockers. The compiler allows only a declared state or `:stay` as a destination (`lib/foreman/fsm/compiler.ex:82–83`); naming `:return_to` or `:target` as states would change the blueprint, not resolve its data. There is also no blueprint row for most state/event pairs, whereas the DSL requires a row for every pair (`compiler.ex:117`). The meaning of an uncovered or guard-rejected pair needs to be agreed rather than filled in by the generator.

- Skills pin: `82c2f470fbc7cfda7088d7bba3d2c1c4e6a0656b`.
- SHA-256 of the pinned blob, computed with `git show <pin>:factory/factory.yaml | sha256sum`: `46ff9cc38ef56aeccc40a49d29c1a4561d92bf0c84da92c99dc649477b812bbd`.
- For the probes I supplied the skills checkout to `git -C` explicitly and read the pinned blob, not the working tree. For implementation I recommend a required `FOREMAN_SKILLS_CHECKOUT` environment variable and the pinned checker's stdlib YAML parser through a small JSON adapter. That would avoid a new dependency and use the same parser as the factory check. No configuration, parser, or generator was added.

## Review and next step

- **Standards:** The base-to-HEAD diff is empty, so no code review axes ran.
- **Spec:** Blocking mismatch between the pinned row semantics and the existing DSL, reproduced above. Recommend a prerequisite ticket authorizing the DSL changes needed to preserve those semantics and defining how uncovered and guard-rejected pairs are represented. Then resume this ticket without changing the blueprint or inventing rows.
- **Risk:** No diff to review. Treating a dynamic target as `:stay` or declaring it as a state would change question and hold recovery semantics and give the downstream model check the wrong machine.

## Remaining work and gate

All implementation and all five red-first acceptance tests remain. The compile probes above are blocker evidence, not those tests. The clean regeneration check and `mix precommit` were not run; there is no generated artifact or final commit to gate. Required final gate command list: `mix precommit`. `git diff --exit-code c6ebdb99d706882426200a3963bffc191af71d78...HEAD` returned 0, and worktree status was clean at `c6ebdb99d706882426200a3963bffc191af71d78` (base, not a passing gate HEAD).

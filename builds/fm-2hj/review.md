# Review: fm-2hj slice 1, read and check an Open Factory Spec folder

Reviewed `8ef1dad` against base `be58be2` by the coordinator (t807). Spec: `tickets/fm-2hj.md` checklist item 1 and `builds/fm-2hj/brief.md`.

## Standards

No Critical or Important findings.

- New code is one module with one public function, `Foreman.FactorySpec.load/1`, plus a command adapter. It has no reference to `Foreman.Runner*`, the generated machine, the generator, Python, a shell command or the network (`rg` over `lib/foreman/factory_spec*`: no match).
- Two new dependencies, both approved in the brief: `yaml_elixir` and `jsv`. The repo had none before.
- Minor: `lib/foreman/factory_spec/references.ex` is 527 lines in one module. It is cohesive (reference checks only) and private; left as is.

## Spec

No Critical or Important findings.

- Schema validation of `factory.yaml`, worker frontmatter and import files against the vendored OFS 0.2.0 schemas; reference checks for missing worker, missing stage, missing prompt file, undeclared alias and unresolved import, each with a fixture and a test. All problems in a folder are reported in one run.
- A factory without a blueprint is valid. `x-` keys are not read for flow.
- Beyond the brief, and accepted: duplicate YAML keys are rejected, symlinks and paths outside the folder are refused, a nested stage cannot use the foreman worker, worker containment cycles are reported.
- Imports are reported as unresolved by decision (no local source convention, no fetching).
- Not in this slice: automations, runners, scorers, webhooks and benchmarks are not loaded.

## Risk

No Critical or Important findings.

- The release gains a `check` command that boots without the runner's configuration. The existing commands' dispatch in `config/release/env.sh.eex` is untouched apart from the added branch.
- The fact it is safe because of: nothing in the old runner calls the new module, and the new command starts no application. I ran `mix foreman.check` myself on the `combined` fixture (nine problems listed) and on the live skills factory ("Factory is valid.").

Findings: Standards 0 (worst: one long private module, minor), Spec 0, Risk 0.

## Declined to judge

- Whether the skills factory being "valid" means it is a good plain factory: it carries the old `x-` table, which this code ignores by design.

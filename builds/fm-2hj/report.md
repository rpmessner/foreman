# fm-2hj — read and check an Open Factory Spec folder

## Changed

Commit `8ef1dadec03f0639579a9160394d67adcb6f6cf1`, based on `be58be2bc0e06248394d495b6846870f79db2f7b`. The worktree is clean.

`Foreman.FactorySpec.load/1` reads `factory.yaml`, worker frontmatter and Markdown prompts, and import declarations. It validates the files against the vendored OFS 0.2.0 schemas, then checks local references and blueprint structure. It returns the loaded manifest and workers or a sorted list of problems, each with a relative file, a `#`-prefixed JSON Pointer location, and a sentence. A blueprint is optional. The loader does not start agents, run a blueprint, resolve remote sources, or use the old runner or generator.

The release adds `foreman check <factory folder>`; the equivalent is `mix foreman.check <factory folder>`. Both exit `0` for a valid folder, `1` for an invalid folder, and `2` for incorrect usage. The check command boots the release code without loading runner configuration or starting the runner.

## Evidence

- `ERL_FLAGS='+S 4:4' nice -n 19 mix test test/foreman/factory_spec_test.exs --max-cases 4 --warnings-as-errors`: **16 tests, 0 failures**. Red first: minimal fixture returned the stub error; schema violations were accepted; gated fixture had no check command; the five reference fixtures were accepted and the combined fixture omitted its reference diagnostics. Additional red checks exposed duplicate mapping keys and explicit null being accepted, foreman staffing inside a nested scope, a containment cycle across sibling scopes, and a missing repository forge. Traversal and symlink checks were added as execution evidence after the file-boundary implementation.
- The schema fixture exercised nested validation in factory, worker and import files, and Draft 2020-12 `dependentRequired` in the worker. The vendored schema graph has relative `$ref` in both directions between `common` and `import`; validation uses a resolver that serves only the four vendored files. `cmp` passed for each file against the pinned checkout.
- `git diff --check be58be2bc0e06248394d495b6846870f79db2f7b...HEAD` returned 0.

### Release output (Herdr `t1071`)

Rebuilt with `ERL_FLAGS='+S 4:4' MIX_ENV=prod nice -n 19 mix release foreman --overwrite`. Executed `check` with `FOREMAN_SKILLS_CHECKOUT` unset. The three folder checks did not start the application. The existing `tally` no-argument usage still returned exit 2 with `Usage: foreman tally REPO_PATH` when run with its existing configuration.

```text
$ _build/prod/rel/foreman/bin/foreman check test/fixtures/ofs/gated
Factory is valid.
exit=0

$ _build/prod/rel/foreman/bin/foreman check test/fixtures/ofs/combined
factory.yaml:#/blueprint/stages/build/displayName: Value is not of type string or null.
factory.yaml:#/blueprint/stages/build/prompt/file: Prompt file "stages/build.md" does not exist.
factory.yaml:#/blueprint/stages/build/to: No sibling stage named "finish-missing" is defined.
factory.yaml:#/blueprint/stages/build/worker: No worker named "absent" is defined.
factory.yaml:#/blueprint/stages/handoff/extends: No import alias "undeclared" is declared.
factory.yaml:#/blueprint/start/to: No sibling stage named "start-missing" is defined.
factory.yaml:#/extends: No import alias "missing" is declared.
imports/central.yaml:#/source: Import "central" cannot be resolved because no local source is configured and remote fetching is off.
workers/helper/worker.md:#/extends: No import alias "pack" is declared.
exit=1

$ _build/prod/rel/foreman/bin/foreman check ~/dev/utils/skills/factory
Factory is valid.
exit=0
```

The skills factory was checked read-only with the new loader; nothing there was edited.

## Review notes

### Standards

Ready. New code, fixture tests and schemas are isolated from the runner, generator, model and tally. The loader exposes one seam and leaves the CLI to an adapter. This is validation, not an execution lifecycle. No open Critical or Important findings. Declined to judge the design of the unchanged runner.

### Spec

Ready for the first checklist item only. Fixed findings: reject duplicate keys and non-mapping frontmatter; check scope-local edge targets, root worker staffing and containment cycles; flag missing repository forge in a multi-forge factory. Checked the independent missing-worker, missing-stage, missing-prompt, undeclared-alias, and unresolved-import fixtures, plus the combined schema/reference case. No open Critical or Important findings. Declined to judge agent execution, imported graph expansion, trigger delivery and runtime policy enforcement; this slice does not implement those.

### Risk

Ready. The load-bearing fact is that the new command works without the runner's runtime config. The first release probe exposed that regular `eval` requires `FOREMAN_SKILLS_CHECKOUT`, even without starting the app. Fixed by dispatching `check` on the clean boot script without loading runtime config; the actual rebuilt executable passed all three folder checks with the variable unset (proof level 5). Existing `tally` usage dispatch was verified; the full gate exercised unchanged code. Prompt path traversal and symlink checks used real filesystem fixtures. Declined to judge adversarial concurrent mutation of the factory directory during a read; this is not a filesystem sandbox.

## Choices the spec left open

- **OFS §4.1 import lookup.** Asked the coordinator how to map repository coordinates to a local checkout and validate pinned refs. The coordinator confirmed: no local mapping, no checkout convention, no ref verification, and no remote fetch. Every schema-valid import gets a source diagnostic. References to an undeclared alias get their own diagnostic. A declared alias does not mean its components were fetched; report the unavailable source once rather than repeating it at every use. Warp-hosted and direct source references without an import receive their own offline diagnostic.
- **Diagnostics and partial reads.** File names are relative to the folder, with frontmatter pointers relative to the frontmatter mapping. Sort and deduplicate problems. Check references in a parsed file even if an unrelated field fails its schema, and keep checking other files when parsing fails. Report what can be checked without a shared graph; do not infer effective roles from an unavailable base. Schema validation precedes reference checks.
- **Local file access.** Treat the caller-selected folder as the root, normalize YAML/Markdown line endings, and do not follow links inside the tree. A prompt reference must resolve to a regular file under that root; checking it does not read or execute the file. Local runner references check for the named file; this slice does not read or validate runner definitions. Structural `x-` extensions are never input to reference or flow checks; duplicate YAML keys still fail inside an extension.
- **Command and schema packaging.** Compile validation roots from the packaged files on each load and resolve schema references offline under a synthetic base URI. Use the same command implementation for Mix and the clean release boot. No change to shared runtime config.

## Not verified / remaining scope

No real worker was started, no blueprint was executed, and no imported components or pins could be resolved by design. The scope was the manifest, worker and import schemas: automations, benchmarks, runners, scorers and webhooks were not loaded. No browser or preview work was called for. No independent agent test sessions were started. Herdr command terminals for coordinator cleanup: `t105x`, `t105z`, `t1065`, `t1066`, `t1068`, `t106b`, `t106c`, `t1071`, `t1072`.

## Final gate

Exact gate invocation (run in Herdr):

```sh
(cd ~/dev/utils/foreman && python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-2hj --gate-timeout 7200 --gate 'FOREMAN_SKILLS_CHECKOUT=$HOME/dev/utils/skills HOUSE_GUARD_CHECK_FILE=$HOME/dev/utils/skills/pi/house-guard/check-file.py ERL_FLAGS="+S 2:2" nice -n 19 mix precommit')
```

First attempt `t106c`: 366 tests, 1 failure after 35 minutes. The only failure was the existing `Foreman.RunnerTest` case `design captures start a presenter and the stopped prototype report starts mockup review` (`test/foreman/runner_test.exs:3446`), after the default 60 seconds. TLC passed. The log also notes that the live skills digest differs from the pinned digest. See `~/dev/utils/foreman/builds/fm-2hj/gate-fail-1.log`.

Identical rerun `t1072`: exit 0, no code changes between runs. Receipt: `~/dev/utils/foreman/builds/fm-2hj/gates.json`, passing HEAD `8ef1dadec03f0639579a9160394d67adcb6f6cf1`.

```text
check_gate fm-2hj: ok
gates feat/fm-2hj-read-factory: ok
```

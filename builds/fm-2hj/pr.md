## Summary

First slice of the new runner (fm-2hj): foreman can read a plain Open Factory Spec 0.2.0 factory folder and say what is wrong with it. It starts no agents and runs nothing. The old runner is untouched and is deleted in a later slice.

```text
foreman check <factory folder>
  Foreman.FactorySpec.load(folder)
    read factory.yaml, workers/*/worker.md, imports/*.yaml   (no symlinks, nothing outside the folder)
    validate each file against the vendored OFS 0.2.0 schemas
    check references the schemas cannot express
      worker with no definition, stage that does not exist, missing prompt file,
      undeclared import alias, import that cannot be resolved (no fetching)
  valid   -> "Factory is valid.", exit 0
  invalid -> every problem as file:location: sentence, exit 1
```

New dependencies: `yaml_elixir` and `jsv`. The OFS schemas are vendored byte-identical under `priv/open_factory_spec/0.2.0/` with their MIT notice.

## Try it

From the foreman checkout after merge:

```sh
mix foreman.check test/fixtures/ofs/gated
mix foreman.check test/fixtures/ofs/combined
```

The first prints `Factory is valid.` The second lists nine problems, one per line, such as `factory.yaml:#/blueprint/stages/build/worker: No worker named "absent" is defined.`

## Evidence

- **Before:** no command reads a factory without the old runner's Python checker.
  **After:** `mix test test/foreman/factory_spec_test.exs`: 16 tests, 0 failures, each seen failing first.
- `mix precommit` passed on `8ef1dad` (366 tests). The first run had one failure, a 60-second timeout in an unchanged old-runner test on a loaded machine; the identical rerun passed.
- The built release ran `foreman check` on a valid fixture (exit 0), a broken fixture (nine problems, exit 1) and the live skills factory (valid), with the runner's environment variables unset.
- Not verified: imports, which are always reported as unresolved in this slice; automations, runners, scorers and webhooks, which are not loaded yet.

## Merge Danger

**Door:** two-way

New, separate code and one added release command. Reverting removes them and the two dependencies.

**Blast Radius:** small

The release's start script gains a `check` branch; the existing commands take the same path as before.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

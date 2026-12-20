# Foreman

Foreman is the Elixir factory runner. It rebuilds each tracked repo's builds from dispatch, Docket, and Herdr records. The release does not yet launch agents or run build effects. The former Phoenix app lives on the `legacy` branch.

## Build and run the release

Use Elixir 1.19 and Erlang/OTP 28. There are no Mix dependencies. The command runner and `mix precommit` also need Python 3 and the installed house guards (including pi’s `check-file.py` and their `shfmt` and docket tools).
Set `HOUSE_GUARD_CHECK_FILE` to the path to pi's `check-file.py` before starting the runner.

```sh
export FOREMAN_SKILLS_CHECKOUT=/path/to/skills
mix precommit
MIX_ENV=prod mix release foreman
hc run --bg --cwd "$PWD/_build/prod/rel/foreman" env RELEASE_DISTRIBUTION=none \
  "FOREMAN_SKILLS_CHECKOUT=$FOREMAN_SKILLS_CHECKOUT" \
  "HOUSE_GUARD_CHECK_FILE=$HOUSE_GUARD_CHECK_FILE" bin/foreman start
```

Run `hc read <address>` with the address returned by `hc run`. Expect `foreman 0.1.0 started`. Stop and remove that terminal with `hc kill <address>` and `hc rm <address>`.

The release uses `ready-repos.py` to find checkouts under `$HOME/dev` and verifies that Docket has added each checkout. For scratch runs, set `FOREMAN_DISCOVERY_ROOT` to the scratch directory and `FOREMAN_DISPATCH_DIR` to the directory with stub dispatch scripts. Pass those variables explicitly to `hc run` as well.

The runner reads records on startup, every 60 seconds, and on each line sent to its stdin. The line only wakes the runner. The records determine what happened. See the [Herdr probes](docs/probes.md).

Set `x-house.runner` in `.factory/imports/house.yaml` to `watch` or `drive`. An absent file or key means `watch`. A parked repo pauses, and a live repo coordinator takes precedence over `drive`. See the [repo machine](docs/machines/repo_machine.md). If the live `factory/factory.yaml` differs from the compiled digest, this runner stops selecting new builds until replaced with a release built from the new pin.

## Regenerate the build machine

`FOREMAN_SKILLS_CHECKOUT` must point to a Git checkout containing the commit in
[`factory.pin`](factory.pin). `mix foreman.factory.generate` reads the pinned
factory and checker from Git, ignoring local edits in that checkout. It writes
`lib/foreman/build_machine.ex` and [the machine diagram and matrix](docs/machines/build_machine.md).
`mix precommit` checks both files without rewriting them.

To update the pin, replace the line in `factory.pin` with the full skills commit
and the lowercase SHA-256 of the raw `factory/factory.yaml` blob at that commit.
Run `mix foreman.factory.generate` and commit the pin and both generated files.

## Check the build machine model

`mix foreman.model.check` checks six rules and deadlocks with TLC. It generates the
model in a temporary directory from the compiled table and pinned blueprint. The
check is part of `mix precommit`; the tests also run TLC against mutated rows.

Set `FOREMAN_SKILLS_CHECKOUT` as above. The check uses skills' installed mise tools
(TLC 1.7.4 and Temurin 25), or set `TLA2TOOLS` to the path to `tla2tools.jar` and
`JAVA` to a Java 11+ executable (defaults to `java` on `PATH` with `TLA2TOOLS`).
Install the tools before running the gate: it never downloads them or skips the check.

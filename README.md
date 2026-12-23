# Foreman

Foreman is the Elixir factory runner. It rebuilds each tracked repo's builds from dispatch, Docket, and Herdr records. In drive mode it runs the nonvisual build path through dispatch. The visible path launches and reviews mockups, files the pictured question, and retires the prototype before waiting for the owner’s pick. It reviews and tries the product build at its current head before writing and publishing the PR. An unconfirmed filing, retirement, or launch holds for recovery rather than running again. Builds can ask questions and receive replies from verified records or the owner. Do not enable drive in a live repo until rollout approval. The former Phoenix app lives on the `legacy` branch.

## Build and run the release

Use Elixir 1.19 and Erlang/OTP 28. There are no Mix dependencies. The command runner and `mix precommit` also need Python 3 and the installed house guards (including pi’s `check-file.py` and their `shfmt` and docket tools).
Set `HOUSE_GUARD_CHECK_FILE` to the path to pi's `check-file.py` before starting the runner.

```sh
export FOREMAN_SKILLS_CHECKOUT=/path/to/skills
mix precommit
MIX_ENV=prod mix release foreman
```

Start the release with the skills-only command below.

The release uses `ready-repos.py` to find checkouts under `$HOME/dev` and verifies that Docket has added each checkout. For scratch runs, set `FOREMAN_DISCOVERY_ROOT` to the scratch directory and `FOREMAN_DISPATCH_DIR` to the directory with stub dispatch scripts. Pass those variables explicitly to `hc run` as well.

The runner reads records on startup, every 60 seconds, and on each line sent to its stdin. A build’s `[<ticket> question]` message can start an answerer in drive mode. Foreman relays a validated answer with its citation, or waits for the owner’s text on the exact Docket question filed by the answerer. It sends only to the build terminal pinned for that question. If a send was attempted but delivery is unconfirmed, Foreman holds the build for recovery instead of retrying. Other messages only wake the runner. See the [Herdr probes](docs/probes.md).

An owner stop records the interrupted state and hands the interrupt to `instruct.py`. The exact `resume <ticket>` instruction continues only after Foreman verifies the completed stop, its matching hold, the resume outcome, and that the hold cleared. Other instructions stay pending while stopped. If a resume is already `done` but its matching stop hold remains, Foreman asks `instruct.py` to finish the release once and verifies that the hold is gone. If the hold remains, Foreman reports it and waits without retrying, even after another restart. Foreman does not release the hold itself. Recovery that hands a decision to the owner waits on the exact Docket question or step. Foreman can retire an authorized abandonment after logging `end`, but it does not infer abandonment from free text; Docket does not yet supply the typed owner record. A research build ends without a pull request when Docket's latest review is Accept and the ticket is closed. Dispatch records `review → close-out → end` when retiring it.

Set `x-house.runner` in `.factory/imports/house.yaml` to `watch` or `drive`. An absent file or key means `watch`. A parked repo pauses, and a live repo coordinator takes precedence over `drive`. See the [repo machine](docs/machines/repo_machine.md). If the live `factory/factory.yaml` differs from the compiled digest, this runner stops selecting new builds until replaced with a release built from the new pin.

## Watch builds and check Phase W

In watch mode, Foreman records how its pinned table would handle each new coordinator stage change. It appends the comparison through `loop_record.py runner` and opens a Docket bug for a disagreement. It does not take build steps. On startup it leaves existing unwatched history alone. The watcher follows in-flight builds from their next stage change; only builds seen from `select` count toward the 10. A build with a watch record is followed through `end`, including across runner restarts.

If the live factory digest differs, Foreman prints both digests once per start and skips comparisons while they differ. It writes no watch row or disagreement bug for a skipped move. A gap in watch coverage during a build keeps that build out of the followed total. Skips have no separate count because dispatch only accepts watch rows with a boolean `agree`. If Foreman restarts, it can replay unrecorded moves after the last watch row. If the live factory file cannot be read at all, Foreman says so once per start and waits: it compares the same moves once the file is readable.

Phase W is for skills only. With the skills repo in watch mode and the release built above, start it with:

```sh
export FOREMAN_SKILLS_CHECKOUT="$HOME/dev/utils/skills"
hc run --bg --cwd "$PWD/_build/prod/rel/foreman" env RELEASE_DISTRIBUTION=none \
  "FOREMAN_SKILLS_CHECKOUT=$FOREMAN_SKILLS_CHECKOUT" \
  "FOREMAN_DISCOVERY_ROOT=$FOREMAN_SKILLS_CHECKOUT" \
  "HOUSE_GUARD_CHECK_FILE=$HOUSE_GUARD_CHECK_FILE" bin/foreman start
```

Do not start Phase W with default discovery. It writes watch lines and files bugs in every tracked repo in watch mode, not just skills.

Use `hc read <address>` to check for `foreman 0.1.0 started`. When finished, stop and remove the terminal with `hc kill <address>` and `hc rm <address>`.

Use the built release to check a repo's main checkout without starting another runner:

```sh
_build/prod/rel/foreman/bin/foreman tally /path/to/repo
```

The bar requires 10 builds watched from `select` to `end` and 5 consecutive fully watched builds with no disagreement. Watching partway through a build does not count toward 10. A disagreement resets the streak, even in a partly watched build. The report also checks review timing and counts recorded holds, fallbacks and recoveries in the last 5 watched builds. The inferred-input line counts agreements that used the coordinator’s destination to choose an input, out of all changes in the last 5 fully followed builds, without changing the bar.

## Regenerate the build machine

`FOREMAN_SKILLS_CHECKOUT` must point to a Git checkout containing the commit in
[`factory.pin`](factory.pin). `mix foreman.factory.generate` reads the pinned
factory and checker from Git, ignoring local edits in that checkout. It writes
`lib/foreman/build_machine.ex` and [the machine diagram and matrix](docs/machines/build_machine.md).
`mix foreman.factory.generate --check` and `mix precommit` check both files without rewriting them. If the live file is readable and differs from the pin, the check prints both digests as a warning. Drift alone does not fail the check.

To update the pin, replace the line in `factory.pin` with the full skills commit
and the lowercase SHA-256 of the raw `factory/factory.yaml` blob at that commit.
Run `mix foreman.factory.generate` and commit the pin and both generated files.

## Check the build machine model

`mix foreman.model.check` checks the workflow rules and deadlocks with TLC. It generates the
model in a temporary directory from the compiled table and pinned blueprint. The
check is part of `mix precommit`; the tests also run TLC against mutated rows.

Set `FOREMAN_SKILLS_CHECKOUT` as above. The check uses skills' installed mise tools
(TLC 1.7.4 and Temurin 25), or set `TLA2TOOLS` to the path to `tla2tools.jar` and
`JAVA` to a Java 11+ executable (defaults to `java` on `PATH` with `TLA2TOOLS`).
Install the tools before running the gate: it never downloads them or skips the check.

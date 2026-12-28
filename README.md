# Foreman

Foreman is the Open Factory Spec runner between docket and Herdr. Docket holds tickets, questions, and approvals. Herdr hosts the agent sessions.

Today `foreman check` validates an Open Factory Spec 0.2.0 factory folder without running it. The docket connection code is present but not switched on. Foreman does not yet start agents, pause for gates, or show the current stage in docket.

The old runner was removed.

## Run the checks

Use Elixir 1.19 and Erlang/OTP 28. From this checkout, run:

```sh
mix deps.get
mix precommit
mix foreman.check test/fixtures/ofs/gated
```

The last command prints `Factory is valid.` To check your own factory, pass its folder instead.

## Check a factory with the release

```sh
MIX_ENV=prod mix release foreman
_build/prod/rel/foreman/bin/foreman check test/fixtures/ofs/gated
```

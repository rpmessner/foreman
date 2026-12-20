# Foreman

Foreman is the Elixir factory runner. The release currently starts and prints its version. It does not drive builds yet. The former Phoenix app lives on the `legacy` branch.

## Build and run the release

Use Elixir 1.19 and Erlang/OTP 28. There are no Mix dependencies. The command runner and `mix precommit` also need Python 3 and the installed house guards (including pi’s `check-file.py` and their `shfmt` and docket tools).
Set `HOUSE_GUARD_CHECK_FILE` to the path to pi's `check-file.py` before using the command runner.

```sh
mix precommit
MIX_ENV=prod mix release foreman
hc run --bg --cwd "$PWD/_build/prod/rel/foreman" env RELEASE_DISTRIBUTION=none bin/foreman start
```

Run `hc read <address>` with the address returned by `hc run`. Expect `foreman 0.1.0 started`. Stop and remove that terminal with `hc kill <address>` and `hc rm <address>`.

See [Herdr probe results](docs/probes.md) for what `hc send` and `hc events` deliver.

# Foreman

Foreman is the Elixir factory runner. The release currently starts and prints its version. It does not drive builds yet. The former Phoenix app lives on the `legacy` branch.

## Build and run the release

Use Elixir 1.19 and Erlang/OTP 28. The project has no external dependencies.

```sh
mix precommit
MIX_ENV=prod mix release foreman
hc run --bg --cwd "$PWD/_build/prod/rel/foreman" env RELEASE_DISTRIBUTION=none bin/foreman start
```

Run `hc read <address>` with the address returned by `hc run`. Expect `foreman 0.1.0 started`. Stop and remove that terminal with `hc kill <address>` and `hc rm <address>`.

See [Herdr probe results](docs/probes.md) for what `hc send` and `hc events` deliver.

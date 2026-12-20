# Foreman runner

- Scope: see `docs/specs/factory-runner.md` in the skills repo for runner behavior and ticket boundaries. The former Phoenix app is on `origin/legacy`.
- Machines: declare transitions with `Foreman.Fsm`. Keep `step/3` pure and return effects as data. Test transitions and compile-time coverage through the public DSL.
- Verify: run `mix precommit` before handing back code. Run the built `foreman` release in Herdr, not the live checkout.
- Command runner: set `HOUSE_GUARD_CHECK_FILE` to pi's `check-file.py` when running guarded commands.
- Herdr: read `docs/probes.md` before relying on `hc send` or `hc events`.
- Tickets: use offline `docket` commands in the main checkout. The runner reads and writes nothing under `~/.config/foreman`.

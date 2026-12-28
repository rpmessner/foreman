# Brief: fm-2hj, slice 5 — connection version 2 and foreman's refusals

Read `~/dev/utils/skills/skills/dispatch/builder.md` first: it is your rule page. Then read `tickets/fm-2hj.md` in the main checkout, the whole ticket with its notes.

## This build
- Ticket: fm-2hj (stays open after this slice; this is one slice of it)
- Coordinator: Herdr terminal t109g
- Worktree: /home/rpmessner/dev/utils/foreman-worktrees/fm-2hj-wire-v2 on feat/fm-2hj-wire-v2
- Main checkout (ticket repo): /home/rpmessner/dev/utils/foreman
- Report: /home/rpmessner/dev/utils/foreman/builds/fm-2hj/report-r5.md

## Goal
Move foreman's side of docket's connection from version 1 to version 2, and make foreman refuse a line from docket it cannot use instead of silently not acknowledging it. Nothing is switched on: the session is still started by nothing, no agent is started and nothing merges.

## Facts the ticket lacks
- Docket merged version 2 as docket PR 658 (ticket docket-583). The wire files at that commit are copied, read-only, at `/var/tmp/ofs/docket-wire-2efa7282/` (`connect.schema.json`, `connect.conversations`, `connect.rs`, `COMMIT` = `2efa72828a76411028ecc1288cda4533bf172933`). They are identical on docket's main. Replace the vendored copies in `priv/docket_connect/` byte for byte and update the provenance file.
- The rules are in `~/dev/utils/docket/docs/specs/foreman.md` on docket's main checkout (read-only; if that checkout is behind, read it with `git -C ~/dev/utils/docket show origin/main:docs/specs/foreman.md`). What the two coordinators agreed:
  - New frame from foreman: `{type: "refusal", id: string or null, line: number or null, reason: "unparseable" | "schema" | "unsupported_version"}`.
  - When the id can be read, the refusal names the id. When it cannot, `line` is the 1-based count of every newline-ended line docket wrote on this connection, including blank and unreadable ones and docket's `hello` and acks. The session already keeps that count.
  - A refusal is not acknowledged and carries no id of its own.
  - `hello` carries version 2. Foreman sends a refusal only to a docket whose `hello` says 2 or more.
  - A refused line is not acknowledged and docket does not send it again on that connection. A refused answer leaves the run waiting; docket delivers it once more after the next `hello`.
  - An unsupported `hello` ends only the connection; runs are kept.
- The recorded conversations gained a fourth one for refusals. All four must replay through the pure step and through the session, as the first three do today.
- Today's behaviour to replace: `Foreman.Connect.step/3` returns a local `invalid` problem and sends nothing for a bad line, and a local `out_of_date` problem plus `:close_connection` for a wrong `hello` version (`lib/foreman/connect.ex`, `lib/foreman/connect/session.ex`). Keep the local problem going to the handler as well; the refusal is the addition.
- The over-long line (more than 1 MiB before a newline) is already counted as one line and reported; it should now be refused as `unparseable` by line number.
- Open points the earlier slices left, in scope only if they fall out of this work: none. Do not add pruning, a real handler, commands or supervisor wiring.
- Nothing a user sees changes. No script may be added to the repo.

## Done when
- `cmp` shows the two vendored files equal to the copies in `/var/tmp/ofs/docket-wire-2efa7282/`.
- Tests cover: all four recorded conversations through `step` and through the session; each refusal reason; id readable and not readable; the line count including blank lines and restarting on reconnect; no refusal sent to a docket that says version 1; a refused answer leaves the run waiting and is applied once when delivered again after the next `hello`.
- The report says what was tested, what was not, and each choice the agreed rules left to you.

# Review: fm-2hj slice 5, `feat/fm-2hj-wire-v2` at `ebf8452` against `76fda4d`

Reviewed by the coordinator (t109g) on 2026-12-28. Read the whole diff under `lib/`; compared the vendored files byte for byte with docket's merged copy (docket PR 658, commit `2efa7282`).

## Standards

No critical or important findings. The refusal is decided in the pure step and returned as a line; the session only supplies the line number.

## Spec

No critical or important findings. Checked against what the two coordinators agreed:

- `hello` carries version 2 (read from the vendored schema).
- A line that is not JSON, not UTF-8 or over 1 MiB is refused as `unparseable` by line number. JSON that fails the schema is refused as `schema`, by id when it has a string id, else by line number.
- A docket that says a version other than 2 gets `unsupported_version` with no id and no line if it says 2 or more, and nothing if it says 1; the connection closes either way and runs are kept.
- No refusal goes out before docket's `hello` has been read. The local problem still reaches the handler.
- A refused answer is not marked handled, so it applies once when docket sends it again after the next `hello`.
- Minor: before docket's `hello` arrives, a bad line gets no refusal (foreman does not yet know docket's version). Docket's first line is its `hello`, so this only matters for a docket that is already broken.

## Risk

No critical or important findings.

- The fact that makes it safe: still nothing starts the session.
- A foreman on version 2 cannot talk to a docket on version 1. The installed docket is still version 1 until its next install; that install must land before foreman is connected to it. Docket's coordinator has said it will tell us.

Findings: Standards 0 critical / 0 important; Spec 0 / 0; Risk 0 / 0.

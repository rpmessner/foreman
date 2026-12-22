# Dispatch hold contracts

`docket hold --list --json` maps ticket IDs directly to hold records. In an unregistered scratch repo, `docket hold T --reason R --json` returned `reason`, `waits_on: "rescope"`, `by`, `at`, `approved_at`, and `owner`. `docket release T --json` returned the JSON string `"T"`. The scratch hold did not appear in the owner's Docket window.

`go-state.py` can exit 4 for an empty Go board and still include `pending_instructions` in stdout. Each entry names a ticket, instruction ID, and `stop` or `ordinary`. The ordinary kind does not distinguish resume from any other owner instruction.

`loop_record.py event T hold` appends a record. It can store `--recovery ADDRESS` but cannot attach an address after the append. Foreman starts recovery after recording the hold and records the returned address in the subsequent `Runner` agent entry.

`closeout.py retire T --keep REASON` exits 2 without exactly one `--step`, `--question`, or `--waits-on` (and refuses `--waits-on owner`). An abandon row with no next ask logs `end` but cannot use this retire form.

## Summary

The runner now follows the table's design and try-it rows (rules 5 and 6): a visible ticket gets mockups and the owner's pick before any product build, and a visible build is tried before it can publish.

```text
select (visibility read from a verified `docket show`; unknown never means "not visible")
  not visible                      -> build
  visible, owner specified look    -> build, brief carries the Specified line
  visible, pick already answered   -> build, brief carries the exact pick line
  visible, no pick                 -> design round (mockups only)

designing
  captures + design pack           -> presenter publishes pinned images
  prototype report, build stopped  -> mockup review
    pass      -> row 7: retire round, write the design question   [stops: held]
    findings  -> design fix round                                 [stops: held]
design_pick
  question open                    -> nothing moves
  owner picked a pictured option   -> briefer gets the pick; prepare, fill, start
  owner asked for another round    -> new mockup round

reviewing (visible build passes)   -> try-it: presenter runs it
trying
  presented, for the current head  -> log publish                 [no writer on this pin: held]
  failed, or for an older head     -> one fix round
writing_pr (visible)               -> publish only with a try-it for the current head
```

- New module `lib/foreman/runner/design.ex`; most of the rest is in `drive.ex` (effects and observations) and `records.ex` (rebuilding the design, pick and try-it states from the loop record).
- A question during a design round pauses it and returns to `designing`; a hold during `designing` or `trying` records that state and resumes there.
- A visible ticket never takes the skip-review row.

Partial: the four places marked "held" stop as recorded holds with one recovery start, because the pinned blueprint or scripts could not do them. Skills has since shipped all four; they arrive with the next pin (fm-0v5.20) and a follow-up build. So no visible build can yet go from select to end.

Tickets: fm-0v5.10

## Evidence

Nothing to try by hand: no repo is set to drive, and the release refuses new selections while the live blueprint is ahead of the pin.

- **Before:** `a granted visible ticket starts mockups, never a product build` stayed `:waiting`; with real-shaped `docket ls` rows the brief lacked `Design round: mockups only`.
  **After:** the launch reaches `designing`, never `building`.
- **Before:** `a prepared brief cannot launch a product build without a Docket visibility classification` reached `:launching`.
  **After:** held; `fill` and `start` are never called.
- **Before:** `a visible review pass starts try-it, then only a current result logs publish` went to `:held`.
  **After:** reviewer, then presenter; publish is logged only for the current head.
- **Before:** `a visible ticket cannot publish from a writer result without a matching try-it` reached `:publishing`.
  **After:** refused; no `closeout.py publish` call.
- **Before (mutation):** changing the hold's return target rebuilt `:building` for holds taken in `designing` and `trying`.
  **After:** each resumes in its own state and survives a restart.
- Built release, two scratch checkpoints: select to the row 7 stop (`AGENT presenter`, `AGENT reviewer`, then a hold), and a recorded pick through `design → build → review → try-it → publish`.
- Suites: 235 tests, 0 failures, twice in parallel and once serial.
- **Gate:** `mix precommit` exit 0 at `b362314`, a tree that already contains main `8d79ab5`.

Not verified: real images in front of the owner, a real design question and pick, a live preview, a visible build through to end. Reviewer note: `drive.ex` was reviewed for which effect runs which script and through its tests, not line by line.

## Merge Danger

**Door:** two-way

**Blast Radius:** contained

Reverting restores a runner that holds on any visible ticket. Nothing runs outside tests until a repo is set to drive. The defect worth knowing about was found and fixed in this branch: visibility was first read from `docket ls`, which does not carry it, and a missing value counted as "not visible"; it is now read from `docket show` and anything but `no`, `yes` or `specified` is refused.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

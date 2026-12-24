#!/usr/bin/env python3
"""Read recorded responses; opt-in scratch repos can exercise real Docket tickets."""
import json
from datetime import datetime, timezone
import os
from pathlib import Path
import re
import sys

name = Path(sys.argv[0]).name
if name == "dispatch.py":
    name, *args = sys.argv[1:]
else:
    args = sys.argv[1:]
key = " ".join([name, *args])
with open("calls", "a", encoding="utf-8") as calls:
    calls.write(key + "\n")
if name == "loop_record.py" and args[:1] == ["runner"]:
    _, ticket, kind, fields = args
    entry = dict(json.loads(fields), kind=kind, at=datetime.now(timezone.utc).isoformat())
    with open(Path("builds", ticket, "loop.md"), "a", encoding="utf-8") as record:
        record.write("- Runner: " + json.dumps(entry) + "\n")
    print(f"{ticket}: runner {kind}")
    sys.exit(0)
if name == "validate_result.py" and args[:1] == ["answerer-packet"]:
    # The packet check has no canned answer: run the real skills validator.
    real = Path(os.environ["FOREMAN_SKILLS_CHECKOUT"], "skills/dispatch/scripts", name)
    os.execvp("python3", ["python3", "-I", str(real), *args])
with open("answers.json", encoding="utf-8") as stream:
    answers = json.load(stream)
if (answers.get("$live_docket_tickets") and name == "docket"
        and args[:1] in (["ls"], ["new"])):
    os.execvp("docket", ["docket", *args])
if answers.get("$hold_fixture"):
    if name == "loop_record.py" and args[:1] == ["event"]:
        _, ticket, event, *flags = args
        options = {key[2:].replace("-", "_"): value
                   for key, value in zip(flags[::2], flags[1::2], strict=True)}
        if event == "hold-recovery":
            if answers.get("$refuse_hold_link"):
                sys.exit("scratch hold-recovery append refused")
            options["hold_index"] = int(options["hold_index"])
        entry = dict(options, kind="event", event=event, at=datetime.now(timezone.utc).isoformat())
        with open(Path("builds", ticket, "loop.md"), "a", encoding="utf-8") as record:
            record.write("- Stage log: " + json.dumps(entry) + "\n")
        print(f"{ticket}: event {event}")
        sys.exit(0)
    if name == "docket" and args[0] in ("hold", "release") and args[1] != "--list":
        ticket = args[1]
        holds = answers["docket hold --list --json"]
        if args[0] == "hold":
            options = args[2:-1]
            hold = {flag[2:].replace("-", "_"): value
                    for flag, value in zip(options[::2], options[1::2], strict=True)}
            holds[ticket] = dict(hold, waits_on=hold.get("waits_on", "rescope"),
                                 by=answers.get("$foreman", "t75"))
        else:
            assert ticket in holds
            del holds[ticket]
        Path("answers.json").write_text(json.dumps(answers), encoding="utf-8")
        print(json.dumps(holds[ticket] if args[0] == "hold" else ticket))
        sys.exit(0)
if (answers.get("$stage_fixture") and name == "loop_record.py" and args[:1] == ["stage"]
        and key not in answers):
    _, ticket, *flags = args
    options = {flag[2:]: value for flag, value in zip(flags[::2], flags[1::2], strict=True)}
    loop = Path("builds", ticket, "loop.md")
    stages = [json.loads(line[len("- Stage log: "):])
              for line in loop.read_text(encoding="utf-8").splitlines()
              if line.startswith("- Stage log: ")]
    previous = [row for row in stages if row.get("kind") == "stage"][-1]["to"]
    entry = dict(options, kind="stage", graph="allowed", at=datetime.now(timezone.utc).isoformat())
    entry["from"] = previous
    with open(loop, "a", encoding="utf-8") as record:
        record.write("- Stage log: " + json.dumps(entry) + "\n")
    print(f"stage {ticket}: {previous} -> {entry['to']}")
    sys.exit(0)
if name == "docket" and args[:1] == ["new"]:
    _, title, *options, output = args
    assert output == "--json"
    options = dict(zip(options[::2], options[1::2], strict=True))
    n = len(answers["docket ls --json"])
    ticket = {"id": f"demo-bug-{n}", "title": title, "type": options["--type"],
              "body": options["--body"], "discovered_from": options["--discovered-from"]}
    answers["docket ls --json"].append(ticket)
    Path("answers.json").write_text(json.dumps(answers), encoding="utf-8")
    print(json.dumps(ticket))
    sys.exit(0)
if name == "loop_record.py" and args[:1] == ["tally"]:
    print(answers["loop_record.py tally"])
    sys.exit(0)
if name == "launch.py" and args[:1] == ["prepare"]:
    build_name = args[args.index("--name") + 1]
    ticket = args[1]
    if not re.fullmatch(re.escape(ticket) + r"-[a-z0-9]+(?:-[a-z0-9]+)*", build_name):
        print("launch: expected build name <ticket id>-<slug> with a lowercase kebab-case slug, "
              f"for example {ticket}-build", file=sys.stderr)
        sys.exit(2)
if name == "instruct.py" and args[:1] == ["status"] and key not in answers:
    # No canned history: skills' real instruct.py reads the stubbed ticket, so the
    # tests keep no copy of the note format.
    import subprocess
    import tempfile
    listed = answers.get("docket ls --json")
    rows = listed if isinstance(listed, list) else []
    row = next((row for row in rows if row.get("id") == args[1]), None)
    if row is None:
        sys.exit("unknown ticket: " + args[1])
    real = Path(os.environ["FOREMAN_SKILLS_CHECKOUT"], "skills/dispatch/scripts", name)
    with tempfile.TemporaryDirectory() as shim:
        Path(shim, "row.json").write_text(json.dumps(row), encoding="utf-8")
        docket = Path(shim, "docket")
        docket.write_text(f"#!/bin/sh\ncat '{shim}/row.json'\n", encoding="utf-8")
        docket.chmod(0o755)
        env = dict(os.environ, PATH=shim + os.pathsep + os.environ["PATH"])
        done = subprocess.run(["python3", "-B", str(real), *args], env=env, check=False)
    sys.exit(done.returncode)
if key not in answers:
    sys.exit("unexpected argv: " + key)
answer = answers[key]
if isinstance(answer, dict) and "$require_contains" in answer:
    path, text = answer["$require_contains"]
    assert text in Path(path).read_text(encoding="utf-8"), f"missing {text!r} in {path}"
if isinstance(answer, dict) and "$write" in answer:
    path, content = answer["$write"]
    Path(path).write_text(content, encoding="utf-8")
    answer = answer["body"]
if isinstance(answer, dict) and "$append" in answer:
    path, content = answer["$append"]
    with open(path, "a", encoding="utf-8") as record:
        record.write(content)
if isinstance(answer, dict) and "$merge_answers" in answer:
    answers.update(answer["$merge_answers"])
    Path("answers.json").write_text(json.dumps(answers), encoding="utf-8")
if isinstance(answer, dict) and "$stderr" in answer:
    print(answer["$stderr"], end="", file=sys.stderr)
if isinstance(answer, dict) and "$raw" in answer:
    print(answer["$raw"], end="")
    sys.exit(answer.get("$exit", 0))
if isinstance(answer, dict) and "$exit" in answer:
    print(json.dumps(answer["body"]))
    sys.exit(answer["$exit"])
print(json.dumps(answer))

#!/usr/bin/env python3
"""Read one recorded response for each exact argv; never invoke real tools."""
import json
import os
from pathlib import Path
import sys

name = Path(sys.argv[0]).name
if name == "dispatch.py":
    name, *args = sys.argv[1:]
else:
    args = sys.argv[1:]
key = " ".join([name, *args])
with open("calls", "a", encoding="utf-8") as calls:
    calls.write(key + "\n")
with open("answers.json", encoding="utf-8") as stream:
    answers = json.load(stream)
if key not in answers:
    sys.exit("unexpected argv: " + key)
answer = answers[key]
if isinstance(answer, dict) and "$write" in answer:
    path, content = answer["$write"]
    Path(path).write_text(content, encoding="utf-8")
    answer = answer["body"]
if isinstance(answer, dict) and "$exit" in answer:
    print(json.dumps(answer["body"]))
    sys.exit(answer["$exit"])
print(json.dumps(answer))

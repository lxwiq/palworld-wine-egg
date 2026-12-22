#!/usr/bin/env python3
"""Assemble egg-palworld-wine.json from src/. `--check` fails if the egg is out of date."""
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).parent
EGG = ROOT / "egg-palworld-wine.json"


def one_line(text):
    lines = (line.strip() for line in text.splitlines())
    joined = " ".join(line for line in lines if line and not line.startswith("#"))
    # The entrypoint turns every "}}" into "}", so only {{VARIABLE}} may contain one.
    rest = joined.replace("{{", "\0").split("\0")
    if any(part.count("}}") > (1 if i else 0) for i, part in enumerate(rest)):
        sys.exit("src/startup.sh: stray '}}'")
    return joined


egg = json.loads(EGG.read_text())
egg["startup"] = one_line((ROOT / "src/startup.sh").read_text())
egg["scripts"]["installation"]["script"] = (ROOT / "src/install.sh").read_text()
output = json.dumps(egg, indent=4, ensure_ascii=False) + "\n"

if "--check" in sys.argv:
    sys.exit(0 if EGG.read_text() == output else "egg-palworld-wine.json is out of date: run ./build.py")
EGG.write_text(output)

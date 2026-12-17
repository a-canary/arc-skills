#!/usr/bin/env python3
"""Test that all agent mode declarations are consistent and parseable."""
import os
import re
import sys
from pathlib import Path

# Skills left this repo; read the skills home (SKILLS_DIR, default ~/.claude/skills).
SKILLS_DIR = Path(os.environ.get("SKILLS_DIR", Path.home() / ".claude" / "skills"))
expected = {
    "director": ["director/SKILL.md", "director/sys_director.md"],
    "driver": ["driver/SKILL.md", "driver/sys_driver.md"],
    "worker": ["task/SKILL.md"],
}

failures = []
for mode, files in expected.items():
    for rel in files:
        p = SKILLS_DIR / rel
        if not p.exists():
            failures.append(f"missing: {rel}")
            continue
        text = p.read_text()
        if not re.search(rf"^MODE:\s*{mode}$", text, re.MULTILINE):
            failures.append(f"no 'MODE: {mode}' declaration in {rel}")

if failures:
    for f in failures:
        print(f"FAIL: {f}", file=sys.stderr)
    sys.exit(1)
print("all mode declarations present and consistent")

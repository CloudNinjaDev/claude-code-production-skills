#!/usr/bin/env python3
"""Validate every skills/*/SKILL.md and commands/*.md has well-formed frontmatter."""
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent
FM = re.compile(r"\A---\n(.*?)\n---\n", re.S)
errors: list[str] = []


def frontmatter(path: pathlib.Path) -> dict[str, str]:
    m = FM.match(path.read_text(encoding="utf-8"))
    if not m:
        errors.append(f"{path.relative_to(ROOT)}: missing YAML frontmatter")
        return {}
    out = {}
    for line in m.group(1).splitlines():
        if ":" in line and not line.startswith(" "):
            k, v = line.split(":", 1)
            out[k.strip()] = v.strip()
    return out


for skill in sorted((ROOT / "skills").glob("*/SKILL.md")):
    fm = frontmatter(skill)
    rel = skill.relative_to(ROOT)
    if fm and fm.get("name") != skill.parent.name:
        errors.append(f"{rel}: name '{fm.get('name')}' must match folder '{skill.parent.name}'")
    if fm and len(fm.get("description", "")) < 40:
        errors.append(f"{rel}: description missing or too short (<40 chars)")
    if fm and len(fm.get("description", "")) > 1024:
        errors.append(f"{rel}: description longer than 1024 chars")

for cmd in sorted((ROOT / "commands").glob("*.md")):
    fm = frontmatter(cmd)
    if fm and not fm.get("description"):
        errors.append(f"{cmd.relative_to(ROOT)}: missing description")

for manifest in (ROOT / ".claude-plugin").glob("*.json"):
    try:
        json.loads(manifest.read_text(encoding="utf-8"))
    except json.JSONDecodeError as e:
        errors.append(f"{manifest.relative_to(ROOT)}: invalid JSON ({e})")

if errors:
    print("\n".join(errors))
    sys.exit(1)
print(f"OK: {len(list((ROOT / 'skills').glob('*/SKILL.md')))} skills, "
      f"{len(list((ROOT / 'commands').glob('*.md')))} commands validated")

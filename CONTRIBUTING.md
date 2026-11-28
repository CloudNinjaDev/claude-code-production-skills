# Contributing

New skills and improvements are welcome.

## Add a skill

1. Create `skills/<skill-name>/SKILL.md` (lowercase, kebab-case folder name).
2. Start it with frontmatter:
   ```yaml
   ---
   name: <skill-name>            # must match the folder name
   description: <what it covers + when an agent should use it, 40-1024 chars>
   ---
   ```
3. Write for an agent, not a human tutorial: concrete patterns, copy-pasteable code,
   explicit "do / don't" rules, and production concerns (security, errors, performance).
4. Run `python3 validate.py` and open a PR.

## Guidelines

- Prefer current stable versions and say which version a pattern targets.
- No secrets, real keys, or company-internal details in examples.
- Keep each skill focused; split it if it grows past ~600 lines.

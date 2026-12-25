# Cline rules (armada-tools)

The canonical instructions for agents are in [`AGENTS.md`](../AGENTS.md) at the repo
root — read it first. Cline-specific notes:

- The reusable skills live in `.clinerules/skills/<name>/SKILL.md`; load the relevant
  one before starting a task (the table in `AGENTS.md` maps tasks to skills).
- `.kilo` is a symlink to `.clinerules`, so the same rules and skills are visible to
  Kilo/other `.clinerules` readers. `CLAUDE.md` and `.github/copilot-instructions.md`
  are symlinks to `AGENTS.md` (the cross-agent `AGENTS.md` convention).
- Environment rules (devcontainer, permissions, device safety) are in
  [`environment-rules.md`](environment-rules.md); privacy rules in
  [`privacy-rules.md`](privacy-rules.md).
- Workflow state is a short, current note in [`activeContext.md`](activeContext.md)
  and [`projectbrief.md`](projectbrief.md) — keep them compact and current; the
  long-form knowledge lives in the skills and `docs/`.

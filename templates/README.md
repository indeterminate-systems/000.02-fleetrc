# Templates

Starting points for files that live inside a session, not in the environment settings.

- `claude/settings.json`: a SessionStart hook that prints `fleetrc status`, so a role with a missing
  secret shows up at the start of every session. Copy it to a repo's `.claude/settings.json`.
- `claude/CLAUDE.md`: what a cloud session should know about fleetrc. Copy or `@`-import it from a
  repo's CLAUDE.md.

Nothing here is installed automatically.

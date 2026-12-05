# ADR 0002: Integrate agents only through ACP; agents perform writes
- **Status:** Accepted (2026-12-05)
- **Decision:** Polyglot talks to every agent through the Agent Client Protocol over stdio. Agents read/write files and run commands with their own tools; Polyglot shows tool calls, diffs, and permission prompts. Polyglot does not advertise ACP `fs/*` or `terminal/*` client capabilities. Agent-specific `_meta` extensions are optional extras.
- **Why:** One integration covers agy, Gemini CLI, Codex, and future agents; it uses each agent's official login and stays within its terms of use.

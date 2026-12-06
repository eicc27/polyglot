# Changelog

All notable changes to Polyglot are documented in this file.

## [0.3.0-pre.1] — 2026-12-06

First multi-provider pre-release completing **M0–M3** (Foundations, Talk, Act, and Polyglot).

### Added
- **Multi-provider ACP Workbench:** Unified `AgentAdapter` supporting **Google Antigravity** (`agy acp`), **OpenAI Codex** (`@agentclientprotocol/codex-acp`), and **Custom ACP** servers with locally cached `configOptions`, slash commands, and tier badges.
- **Per-Provider Session Affinity & In-Thread Relay:** Switch between providers mid-conversation (`Antigravity ↔ Codex`) while preserving each provider's native ACP session in SQLite (`session_provider_sessions`). Returning to a provider natively resumes its original ACP session (`session/resume` / `session/load`) and replays only delta updates from other providers (upgrading automatically to a full summary if native resume fails).
- **1-Click `Fork & Review`:** Branch a linked child review session onto another provider/model with an editable review prompt and current workspace diffs.
- **WAL SQLite Persistence & Folderless Sessions:** Cold-restored session history (`0` background agent processes at startup), workspace grouping, pinning, and folderless general-chat sessions with isolated scratch cwd.
- **Interactive Approvals & Questions:** Docked `ApprovalBar` (`session/request_permission`) and `QuestionPromptCard` supporting Antigravity `ask_question`, ACP `elicitation/create` (`form` and `url`), and Codex inline `genui` multi-select prompts with inline `Other` free-text input and explicit `Decline` / `Cancel` actions.
- **First-Class `/goal` Mode & Enhanced Composer:** Active `Goal mode` composer pill (preventing empty `/goal` runs), `GOAL` prompt badges, hidden HTML comment stripping (`<!-- GOAL_COMPLETE -->` / `<!-- GOAL_CANCELLED -->` rendered as clean status pills), slash-command argument hints, Catppuccin `@` workspace picker, and keyboard auto-scroll + key-repeat on all popovers and Command Palette.
- **Usage & Quotas:** Zero-token 5-hour and weekly quota bars in both `Settings → Usage` and `Right Context Panel → Usage` (`Ctrl+4`) with 5-minute SQLite caching.
- **Loopback Plan MCP Server:** Built-in local HTTP MCP server (`PolyglotPlanMcpServer`) so Codex and other HTTP-MCP ACP agents stream live checklist updates into the Plan tab and title-bar pill.
- **Per-Agent Authentication:** ACP `authenticate`, `logout`, Codex browser/device-code OAuth (`url` elicitation with native OS browser launch), and masked API key entry.
- **Aerospace Theme & Brand Polish:** Light (*Flight Manual*) and Dark (*Deep Field*) themes with 5 status-safe accent presets (`Supernova`, `Kapton Gold`, `NASA Orbit`, `Ion Cyan`, `Nebula Violet`) and fixed-brand provider icons.
- **Cross-Platform Release Packaging:** GitHub Actions release workflow producing Windows x64 `.zip` and ad-hoc-signed macOS `.dmg` (App Sandbox disabled) pre-release artifacts.

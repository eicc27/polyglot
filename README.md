# Polyglot

A native, cross-platform desktop client for **ACP (Agent Client Protocol)** coding agents. Built in Flutter with a pure-Dart ACP protocol layer, WAL-mode SQLite persistence, and a calm Aerospace Flight-Manual UI.

> **Status:** `v0.3.0-pre.1` (M3 Polyglot pre-release).
> See [docs/ROADMAP.md](docs/ROADMAP.md), [docs/plans/m4-roadmap-map.md](docs/plans/m4-roadmap-map.md), and [CHANGELOG.md](CHANGELOG.md).

## Highlights (`v0.3.0-pre.1`)

- **Multi-provider ACP workbench:** First-class support for **Google Antigravity** (`agy acp`), **OpenAI Codex** (`@agentclientprotocol/codex-acp`), and any **Custom ACP** server.
- **In-thread provider relay & session affinity:** Switch between Antigravity and Codex mid-conversation; Polyglot persists per-provider native ACP session IDs in SQLite, resumes each provider's original session on return (`session/resume` / `session/load`), and replays only delta updates from other providers (with automatic full-handoff fallback).
- **1-click `Fork & Review`:** Branch a linked child review session onto another provider/model with an editable review brief and current diffs.
- **Interactive approvals & questions:** Border-diet `ApprovalBar` above the composer (`session/request_permission`), plus interactive `QuestionPromptCard` for Antigravity `ask_question`, ACP `elicitation/create` (`form` / `url`), and Codex multi-select prompts (`Other` inline input + explicit `Decline` / `Cancel`).
- **First-class `/goal` mode & slash commands:** Autonomous `/goal` composer pill with clean `Goal completed` / `Goal cancelled` status badges, hidden HTML comment stripping, argument hints, and keyboard-scrollable `/` and `@` workspace pickers.
- **Live Plan, Review, Changes & Usage:** Right Context Panel (`Review | Plan | Changes | Usage | Log`), built-in local loopback `PolyglotPlanMcpServer` for Codex/ACP plan streaming, and zero-token 5-hour / weekly quota tracking in both Settings and the Context Panel.
- **Local-first & zero idle overhead:** WAL-mode SQLite (`polyglot.db`) with cold-restored sessions (`0` background agent processes at launch) and folderless general-chat sessions.

## Architecture

- **Pure-Dart ACP package (`packages/acp/`):** NDJSON JSON-RPC 2.0 transport, typed session updates, permissions, auth, and form/URL elicitations with zero Flutter imports.
- **Flutter desktop host (`app/`):** Layered `infra/` → `agents/` → `session/` → `services/` → `ui/` architecture with plain Flutter state (`ChangeNotifier` / `ValueNotifier`). See [docs/architecture.md](docs/architecture.md) and [docs/UI_SPEC.md](docs/UI_SPEC.md).
- **Godot pet runtime (`pet_runtime/`):** Optional separate process (planned for **M5**) fed by Polyglot's internal agent-state event bus so the core app stays lightweight with ~0% idle CPU.

## Folder Layout

```text
polyglot/
├── packages/acp/     # Pure-Dart ACP JSON-RPC 2.0 transport & protocol models
├── app/              # Flutter desktop app (Windows / macOS / Linux, package: polyglot)
├── docs/             # Architecture, UI spec, roadmap, ADRs, and milestone plans
├── pet_runtime/      # Minimal Godot 4 scaffold for M5 optional pet runtime
└── plugins/          # Future M5 data-only plugin bundles
```

## Toolchain & Prerequisites

| Tool | Version / Notes |
| :--- | :--- |
| **Flutter** | Stable `3.50+` (Dart `3.14+`) |
| **Antigravity CLI (`agy`)** | `1.5+` (optional; auto-detected) |
| **Codex ACP (`npx`)** | `@agentclientprotocol/codex-acp` (optional; browser/device-code OAuth or API key) |
| **Windows** | Enable Windows Developer Mode (needed for Flutter desktop plugins) |
| **macOS** | Pre-release `.dmg` builds are ad-hoc signed with App Sandbox disabled; run `xattr -dr com.apple.quarantine /Applications/polyglot.app` after copying |

## Running & Building

```powershell
# 1. Verify pure-Dart ACP package
cd packages/acp
dart pub get
dart analyze --fatal-infos
dart test

# 2. Run or build the Flutter desktop app
cd ../../app
flutter pub get
flutter analyze
flutter test
flutter run -d windows        # or -d macos
flutter build windows --release
```

## License

Licensed under the [Apache License, Version 2.0](LICENSE).

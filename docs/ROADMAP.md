# Polyglot Roadmap

Personal, native desktop client for ACP (Agent Client Protocol) coding agents.
**Order:** solid agent-agnostic core first (chat + agent writes), plugins later.

## Decisions
| Topic | Decision |
| :--- | :--- |
| Scope | Personal use only. No public releases, notarization, or auto-update. |
| Platforms | Windows + macOS (tier 1). Linux scaffold kept, untested. |
| Agents | agy (`agy acp`) → Gemini CLI → Codex (via ACP adapter). |
| File writes | Agents write with their own tools; Polyglot shows tool calls, diffs, and permission prompts. Polyglot does not advertise ACP `fs/*` or `terminal/*` client capabilities. |
| Tracking | This file (checkboxes). No GitHub issues/projects for now. |
| Plugins | Start at M5. Only the internal agent-state event bus is built early (M1). |

## Principles
1. **Agent-agnostic:** standard ACP only; agent-specific `_meta` extras are optional.
2. **Native & fast:** startup < 1 s, ~0% idle CPU, smooth long transcripts.
3. **User in control:** every edit and command is visible and approvable.
4. **Reviewable code:** small files, plain Dart, tests per feature, one branch per feature.
5. **Plugins are add-ons:** the core never depends on a plugin.

## M0: Foundations
- [ ] CI (GitHub Actions): `flutter analyze`, `flutter test`, `flutter build` on Windows + macOS
- [ ] Stricter lints in `analysis_options.yaml` (`strict-casts`, `strict-raw-types`, `strict-inference`)
- [ ] `docs/architecture.md` + ADRs (`docs/adr/0001-flutter-godot.md`, `0002-acp-only.md`)
- [ ] Contribution notes for future me (branch per feature, conventional commits)

**Done when:** CI is green on Windows + macOS.

## M1: Talk (v0.1)
- [ ] Pick a workspace folder and connect (`initialize`, `session/new`)
- [ ] Connection/auth status with a clear fix message (`authMethods`, auth errors)
- [ ] Streaming markdown replies with code highlighting + copy (`agent_message_chunk`)
- [ ] Collapsible "thinking" blocks (`agent_thought_chunk`)
- [ ] Stop button (`session/cancel`)
- [ ] Model picker (models returned by `session/new`)
- [ ] Multiline input (Enter sends, Shift+Enter adds a newline) with Chinese IME QA
- [ ] Settings: agent executable path, default workspace
- [ ] Engineering: typed ACP layer + fake-agent tests; **agent profiles** (`id, name, command, args, env`); **agent-state event bus**; agent stderr log panel

**Done when:** a full day of real work with agy is comfortable.

## M2: Act (v0.2)
- [ ] Tool call cards: kind, status, expandable output (`tool_call`, `tool_call_update`)
- [ ] Diff viewer for edits (tool-call `diff` content)
- [ ] Permission prompts showing the diff/command before approval (`session/request_permission`)
- [ ] Plan/todo view (`plan`)
- [ ] Terminal output in tool cards (tool-call `terminal` content, ANSI colors)
- [ ] "Files changed this session" panel (reveal in folder / open in editor)
- [ ] Agent modes when offered (`current_mode_update`, set mode)

**Done when:** an agent implements a small feature in a real repo and every change is reviewable in the UI.

## M3: Polyglot (v0.3)
- [ ] Agent profiles UI with presets: agy, Gemini CLI, Codex (ACP adapter); verify exact launch commands when implementing
- [ ] Capability-aware UI (hide features an agent doesn't support)
- [ ] Per-agent auth flows (ACP `authenticate`)
- [ ] Multiple parallel sessions (tabs/sidebar)
- [ ] History: local transcript store + agent `session/list` / `load` / `resume` when supported
- [ ] Slash commands (`available_commands_update`) with autocomplete
- [ ] @-mentions for files/folders (resource links / embedded context)
- [ ] Image attachments when supported
- [ ] Per-agent smoke test script (connect → prompt → edit → permission)

**Done when:** the same task runs on agy, Gemini CLI, and Codex by switching profiles only.

## M4: Personal v1.0
- [ ] Command palette, keyboard shortcuts, themes, transcript search, export to markdown
- [ ] English + 简体中文 UI; CJK font/IME QA
- [ ] Performance budgets: startup < 1 s, idle CPU ≈ 0%, 10k-message transcript at 60 fps
- [ ] Agent crash recovery/reconnect, local logs, "copy diagnostics"
- [ ] macOS: `scripts/build_macos_dmg.sh` (release build, ad-hoc signed, App Sandbox disabled, `hdiutil` DMG)
- [ ] Windows: release build zipped by a script
- [ ] Optional: CI uploads unsigned DMG/zip as workflow artifacts (clear quarantine with `xattr -dr com.apple.quarantine`)

**Done when:** Polyglot is my daily driver on both Windows and macOS.

## M5: Peripherals (v1.x)
- [ ] Plugin spec v1: data-only plugins (`manifest.json` + assets), versioned localhost event protocol
- [ ] Godot pet runtime: transparent desktop pet reacting to agent state (sample Fox)
- [ ] Preview plugins: images, markdown, glTF/3D
- [ ] Plugin manager UI (enable/disable, settings)
- [ ] Later: scripted/sandboxed plugins

## Out of scope
Hosting models, being a full code editor, mobile/web builds, cloud sync, public distribution.

## Risks
| Risk | Mitigation |
| :--- | :--- |
| ACP spec changes | Pin protocol version, isolated ACP layer, per-agent smoke tests |
| Agent quirks/extensions | Capability-aware UI; `_meta` optional |
| Long transcripts slow | Virtualized list, incremental markdown, perf tests |
| macOS GUI apps lack shell PATH | Auto-detect agent paths + settings override |
| Flaky network (CN) | Mirrors, clear error messages |

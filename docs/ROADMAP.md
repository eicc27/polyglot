# Polyglot Roadmap

Personal, native desktop client for ACP (Agent Client Protocol) coding agents.
**Order:** solid agent-agnostic core first (chat + agent writes), plugins later.
UI decisions live in [UI_SPEC.md](UI_SPEC.md).

## Decisions
| Topic | Decision |
| :--- | :--- |
| Scope | Personal use only. No public releases, notarization, or auto-update. |
| Platforms | Windows + macOS (tier 1). Linux scaffold kept, untested. |
| Agents | agy (`agy acp`) → Gemini CLI → Codex (via ACP adapter). |
| File writes | Agents write with their own tools; Polyglot shows tool calls, diffs, and permission prompts. Polyglot does not advertise ACP `fs/*` or `terminal/*` client capabilities. |
| CI / builds | GitHub Actions on Windows + macOS. macOS DMG and Windows zip are produced by CI workflows as downloadable artifacts. |
| Tracking | This file (checkboxes). No GitHub issues/projects for now. |
| UI | Progressive exposure: Linear/Raycast first sight, Zed depth, playful fail-open garnish later. See UI_SPEC.md. |
| Architecture | Layered (see [architecture.md](architecture.md)); plain Flutter state; pure-Dart `packages/acp`. |
| Remote control | M1: experiment with agy's built-in remote-control on ACP sessions. M6: Polyglot-native remote for all agents. |
| Plugins | Start at M5. Only the internal agent-state event bus is built early (M1). |

## Principles
1. **Agent-agnostic:** standard ACP only; agent-specific `_meta` extras are optional.
2. **Native & fast:** startup < 1 s, ~0% idle CPU, smooth long transcripts.
3. **User in control:** every edit and command is visible and approvable.
4. **Reviewable code:** small files, plain Dart, tests only for stable contracts ([ADR 0004](adr/0004-testing-policy.md)), one branch per feature.
5. **Plugins are add-ons:** the core never depends on a plugin.

## M0: Foundations
- [x] CI (GitHub Actions): `flutter analyze`, `flutter test`, `flutter build` on Windows + macOS
- [x] Stricter lints in `analysis_options.yaml` (`strict-casts`, `strict-raw-types`, `strict-inference`)
- [x] `docs/architecture.md` + ADRs (`docs/adr/0001-flutter-host-godot-pets.md`, `0002-acp-only.md`, `0003-layering-and-state.md`, `0004-testing-policy.md`)
- [x] Contribution notes for future me (branch per feature, conventional commits)
- [x] Enable Windows Developer Mode (user action; needed for native Flutter plugins)

**Done when:** CI is green on Windows + macOS.

## M1: Talk (v0.1)
- [x] App shell: integrated title bar, collapsible sidebar/context-panel frames, light/dark + accent theme, motion baseline
- [x] Empty state: prominent hero composer with `[workspace ▾]` dropdown (recent workspaces + folder picker)
- [x] First-run / agent auto-detection slim bottom status strip (`agy` detection + sign-in status; expands only on error)
- [x] Connect to the agent in a workspace (`initialize`, `session/new`); auth errors with fix hints
- [x] Document-style transcript: streaming markdown, code highlighting + copy (`agent_message_chunk`)
- [x] Collapsible "Thought for Ns" rows (`agent_thought_chunk`)
- [ ] Composer: multiline, CJK IME QA *(IME composing guard implemented; manual live QA pending)*, [agent · model] + thinking effort (`thought_level`) chips (from `session/new` `configOptions`), Stop replaces Send (`session/cancel`)
- [x] Basic ⌘K / Ctrl+K command palette + default shortcuts
- [x] Log tab (agent stderr / protocol)
- [x] Settings: agent executable path, default workspace, accent color
- [x] Engineering: typed ACP layer in `packages/acp` with fixture tests from recorded agent traffic; **agent profiles** (`id, name, command, args, env`); **agent-state event bus**
- [x] Spike: agy `remote-control` with ACP sessions — tested with `agy 1.5.25`: `agy acp` keeps its own remote-control toggle off (no `--remote-control` / `/remote-control`), while the separate `agy remote-control` daemon only shares saved conversations on disk (no live sync back into an open ACP process). Skipped Settings toggle; defer live remote control to M6.

**Done when:** a full day of real work with agy is comfortable.

## M2: Act (v0.2)
- [x] One-line tool summary rows that expand into dense details (`tool_call`, `tool_call_update`)
- [x] Approval bar above the composer with compact diff/command and shortcuts (`session/request_permission`)
- [x] Review tab: full diff viewer (tool-call `diff` content)
- [x] Plan tab + title-bar plan pill (`plan`)
- [x] Changes tab: files touched this session (reveal in folder / open in editor)
- [x] Terminal output inside tool rows (tool-call `terminal` content, ANSI colors)
- [x] Mode chip when the agent offers modes (`current_mode_update`, set mode)
- [x] OS notifications when approval is needed and the window is unfocused

**Done when:** an agent implements a small feature in a real repo and every change is reviewable in the UI.

## M3: Polyglot (v0.3)
- [ ] Agent profiles UI with presets: agy, Gemini CLI, Codex (ACP adapter); verify exact launch commands when implementing
- [ ] Empty state: cache per-agent `configOptions` locally so Model, Reasoning Effort, and Mode can be selected alongside the Agent before sending the first prompt (without eagerly spawning an idle agent)
- [ ] Agents card detects all three agents
- [ ] Capability-aware UI (hide features an agent doesn't support)
- [ ] Per-agent auth flows (ACP `authenticate`)
- [ ] Sessions sidebar: grouped by workspace, pinned, live status dots; multiple parallel sessions
- [ ] History: local transcript store + agent `session/list` / `load` / `resume` when supported
- [ ] `/` slash-command picker (`available_commands_update`) and `@` file/folder picker (resource links / embedded context)
- [ ] Attachments (drag/paste images) when supported
- [ ] Per-agent smoke test script (connect → prompt → edit → permission)

**Done when:** the same task runs on agy, Gemini CLI, and Codex by switching profiles only.

## M4: Personal v1.0
- [ ] Quick-prompt window (global hotkey; sends to the most recent session, streams inline, expand to main window)
- [ ] Shortcut rebinding, full command palette, transcript search, export to markdown
- [ ] English + 简体中文 UI; CJK font/IME QA
- [ ] Performance budgets: startup < 1 s, idle CPU ≈ 0%, 10k-message transcript at 60 fps
- [ ] Agent crash recovery/reconnect, local logs, "copy diagnostics"
- [ ] CI workflow: macOS release build, ad-hoc signed, App Sandbox disabled, packaged as DMG artifact (clear quarantine with `xattr -dr com.apple.quarantine`)
- [ ] CI workflow: Windows release build zipped as artifact

**Done when:** Polyglot is my daily driver on both Windows and macOS.

## M5: Peripherals (v1.x)
- [ ] Independent deep-space atmosphere & custom icon layer (self-rendering, fail-open, isolated behind UI; customizable starfield/supernova backgrounds + swappable icon packs; static at idle to keep ~0% idle CPU)
- [ ] Playful fail-open layer (toggleable character/motion garnish)
- [ ] Plugin spec v1: data-only plugins (`manifest.json` + assets), versioned localhost event protocol
- [ ] Godot pet runtime: transparent desktop pet reacting to agent state (sample Fox)
- [ ] Preview plugins: images, markdown, glTF/3D
- [ ] Plugin manager UI (enable/disable, settings)
- [ ] Later: scripted/sandboxed plugins

## M6: Remote (v1.x)
Polyglot-native remote control for **all** agents (can be scheduled before M5 if needed).
- [ ] Small phone-friendly web companion (PWA) served by Polyglot, reachable only over a private network (e.g. Tailscale) with a pairing code
- [ ] Mirror sessions, stream transcripts, answer approval prompts, send prompts
- [ ] Push/OS notifications for approvals and finished turns
- [ ] Built on the session layer + command registry (no UI coupling)

## Out of scope
Hosting models, being a full code editor, mobile/web builds, cloud sync, public distribution.

## Risks
| Risk | Mitigation |
| :--- | :--- |
| ACP spec changes | Pin protocol version, isolated ACP layer, per-agent smoke tests |
| Agent quirks/extensions | Capability-aware UI; `_meta` optional |
| Long transcripts slow | Virtualized list, incremental markdown, perf tests |
| macOS GUI apps lack shell PATH | Auto-detect agent paths + settings override |
| Native plugin packages need Windows Developer Mode | User enables it once (M0) |
| Remote control exposure | Private network only, pairing code, no public endpoints |
| Flaky network (CN) | Mirrors, clear error messages |

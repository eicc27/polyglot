# Polyglot UI Spec (v1)

Decided in a design interview on 2026-12-05. This is the source of truth for UI work; change it via a commit when decisions change.

## Design philosophy: progressive exposure
| Layer | Reference | Rule |
| :--- | :--- | :--- |
| **First sight** | Linear / Raycast | Calm, minimal, polished. Everything reachable within **one click** or the command palette. |
| **Depth & interaction** | Zed agent panel | Dense details on demand, keyboard-first, nothing hidden from power use. |
| **Garnish** | Playful / expressive | Separate, **fail-open** layer (toggleable, never blocks input, never the only place information appears). Designed later (M5). |

## Window layout
```
┌──────────────────────────────────────────────────────────────┐
│ ● ● ●  [≡]  Session title            [plan 3/7]   [⌘K]  [◧] │  ← integrated title bar
├────────────┬────────────────────────────────┬────────────────┤
│ Sessions   │                                │ Review │ Plan  │
│ (collapsed │     Transcript (document)      │ Changes│ Log   │
│ by default)│                                │ (collapsed by  │
│            │                                │  default)      │
│            ├────────────────────────────────┤                │
│            │ [approval bar, when needed]    │                │
│            │ ┌────────────────────────────┐ │                │
│            │ │ Composer                   │ │                │
│            │ └────────────────────────────┘ │                │
│            │ [agent · model] [mode] [ws]    │                │
└────────────┴────────────────────────────────┴────────────────┘
```
- **Center:** focused chat column. Sidebar (left) and context panel (right) are collapsed by default, each one click / one shortcut away.
- **Quick-prompt window** (M4): global hotkey (e.g. Alt+Space / ⌥Space) opens a small floating window. It sends to the **most recent session** and streams the answer inline; ↵/⌘↵ "Expand" opens it in the main window.

## Components
### Title bar
- Custom integrated title bar: content reaches the top edge, with native traffic lights (macOS) / caption buttons (Windows).
- Contains: sidebar toggle, session title, plan progress pill (e.g. `3/7`, opens the Plan tab), palette button, context-panel toggle.

### Transcript (document style)
- No bubbles. User prompts are subtle cards; agent output is full-width prose (markdown, code blocks with copy).
- Agent work collapses into **one-line summary rows** that expand inline: `Thought for 4s`, `Edited 3 files, ran 2 commands`.
- Expanded rows are dense (Zed-like): tool kind, status, output, compact diffs.

### Approval bar (permission prompts)
- Docked directly **above the composer**.
- Shows the command or a compact diff, plus the agent's options as buttons with shortcuts (⌘↵ / Ctrl+↵ allow, Esc reject).
- "View full diff" opens the **Review** tab in the context panel.
- OS notification when the window is unfocused.

### Composer
- Multiline (Enter sends, Shift+Enter adds a newline), good CJK IME behavior.
- One quiet chip row underneath: **[agent · model] [mode] [workspace]**; each chip opens a small picker.
- `/` opens the agent's slash commands, `@` mentions files/folders; drag/paste attachments.
- **Stop replaces Send** while the agent is working.

### Sessions sidebar (collapsed by default)
- Grouped by **workspace** (project folder); pinned sessions on top.
- Row: title, agent icon, live status dot (running / needs approval / done / error).

### Context panel (collapsed by default)
- Tabs: **Review** (diffs) | **Plan** | **Changes** (files touched) | **Log** (agent stderr / protocol).
- **Never opens by itself**; only on click, shortcut, the plan pill, or "view full diff".

### Empty state & first run
- Centered composer (launcher-like) with workspace picker and the 3 most recent workspaces underneath.
- First launch only: an **Agents card** that auto-detects installed agents (agy / Gemini CLI / Codex) and sign-in status, with fix buttons. No multi-step wizard.

## Keyboard (all rebindable in M4)
| Action | macOS | Windows |
| :--- | :--- | :--- |
| Command palette (actions, sessions, workspaces) | ⌘K | Ctrl+K |
| New session | ⌘N | Ctrl+N |
| Toggle sidebar | ⌘B | Ctrl+B |
| Toggle context panel | ⌘J | Ctrl+J |
| Stop agent | ⌘. | Ctrl+. |
| Focus composer | ⌘L | Ctrl+L |
| Approve / Reject | ⌘↵ / Esc | Ctrl+↵ / Esc |

## Visual style
- Follows the system light/dark setting; **both themes designed equally**.
- Neutral greys + **one user-selectable accent color**.
- Fonts: Inter-style UI font, JetBrains-Mono-style code font (bundled; verify licenses when added).
- Generous whitespace on first view; compact density inside expanded details.

## Motion
- Subtle baseline: 120–200 ms ease-out for panels/expansions, gentle fade-in of streamed text, animated status dots.
- Honors the OS "reduce motion" setting.
- Playful/character motion belongs to the later fail-open layer.

## Milestone mapping
| Milestone | UI delivered |
| :--- | :--- |
| **M1** | App shell (integrated title bar, collapsible sidebar/panel frames), empty state + Agents card (agy only), document transcript with thinking rows, composer with [agent · model] chip + Stop, basic ⌘K palette, light/dark + accent, Log tab |
| **M2** | Tool summary rows, approval bar, Review / Plan / Changes tabs, plan pill, mode chip, OS notifications |
| **M3** | Sidebar grouped by workspace with status dots, `@` and `/` pickers, attachments, multi-agent chip |
| **M4** | Quick-prompt window (global hotkey), shortcut rebinding, polish |
| **M5** | Playful fail-open layer, pets/previews |

## Technical notes
- Integrated title bar, notifications and the global hotkey need **native Flutter plugin packages** (candidates: `window_manager`, a local-notifications package, `hotkey_manager`; choose and verify during each milestone's plan).
- On Windows, native plugins require **Developer Mode** (Settings → System → For developers), which the user will enable once.

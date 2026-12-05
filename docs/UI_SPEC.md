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
- Prominent centered **hero composer** (tall, elevated focal point) with a single `[workspace ▾]` chip whose dropdown holds the 3 most recent workspaces + "Open folder…" (no verbose project list cluttering the canvas).
- First-run / agent auto-detection lives in a **slim quiet bottom status strip** (subordinate to the composer) showing installed agent + sign-in status (`agy` in M1; all three in M3). It stays one line when healthy and expands into an actionable callout with fix hints only when sign-in or installation is needed. No multi-step wizard.

## Keyboard (all rebindable in M4)
| Action | macOS | Windows |
| :--- | :--- | :--- |
| Command palette (actions, sessions, workspaces) | ⌘K | Ctrl+K |
| New session | ⌘N | Ctrl+N |
| Toggle sidebar | ⌘B | Ctrl+B |
| Toggle context panel | ⌘J | Ctrl+J |
| Stop agent | ⌘. | Ctrl+. |
| Focus composer | ⌘L | Ctrl+L |
| Approve once / Allow in workspace / Reject | ↵ / ⌘↵ / Esc | Enter / Ctrl+↵ / Esc |

## Visual style (Aerospace / Flight Manual)
- Follows the system light/dark setting; **both themes designed equally**.
- Grounded in NASA Graphics Standards (PMS 185 vermilion, Warm Gray 1C), spacecraft Kapton gold foil, JWST deep-field thermal palettes, and Roscosmos/Soyuz anti-fatigue cockpit turquoise:
  - **Dark (*"Deep Field"*):** `#0B0D14` void canvas, `#111520` hull, `#171C2A` flight deck, `#F3EFE6` starlight ivory text, `#F05A28` NASA vermilion accent, `#D9A45B` Kapton gold secondary, `#3B9E8C` Soyuz turquoise status, `#ED3B52` Roscosmos red danger.
  - **Light (*"Flight Manual"*):** `#F8F5EE` Apollo checklist paper, `#EFECE3` stock, `#FFFDF9` vellum deck, `#181B22` carbon ink text, `#DF4619` NASA PMS 185 accent, `#B58030` Kapton ochre, `#2A6F68` Soyuz turquoise, `#D91E3C` Roscosmos red.
- **User-selectable aerospace accent presets:** Supernova (NASA 185, default), Kapton Gold, NASA Orbit (Pantone 286), Soyuz Teal, Roscosmos Red.
- **Fonts:** `Newsreader` (editorial serif for empty-state greeting, markdown headings, settings title) + `Inter` (UI sans) + `JetBrains Mono` (code & telemetry), all SIL OFL 1.1; explicit CJK system fallback.
- Generous whitespace on first view; compact density inside expanded details.
- Reference Figma draft: `https://www.figma.com/design/5rMMUrca0jIubdhIAQBF2Z`

### Deep-space atmosphere & icon customization layer (post-M1, deferred to M5)
- **Out of scope for M1 PoC** (M1 ships only a lightweight static subtle glow/arc on the empty state and clean semantic icon tokens in `ui/design/`).
- **Target architecture (M5):** an **independent, self-rendering, fail-open layer** (behind the main UI via isolated `RepaintBoundary` + `IgnorePointer`) supporting customizable deep-space backgrounds (starfields, supernova/nebula shaders, orbital visuals) and swappable custom icon packs/emblems.
- **Hard constraints:** never blocks main UI input or layout frames; toggleable off with zero overhead; pauses/freezes when idle or unfocused to preserve the `~0% idle CPU` budget; automatically dims/recedes behind active transcripts to protect reading contrast; honors OS reduce-motion.

## Motion
- Subtle baseline: 120–200 ms ease-out for panels/expansions, gentle fade-in of streamed text, animated status dots.
- Honors the OS "reduce motion" setting.
- Playful/character motion belongs to the later fail-open layer.

## Milestone mapping
| Milestone | UI delivered |
| :--- | :--- |
| **M1** | App shell (integrated title bar, collapsible sidebar/panel frames), hero empty state (on-demand workspace dropdown) + slim bottom Agents status strip (`agy` only), document transcript with thinking rows, composer with `[agent · model]` chip + Stop, basic ⌘K palette, aerospace light/dark + accent presets, Log tab |
| **M2** | Tool summary rows, approval bar, Review / Plan / Changes tabs, plan pill, mode chip, OS notifications |
| **M3** | Sidebar grouped by workspace with status dots, `@` and `/` pickers, attachments, multi-agent chip |
| **M4** | Quick-prompt window (global hotkey), shortcut rebinding, polish |
| **M5** | Independent deep-space atmosphere & custom icon pack layer (fail-open, self-rendering), playful garnish, pets/previews |

## Technical notes
- Integrated title bar, notifications and the global hotkey need **native Flutter plugin packages** (candidates: `window_manager`, a local-notifications package, `hotkey_manager`; choose and verify during each milestone's plan).
- On Windows, native plugins require **Developer Mode** (Settings → System → For developers), which the user will enable once.

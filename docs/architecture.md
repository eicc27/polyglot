# Polyglot Architecture

## Big picture
- **Flutter host app (`app/`)**: the desktop UI. Talks to coding agents over **ACP** (JSON-RPC, one JSON object per line over the agent's stdin/stdout).
- **Agents** (agy, Gemini CLI, Codex…) run as child processes and do all model calls and file writes themselves.
- **Godot pet runtime (`pet_runtime/`)**: optional separate process (M5) that listens to agent-state events.

## Layers (bottom → top)
```mermaid
flowchart BT
    ACP["packages/acp (pure Dart)"] --> AGENTS["agents"]
    INFRA["infra"] --> AGENTS
    AGENTS --> SESSION["session"]
    SESSION --> SERVICES["services"]
    SERVICES --> UI["ui"]
```

| Layer | Path | Responsibility | Must not |
| :--- | :--- | :--- | :--- |
| ACP protocol | `packages/acp/` | NDJSON JSON-RPC transport, request/response matching, typed ACP messages | Import Flutter or anything from `app/` |
| Infra | `app/lib/infra/` | Process spawning, paths, settings storage, logging, OS window/notification plugins | Know about agents or UI |
| Agents | `app/lib/agents/` | `AgentProfile` (id, name, command, args, env), detection, launch, connection lifecycle, capabilities | Know about UI |
| Session | `app/lib/session/` | Transcript model (prompt, message, thought, tool call, plan, permission), reducer (ACP update → state), session manager, agent-state event bus | Import widgets |
| Services | `app/lib/services/` | Workspaces, command registry (palette + shortcuts + menus share one list), app settings | Import widgets |
| UI | `app/lib/ui/` | `design/` (tokens, theme, motion, base widgets) → `shell/` (title bar, panels) → `features/` (transcript, composer, approval bar, palette, …) | Speak ACP directly |

**Dependency rule:** a layer may only import layers below it.

## Data flow (one-way)
- Agent → `packages/acp` → session reducer → new immutable session state → `notifyListeners()` → widgets rebuild.
- User action → session/service method → ACP request.

## State management
Plain Flutter: `ChangeNotifier` / `ValueNotifier` + `ListenableBuilder`. Dependencies are created once in `app.dart` (composition root) and passed down. No state-management framework.

## Event bus
`session/` exposes a stream of agent-state events (`idle`, `thinking`, `talking`, `working`, `needs_permission`, `done`, `error`). The UI uses it in M1. Plugins (pets, remote control) subscribe to it later; the core never depends on them.

## Folder layout (target)
```
app/lib/
  main.dart, app.dart
  infra/  agents/  session/  services/
  ui/{design,shell,features}/
packages/acp/
pet_runtime/  plugins/  docs/
```

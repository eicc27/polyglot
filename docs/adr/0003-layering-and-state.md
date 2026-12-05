# ADR 0003: Layered architecture, pure-Dart ACP package, plain Flutter state
- **Status:** Accepted (2026-12-05)
- **Decision:** Layers `packages/acp` → `infra` / `agents` → `session` → `services` → `ui`, imports only downward. `packages/acp` is a separate local Dart package with no Flutter dependency. State uses `ChangeNotifier` + `ListenableBuilder`; no state-management framework.
- **Why:** The compiler enforces the protocol boundary; the code stays plain and reviewable; the session layer can later serve remote control (M6) and plugins (M5) without UI changes.

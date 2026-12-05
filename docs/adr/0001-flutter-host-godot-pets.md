# ADR 0001: Flutter host + Godot pet runtime as separate processes
- **Status:** Accepted (2026-12-05)
- **Decision:** The desktop app is Flutter (Dart). 3D pets/previews run in a separate Godot 4 process (M5), fed by agent-state events over localhost.
- **Why:** Flutter gives a polished, fast UI with one codebase on Windows + macOS and readable code. Godot gives first-class 3D (glTF, animation, transparent windows) and a visual editor. A separate process keeps the main app light, isolates crashes, and lets pets be switched off at zero cost.
- **Rejected:** Electron (bundles Chromium), Qt (painful build), Rust + Bevy (heavier to review, engine churn).

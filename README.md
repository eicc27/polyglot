# Polyglot

A native, cross-platform desktop client for ACP (Agent Client Protocol) coding agents, with 3D desktop pet plugins. Google Antigravity (`agy acp`) is the first supported agent; any ACP-compatible agent can plug in.

> **Status:** Early skeleton, no app code yet.
> See [docs/ROADMAP.md](docs/ROADMAP.md) for the plan.

## Architecture

- **Flutter host (`app/`):** native cross-platform UI talking to coding agents over ACP JSON-RPC (`stdin`/`stdout`) and broadcasting agent state events to plugins.
- **Godot pet runtime (`pet_runtime/`):** optional separate process rendering 3D desktop pets and previews without keeping a game loop running when disabled.

## Folder Layout

```text
polyglot/
├── app/              # Flutter desktop app (Windows / macOS / Linux, package: polyglot)
├── pet_runtime/      # Minimal Godot 4 project (Forward+ renderer)
└── plugins/
    └── pets/         # Pet plugin folders (manifest + .glb assets)
```

## Toolchain

| Tool | Version |
| :--- | :--- |
| **Flutter** | Stable `3.50+` (Dart `3.14+`) |
| **Godot Engine** | `4.7+` (standard, Forward+) |
| **Antigravity CLI (`agy`)** | `1.5+` (or any ACP-compatible agent) |

## How to Run (Skeleton)

- **Sign in once** (if using Google Antigravity):
  ```powershell
  agy
  ```
- **Flutter app:**
  ```powershell
  cd app
  flutter run -d windows   # or -d macos / -d linux
  ```
- **Godot pet runtime:**
  ```powershell
  godot --path pet_runtime
  ```

## License

Licensed under the [Apache License, Version 2.0](LICENSE).

# Contributing (notes for future me)

- **Branches:** one branch per feature (`feat/…`, `fix/…`, `docs/…`, `ci/…`), merged into `main` with `git merge --squash`.
- **Commits:** Conventional Commits (`feat:`, `fix:`, `docs:`, `ci:`, `chore:`, `refactor:`).
- **Architecture:** follow [docs/architecture.md](docs/architecture.md); imports only go downward.
- **Tests:** follow [ADR 0004](docs/adr/0004-testing-policy.md): only stable contracts.
- **Before committing:** `flutter analyze` must be clean (run inside `app/`).
- **Windows:** enable Developer Mode (Settings → System → For developers) so native Flutter plugins build.
- **Slow downloads (CN):** set `FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn` and `PUB_HOSTED_URL=https://pub.flutter-io.cn` for the current shell.
- **Tracking:** check off items in [docs/ROADMAP.md](docs/ROADMAP.md).

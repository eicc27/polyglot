# ADR 0004: Test only stable contracts
- **Status:** Accepted (2026-12-05)
- **Decision:** Write a test only when it protects a **stable contract** whose breakage would be costly or silent. Think twice before adding one.
  - **Yes:** `packages/acp` wire parsing against recorded real agent traffic (NDJSON fixtures); the session reducer (ACP updates → transcript state).
  - **No:** widget/layout tests, tests that pin exact strings, styling, or incidental behavior.
- **Why:** Tests that pin specific, changeable behavior add complexity and break silently when requirements change.
- **Consequence:** The template counter test is removed. CI runs `flutter test` only when a `test/` directory exists.

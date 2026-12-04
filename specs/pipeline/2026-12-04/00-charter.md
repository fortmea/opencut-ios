# Cycle 2026-12-04: charter (leadership)

**Goal:** find and ship the highest-value improvements to OpenCut 0.2.1 that can be verified on the simulator.

**Constraints**
- 100 % on device: no network code, no account, no server (constitution).
- Swift 6, iOS 26, warnings are errors in Release. UI text in pt-BR with English in `Localizable.xcstrings`.
- Every change goes through `EditorModel.edit`; model logic stays pure and unit-tested.
- Nothing ships that is untested: unit tests for logic, UI tests (gestures) for interactions.
- Commits as `fortmea` (repo-local git identity). Releases: local unsigned IPA, CI release workflow skipped.
- Unknown on device (not verifiable here): heat, 4K export time, PhotosPicker file types.

**Scope of this cycle:** at most 3 features/improvements in development; the rest goes to the backlog.

**Gates:** prospecting → analysis (pick ≤ 3) → development (sequential, simulator is shared) → QA (full unit + new/affected UI tests) → publishing (v0.3.0).

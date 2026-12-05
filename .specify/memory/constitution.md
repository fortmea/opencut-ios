# OpenCut Constitution

## Core Principles

### I. 100% Local (NON-NEGOTIABLE)

- OpenCut MUST work with no network at all: importing, editing, previewing, captioning and
  exporting run on the device. The app MUST NOT contain networking code (`URLSession`,
  `NWConnection`, web views, analytics, crash reporters or ads).
- Only Apple frameworks that run on the device are used for "smart" features (Speech with
  on-device recognition, Vision, Core Image). A feature that needs a server is out of scope.
- The user's media never leaves the device unless the user shares or saves an export.

Rationale: the point of the project is a capable editor that is private and works anywhere.

### II. One Render Path (WYSIWYG)

- Preview and export MUST use the same composition and the same frame renderer
  (`CompositionBuilder` + `Compositor` + `FrameRenderer`), so what the user sees is what they get.
- Every visual property (transform, crop, filters, adjustments, effects, keyframes,
  animations, transitions, text) is defined in canvas-relative units, independent of the
  render size, so a 720p preview and a 4K export match.

Rationale: two pipelines drift apart; one pipeline is cheaper to test and to trust.

### III. The Project Is a Value

- The project is a plain `Codable`, `Sendable` value (`Project`). Editing operations are pure
  functions on it (`EditOperations`), testable without UI or AVFoundation.
- Undo/redo is snapshot-based over that value; every user action is one undo step and an
  interactive gesture (drag, pinch, slider) is one step, not one per frame.
- Projects are saved as JSON with a `version` field; media is copied into the project's own
  folder and referenced by relative file name only, never by absolute path.

Rationale: value semantics make undo, autosave, tests and concurrency simple.

### IV. Tested Where It Can Be, Proven on the Device Where It Must Be

- Timeline arithmetic, edit operations, keyframe/animation interpolation, project coding and
  composition building MUST have host tests (Swift Testing) that run in CI on every push.
- Anything that depends on real media playback, Photos, the microphone, speech recognition or
  performance is marked "untested on device" until the owner confirms it on a device; device
  checks come in short numbered batches (`quickstart.md`).

Rationale: CI catches logic regressions; only a device shows playback and performance.

### V. Native, Modern, Nothing Extra

- Swift 6 language mode, SwiftUI, Observation, structured concurrency; iOS/iPadOS 26 minimum;
  iPhone and iPad.
- No third-party dependencies. No dead code, no speculative options.
- Exception (1.1.0): third-party machine-learning model *weights* with an open licence may be used only as an
  optional **model pack** the user imports from Files (see `specs/052-model-packs`). A pack is data (a Core ML
  model, a manifest and its licence), never executable code; all pre- and post-processing lives in the app.
  The app MUST work fully without any pack, MUST NOT download packs itself, and shows the pack's licence.
- The unsigned `OpenCut.ipa` is built by CI on `macos-26`, with no signature, profile or
  extension, ready for sideloading.
- UI text is Brazilian Portuguese first (development language `pt-BR`).

Rationale: fewer moving parts, faster builds, an app that installs anywhere it can be sideloaded.

## Workflow

- Every feature lives in `specs/NNN-name/` (Spec Kit): `spec.md` → `plan.md` → `tasks.md` →
  implementation. `specs/roadmap.md` tracks the stage of every feature.
- Commits are small and describe the why. `main` is always green in CI.
- AGENTS.md records the architecture, decisions with dates and facts learnt on devices.

## Governance

This constitution overrides other guidance. Amendments change this file, bump the version and
record the reason in AGENTS.md.

**Version**: 1.1.0 | **Ratified**: 2026-12-03 | **Last Amended**: 2026-12-05

# AGENTS.md: OpenCut

## Goal

A feature-rich video editor for iPhone and iPad, inspired by CapCut, that runs **100% on the device**:
no account, no server, no network code. Installed by sideloading the unsigned `OpenCut.ipa` from this
repository's CI. Rules: `.specify/memory/constitution.md`. Progress: `specs/roadmap.md`.

Status (2026-12-05): features 001–038 built, plus cycle 2026-12-04 (data safety, interaction fixes, snapping) and cycle 2026-12-05 (whole backlog except compound clips, see `specs/pipeline/2026-12-05/`), cycle 2026-12-06 (039–041) and cycle 2026-12-07 (on-device AI, 042–051, `specs/pipeline/2026-12-07/`), cycle 2026-12-08 (model packs, RIFE, 052–054) and cycle 2026-12-09 (model survey, Separar voz with Demucs, 055–057); host tests run in CI; **untested on device** (device batch 1:
`specs/004-render-engine/quickstart.md`).

## Architecture

- `app/OpenCut/Model` — the project is a `Codable`, `Sendable` value (`Project`). `Timeline` (where things
  are in time), `Motion` (keyframes, in/out animations) and `EditOperations` (split, trim, speed, extract
  audio…) are pure and covered by tests.
- `app/OpenCut/Editor/EditorModel.swift` — `@MainActor @Observable`. Every change goes through `edit`:
  one undo snapshot per action, one per whole gesture/slider (`beginInteraction`/`endInteraction`),
  autosave after 0.7 s, preview rebuild.
- `app/OpenCut/Engine` — one render path for preview and export:
  - `CompositionBuilder` builds `AVComposition` (main track alternating A/B tracks so transitions can
    overlap; one track per overlay/audio lane; a 128×128 black video stretched under the whole timeline so
    photos and texts always get frames), one `RenderInstruction` covering the whole composition, and the
    audio mix (volumes, fades, crossfades on transitions).
  - `Compositor` (custom `AVVideoCompositing`) draws each frame with `FrameRenderer` (Core Image): canvas
    background (colour or blurred clip) → main clip or transition → overlays with blend modes → texts
    (Core Text, cached).
  - All positions and sizes are canvas-relative, so the 720p preview matches a 4K export.
  - `PreviewPlayer` swaps only the video composition and audio mix when the track structure did not change
    (`TimelineStructure`), so looks and texts update instantly.
- `app/OpenCut/UI` — SwiftUI. `EditorTimeline` keeps the playhead centred; scrolling seeks, pinch zooms,
  edges trim, long-press drags move/reorder. `PreviewArea` moves, scales and rotates the selected item with
  gestures and snaps to the centre and to right angles.

## Decisions

- 2026-12-03 (owner): new project instead of fixing MiniCut; same repository `fortmea/opencut-ios`
  (not a fork — forks of public repositories got no macOS runners on this account); iPhone + iPad,
  iOS 26; Spec Kit as in Selo; implement as much as possible.
- 2026-12-03: Swift 6 language mode without default main-actor isolation: engine types are plain
  `Sendable` values or `@unchecked Sendable` classes guarded by locks; UI and editor state are
  `@MainActor`.
- 2026-12-03: Captions use `SFSpeechRecognizer` with `requiresOnDeviceRecognition = true`; languages
  without an on-device model show a clear message instead of falling back to the server.
- 2026-12-07 (owner): on-device AI features (Vision, SpeechAnalyzer, Translation, SoundAnalysis, Foundation Models). Language packs
  and Apple Intelligence are system-managed assets: no app networking, a clear message when missing, never a server fallback.
  Bundled third-party models (separation, interpolation, super resolution, style) deferred: they need a constitution amendment.
- 2026-12-08 (owner): constitution 1.1.0: third-party model weights allowed only as optional model packs imported by the user
  (folder `*.opencutmodel`, Core ML model + manifest + licence; data, not code); the app never downloads them. First pack: RIFE.
- 2026-12-09: model survey (`specs/pipeline/2026-12-09/01-survey.md`): second pack Demucs (voice separation); next candidates
  Real-ESRGAN, EdgeTAM, Depth Anything V2 Small, MI-GAN. Packs are imported as the downloaded `.zip` (own ZIP reader, no deps).
- 2026-12-03: Reverse writes a new silent clip (chunks of 0.5 s read from the end, ≤1920 px).

## Unknowns (check on a device)

- Preview frame rate with background removal (Vision per frame) and several effects.
- Whether every PhotosPicker video arrives as a file with a usable extension (`.mov`/`.mp4`).
- Export time and heat for 4K HEVC.

## UI tests

`app/OpenCutUITests` (scheme `OpenCutUI`) drives the app with gestures; matrix and roadmap in
`specs/testing/ui-test-matrix.md`. Seed scenarios are DEBUG-only (`-UITestScenario`).

## Docs site

`docs/` is a Jekyll site served by GitHub Pages (branch `main`, folder `/docs`). Guide pages are generated
content in two languages; media in `docs/assets` comes from `scripts/docs-media.sh` (opt-in UI tests
`DocShotsTests`, `DocVideosTests`). In-app help text: `app/OpenCut/Help/HelpContent.swift`, keep it in sync with the guide.

## Building

```
cd app && brew install xcodegen && xcodegen
xcodebuild test -project OpenCut.xcodeproj -scheme OpenCut -destination 'platform=iOS Simulator,name=iPhone 17'
```
CI (`.github/workflows/ci.yml`) runs the unit tests and uploads `OpenCut.ipa`; `ui-tests.yml` runs the `OpenCutUI` scheme on
main and on demand (input `device`: iPhone or iPad); `model-packs.yml` builds model packs; pushing a `v*` tag publishes a release.

## Facts learnt

- 2026-12-03: an `AVAssetTrack` does not retain its `AVAsset`; inserting from a track whose asset was
  freed fails with -11800/-12780. `CompositionBuilder` keeps the asset with its tracks.
- 2026-12-03: a new `AVMutableCompositionTrack`'s `timeRange` is not a reliable "end"; the builder tracks
  each track's end itself.
- 2026-12-03: local test loop: `~/dev/opencut-runner.sh` on the owner's Mac runs the tests in ~1 min
  (CI waits up to 15 min for a macOS runner).

- 2026-12-05: new `Codable` fields must be added to `Model/LenientDecoding.swift` (`init(from:)`), or they are
  silently not decoded; `LenientDecodingTests.everyStoredPropertyIsDecoded` catches it.
- 2026-12-05: parallel squads work in git worktrees with a cloned simulator (`xcrun simctl clone`) and their own
  `-derivedDataPath`; `Localizable.xcstrings` merges by key (three-way), never by text conflict markers.
- 2026-12-05: machine strings for UI tests are attached only under `-UITestScenario` via `View.machineState`;
  a panel that edits the selection must be listed in `Panel.follows` (`Editor/PanelTarget.swift`).
- 2026-12-07: with no Mac attached, CI is the compiler: `gh api -X POST repos/fortmea/opencut-ios/actions/workflows/ci.yml/dispatches
  -f ref=<branch>` runs tests + IPA on the branch (~5 min). Swift Testing pitfalls found there: `#expect(x.mutating())` on a value
  fails ("'$0' is immutable"), key paths as functions inside `#expect(a.allSatisfy(\.p))` fail ("call can throw"), and suites
  that call `ProjectStore.encode/decode` must be `@MainActor`.
- 2026-12-08: git keeps no empty folders: a `.mlpackage` whose `Manifest.json` names an empty `weights` item fails to load
  ("Item does not exist for identifier"); `scripts/model-packs/packlib.py` drops such entries. Fixture model packs go in the
  test target as a folder reference (`project.yml`), or Xcode compiles the `.mlpackage` and generates a class.
- 2026-12-06: UI tests run in CI (`ui-tests.yml`, ~90 min full, input `only` for a few tests). The first "library"/"basic"
  launch of a run builds the media under a "preparing" overlay: wait for the last seeded item before tapping.
- 2026-12-09: Demucs in Core ML: fp16 (even with norms/attention in fp32) gives 14 dB vs PyTorch, so the pack is fp32 (88 dB,
  177 MB). The host must pad short chunks like demucs `TensorChunk.padded` (centred window with neighbouring samples):
  zero-padding on the right gave 35.6 dB. demucs `_ispec(_spec(x)) != x` at the ends (dropped Nyquist bin/frames): test the
  Swift inverse against demucs' own inverse. huggingface.co and dl.fbaipublicfiles.com are blocked in cloud sessions; the
  macOS workflow downloads weights.

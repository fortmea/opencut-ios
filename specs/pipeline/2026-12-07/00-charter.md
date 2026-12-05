# Cycle 2026-12-07: charter (leadership): on-device AI

**Goal:** add the "smart" features the owner approved on 2026-12-05, all built on Apple frameworks that run on the
device (constitution principle I). Each squad writes the spec first (`specs/<NNN>-<name>/spec.md`: goal, user stories,
acceptance criteria, non-goals, design decisions, risks), then implements it with host tests.

Same constraints as before: 100 % on device, no networking code, Swift 6, every change through `EditorModel.edit`
(one undo step per action), pt-BR key + English value in `Localizable.xcstrings`, new `Codable` fields in
`Model/LenientDecoding.swift`, docs text (`docs/guide`, `docs/en/guide`) + `Help/HelpContent.swift`, no version numbers or
docs media. Warnings are errors.

**No Mac in this cycle.** Squads cannot compile; leadership merges and compiles in CI (`workflow_dispatch` on the
cycle branch) and fixes what breaks. So: write conservative Swift, only APIs you are sure exist in the iOS 26 SDK, no
unused values, explicit `Sendable`/actor isolation, guard features behind availability checks with a clear message.

| Squad | Specs | Scope |
|---|---|---|
| J Vision | 042-object-cutout, 043-auto-reframe, 044-face-blur | Cut out any subject (`VNGenerateForegroundInstanceMaskRequest`, tap to pick the instance), auto reframe to the canvas ratio (saliency + faces → smoothed position/scale keyframes), blur faces that follow the face |
| K Speech | 045-speech-analyzer, 046-caption-translation, 047-silence-cut | Captions with `SpeechAnalyzer`/`SpeechTranscriber` (fallback to today's `SFSpeechRecognizer`), translate captions with the `Translation` framework, remove silences and filler words (review then apply, one undo step) |
| L Auto edit | 048-auto-color, 049-highlights, 050-sound-classification | One-tap auto colour (`CIImage.autoAdjustmentFilters` mapped onto the existing adjustments), scene detection + highlight reel (feature prints, aesthetics score, faces, beats), `SoundAnalysis` classification → markers and smarter ducking |
| M Assistant | 051-on-device-assistant | Apple Foundation Models (`FoundationModels`): title/description/hashtags from the transcript, caption clean-up, highlight picks from the transcript, natural-language commands mapped to a small set of edit tools |

**Decisions (leadership, owner delegated by asking for all features):**
- Items 11–14 of the proposal (voice/music separation, frame interpolation, super resolution, style transfer) are
  **deferred**: they need bundled third-party model weights (constitution V "no third-party dependencies") and conversion
  tools not available here; they need an owner decision and a constitution amendment.
- Translation and Foundation Models depend on assets the *system* manages (language packs, Apple Intelligence). The app has
  no networking code; when the asset is missing or the device is not eligible, the feature shows a clear message (same rule
  as captions without an on-device model). Never a server fallback.
- Analysis results (scenes, sound classes, transcripts) are not stored in the project unless the user applies them; applying
  creates ordinary items (markers, keyframes, captions, cuts), so old app versions and package export keep working.
- To keep merges cheap: new code goes in new files (`Editor/EditorModel+<Feature>.swift`, `UI/<Feature>Panel.swift`,
  `Engine/<Feature>.swift`, `OpenCutTests/<Squad>Tests.swift`); shared files (`EditorModel.swift`, `Panels.swift`,
  `Project.swift`, `EditorToolbar.swift`, `LenientDecoding.swift`, `PanelTarget.swift`) get only small additive edits.
- Spec numbers are fixed by the table above so squads never collide.

**Gates:** squad report `03-dev-<squad>.md` → leadership merges in order L, J, K, M, resolving conflicts
(`Localizable.xcstrings` merged by key) → CI green (unit tests + IPA) → roadmap, AGENTS.md, QA report.

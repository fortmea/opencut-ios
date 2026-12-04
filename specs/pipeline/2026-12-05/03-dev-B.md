# 03 Development, Squad B (Model), cycle 2026-12-05

Branch: `worktree-agent-abc0532500b741606`. Unit tests: `OpenCutTests` green (108 tests). New tests in
`app/OpenCutTests/PipelineBTests.swift`; UI tests in `app/OpenCutUITests/RippleGapTests.swift`.

| # | Item | Status | Notes |
|---|---|---|---|
| 1 | Ripple delete | done | `Project.rippleDeleteClip` / `rippleDelete(_:)` (EditOperations). New toolbar button "Excluir e fechar espaço" (main-track clips only). Everything starting at or after the end of the deleted clip (overlays, texts, audio, markers) moves earlier by the amount the main track shrank (computed from the new starts, so transitions are handled); items that start inside the deleted clip stay; markers inside it are dropped. Plain "Excluir" is unchanged. |
| 17 | SRT export/import | done | `Model/SRT.swift` (format, tolerant parse, `Project.captionCues`, `importCaptions`). Captions panel: "Exportar SRT" (share sheet) and "Importar SRT" (document picker; replaces current captions). |
| 18 | Per-keyframe easing | done | `Keyframe.easing: KeyframeEasing?` (nil = easeInOut, old files decode); `Motion.ease`; easing of keyframe A shapes the A to B segment; values: easeInOut, linear, easeIn, easeOut, hold. "Suavização" picker in the Transformar panel when the playhead is on a keyframe. Upserting a keyframe keeps its easing. |
| 24 | Gap clip | done | `Clip.isGap: Bool?` (Codable-compatible), `Clip.gap(duration:)`, `Project.insertGap`. Empty media (`fileName ""`, photo kind), so it is trimmable and splittable like a photo; CompositionBuilder emits a main visual with no pixels, so the canvas background shows. Toolbar button "Inserir vazio" (1 s at the playhead, selected after insert). Timeline draws a dashed block. ProjectStore ignores the empty file name when exporting a package; project cover skips gaps; "Substituir" turns a gap into a real clip. |

Also: pt-BR keys + English values in `Localizable.xcstrings`, docs (`docs/guide/edit.md`, `text.md`,
`layers.md` and the `docs/en/guide` counterparts), `Help/HelpContent.swift`.

## Tests

Unit (PipelineBTests): ripple shifts overlays/audio/markers; plain delete unchanged; ripple with a transition;
ripple of last clip; gap insert/trim/split; Codable round trip and old projects without `isGap`; SRT round
trip and messy input (BOM, CRLF, dots, missing index, bad blocks); caption export/import; easing curves;
easing preserved by upsert and old keyframes decoding.
UI: ripple delete + undo; insert gap.

## Not done / caveats

- Ripple delete is only for main-track clips; for overlays/audio the existing delete applies.
- Gaps have no keyframes/transition UI beyond the generic clip tools (volume etc. do nothing on a gap). Not verified on device.
- SRT import replaces all captions (no merge). Preview of the share sheet and picker was not UI-tested (system UI).

# 03 Development, Squad F (Content), cycle 2026-12-05

Backlog 23 (F7) and 26 (F12, F10). Compound clips out of scope. Unit tests: `-only-testing:OpenCutTests` green (118 tests, 24 suites), warnings-as-errors.

## 23a Text templates (F7): done
- `Model/TextTemplates.swift`: `TextTemplate` (id, name, `TextStyle`, in/out animations), six built-ins (Título, Neon, Máquina de escrever, Faixa inferior, Impacto, Saltitante), `apply(to:)` keeps text and duration, `capturing(_:name:)` makes a user template, `TextTemplateFile` (JSON).
- Persistence: `ProjectStore.textTemplates` / `addTextTemplate` / `deleteTextTemplate`, file `Documents/TextTemplates.json`.
- UI (small, in `TextPanel`): "Modelos" row, "Salvar estilo" (name alert), long-press a user template to delete. `EditorModel.applyTextTemplate`, `saveSelectedTextAsTemplate`.
- Tests: apply keeps text, unique built-in ids, save/load round trip, garbage file tolerated, persistence across `ProjectStore` instances.

## 23b Karaoke captions (F7): done
- Model: `TextItem.words: [TimedWord]?` and `karaoke: RGBA?` (optionals, so old projects decode; tested with an old-shape JSON). `Karaoke.highlightedCharacters(item, at:)` is pure: every word that has started is highlighted (progressive); returns 0 when karaoke is off or the text no longer equals the words joined by a space (user edited the caption).
- `CaptionLine` now carries its `HeardWord`s (not part of `==`, so the existing test is unchanged). `generateCaptions(language:karaoke:)` stores the words (relative times) and a yellow highlight.
- Rendering: `TextRasterizer.image(... highlightedCharacters:)` colours the first N characters of the fill line (Core Text attribute); `RenderCaches.text` cache key gained `highlighted` and the colour, so a line costs at most (words + 1) cached images; `FrameRenderer` passes `Karaoke.highlightedCharacters(text, at: local)`. Same path for preview and export.
- UI: toggle in `CaptionsPanel` (default on); in `TextPanel`, toggle and colour row for captions that have words.
- Tests: highlight growth, off cases, line words kept and relative times, pixel difference between highlighted and plain render, cache keys separate states, Codable round trip.
- Gap: the highlight colour is the only karaoke style (no per-word scale/pop); highlight is progressive, not "only the current word".

## 26a Project templates (F12): done
- `Project.copy(named:)` (pure). `ProjectStore.saveAsTemplate(id)` copies the project folder (with media) to `Documents/Templates/<uuid>`; `createFromTemplate(id)` copies it into `Projects` with a new identity (template never changes); `deleteTemplate`, `templates` list, `reloadTemplates`.
- UI (`ProjectsView`): context menu "Salvar como modelo"; "Modelos" capsule row under the new-project buttons (tap starts a project, long-press deletes).
- Tests: copy identity, save then create then edit leaves template and original intact, media copied, persistence across restart, delete.
- Note: templates copy media files, so they cost disk space like a duplicate. Reusing a template with other media (slot replacement) is not done.

## 26b Subject tracking / auto reframe (F10): done, engine part device-only
- Pure `Model/Tracking.swift`: `Tracking.keyframes(from: [TrackedBox], fitWidth:fitHeight:zoom:...)` turns tracked boxes (top-left normalised) into position keyframes that centre the subject; exponential smoothing, thinning to 0.1 s (last sample always kept), offsets clamped so no empty edge shows; `fit` and `fillZoom` helpers for canvas versus picture aspect. Tested with synthetic boxes (centred, direction, clamping, smoothing, thinning, empty, wide clip on a portrait canvas).
- Engine `Engine/SubjectTracker.swift`: `AVAssetReader` frames at 10 Hz, initial box from Vision attention saliency (fallback: centre box), then `VNTrackObjectRequest` (accurate); confidence below 0.2 holds the last box; orientation from `MediaRef.orientation`.
- `EditorModel.followSubject()` (one undo step via `edit`): zoom = max(current scale, fill zoom), replaces the clip's keyframes. Button "Seguir objeto" in `TransformPanel` for video clips.
- Limits: speed curves are ignored for time mapping (constant `speed` only); rotation/flip of the clip not accounted for beyond swapping the aspect; the subject is chosen automatically (no tap to pick); no compound clips.

## Strings, docs, help
`Localizable.xcstrings` (pt-BR key, en value), `docs/guide` and `docs/en/guide` (text, layers, start), `Help/HelpContent.swift` (start, preview, text topics). No version or media changes.

## Device-only unknowns
- Vision tracking quality and speed (10 Hz, accurate level, saliency start) on real footage; behaviour with long clips (memory of the reader loop, time to finish, no progress indicator beyond the busy label, not cancellable from the UI).
- Karaoke on-screen look and per-frame cost with many highlight states during export; SFSpeechRecognizer word timings quality.
- Template save of large projects (copy time, disk space).

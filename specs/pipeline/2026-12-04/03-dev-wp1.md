# 03 Dev WP1: data safety bundle (2026-12-04)

Commits: `94a5158` (core + unit tests + strings), then thumbnail guard, then UI tests + docs (see `git log`). Not pushed.

## Per criterion

| # | Status | What / where | Test |
|---|---|---|---|
| 1 | Met | `ProjectStore.removeUnusedMedia` keeps `clipboard` media when `source == project.id` | `ModelTests.DataSafetyTests.removeUnusedMediaKeepsClipboardMedia` (also: clipboard from another project is not kept) |
| 2 | Met | `Proxies` folder kept; proxies of removed originals and orphan proxies deleted | `removeUnusedMediaKeepsProxiesFolder`, `removeUnusedMediaDeletesProxyOfRemovedFile` |
| 3 | Met | `EditorModel.paste` checks every media file in the source folder first (same project and cross project); toast "A mídia copiada não existe mais." | `pasteWithMissingMediaToastsAndDoesNothing` |
| 4 | Met, with a deviation | There is no "Cortar" tool in the UI (cut is a keyboard shortcut), so the UI test does Copiar + Excluir (= cut), close, resume project, paste. Clip count 2 -> 3 is only reached if the media check passes, so it asserts the media survived | `ClipboardTests.testCutCloseReopenPasteKeepsMedia` |
| 5 | Met | `EditorView` `.onChange(of: scenePhase)` calls `saveNow()` when phase is not `.active` | unit `saveNowPersistsLastEditImmediately`; UI `LifecycleTests.testEditSurvivesHomeAndTerminate` |
| 6 | Met | `Engine/Permissions.swift`: `PermissionProvider` protocol, `LivePermissions`, injected via `EditorModel.init(..., permissions:)` with default. Denied: toast, no prompt. Undetermined: `saveNow()` then prompt. `VoiceRecorder.requestPermission` removed | `voiceDeniedNeverPrompts`, `voiceUndeterminedSavesBeforePrompt`, `captionUndeterminedSavesBeforePrompt` (also checks denied never prompts). Placed in `ModelTests.swift` (suite "Data safety"), not `EngineTests`, because they use `EditorModel` and share helpers |
| 7 | Met | `save` copies the existing good file to `project.json.bak`; `load`/`reload` use `readProject` (falls back to `.bak`, restores `project.json` from it); files with `version > currentVersion` throw `PackageError.newerVersion` and `save` refuses to overwrite them; `reload` counts them in `loadError` | `truncatedProjectFallsBackToBackup`, `version99ProjectIsRefusedAndNotOverwritten`, `fixture021StillDecodes` |
| 8 | Met | `TimelineMediaCache.storeFrames/storeWaveform(cancelled:)`, used by the thumbnail and waveform tasks with `Task.isCancelled` | `cancelledOrEmptyThumbnailsAreNotCached` |

Fixture: `app/OpenCutTests/Fixtures/project-0.2.1.json`, generated with the encoder at the 0.2.1 model (the `Model/` folder is identical between tag `v0.2.1` and HEAD; verified with `git diff v0.2.1 HEAD -- app/OpenCut` having no model changes), keys sorted, rich content (speed, filter, effect, keyframes, transition, photo, overlays clip and text, audio, markers).

## DEBUG-only seed hooks (UITestSeed)
- `-UITestDocuments <name>`: keeps the documents folder between launches.
- `-UITestNoAutosave`: disables the 0.7 s autosave (`EditorModel.scheduleSave`, `#if DEBUG`), so the lifecycle test can only pass thanks to the scenePhase save.
- scenario `reopen`: opens the newest project already in the folder. `UITestCase.launch` waits for the timeline for it.
Mutation check: with the scenePhase save disabled the lifecycle test failed ("the edit was lost"); restored afterwards.

## Not done / deviations
- "Projeto restaurado da cópia de segurança." toast: not surfaced (the plan said only if surfaced). Restoration is silent; key not added.
- Old strings "Sem permissão para o microfone..." and the `CaptionError.denied` text remain in the catalogue (unused toast for mic; denied caption error still defined). Harmless.
- `press(.home)` in the simulator worked; the app is then terminated without closing the editor.
- Unreadable-folder rows, `decodeIfPresent` migration etc. are non-goals.

## Docs
`docs/guide/troubleshooting.md` + `docs/en/guide/troubleshooting.md` (permission denied, backup/newer version), `docs/guide/audio.md` + `docs/en/guide/audio.md` (microphone permission line). `HelpContent.swift` has no troubleshooting topic, unchanged.

## Test results
Unit (`xcodebuild test -scheme OpenCut`): `Test run with 78 tests in 19 suites passed` / `** TEST SUCCEEDED **` (was 77 before the thumbnail test; 77 included the first 10 new tests).
UI:
```
ClipboardTests testCopyAnOverlayThenPasteMakesAnotherLayer passed (27.8 s)
ClipboardTests testCopyPasteAClipInTheSameProject passed (28.8 s)
ClipboardTests testCutCloseReopenPasteKeepsMedia passed (30.6 s)
ClipboardTests testPasteIsDisabledUntilSomethingIsCopied passed (5.9 s)
LifecycleTests testEditSurvivesHomeAndTerminate passed (27.2 s)
** TEST SUCCEEDED **
```
The full UI suite was not run (QA does that).

## Risks for QA
- `EditorModel.init` gained a defaulted `permissions` parameter; anything constructing it elsewhere still compiles.
- `save` now reads the existing `project.json` on every save (small file) and rewrites `.bak`: negligible cost, but `.bak` is also copied by `duplicate`/`exportPackage` only for `duplicate` (folder copy); packages only write `project.json`.
- scenePhase `.inactive` also fires for the system sheets/notifications in the editor: extra saves are harmless.
- Reading `AVAudioApplication.shared.recordPermission` / `SFSpeechRecognizer.authorizationStatus()` could not be exercised on a device; LiveContainer behaviour remains in the device batch.
- Release build (non-DEBUG) not compiled separately; new DEBUG code is inside `#if DEBUG`.

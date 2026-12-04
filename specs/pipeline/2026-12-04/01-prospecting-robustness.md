# Prospecting: robustness, data safety and performance (2026-12-04)

Read-only audit of `app/OpenCut/**`. Every item was confirmed by reading the code; nothing was run.
Ranked by severity, then effort. Paths are relative to `app/OpenCut/`.

Checked and fine (no item): `ProjectStore.save` uses `.atomic` (ProjectStore.swift:109); `DocumentPicker` uses
`asCopy: true` (UI/DocumentPicker.swift:14); `importPackage` cleans up after a failed copy (ProjectStore.swift:206-209); UserDefaults is used
only for two "seen" flags (HelpView.swift:143, ProjectsView.swift:105); no background tasks, no app group, no camera,
no `PHPhotoLibrary` call left in the code; `RenderCaches` and `Segmenter` take their locks correctly and cap their sizes
(Compositor.swift:89,109,120); the export cancel path (`Exporter.cancel`) cancels both the session and the task.

---

## 1. Closing the editor deletes the proxies and media that cut/copy still need
- Severity: High (data loss / broken project, reproducible without a device)
- Evidence:
  - `Persistence/ProjectStore.swift:214-222` `removeUnusedMedia` lists everything in `Media/` and deletes every entry that is not in `used`. `used` only has `clips`, `overlays` and `audio` file names.
  - `Editor/EditorModel.swift:164` calls it on every `close()`.
  - `EditorModel.swift:402-410` puts the copied/cut item on `store.clipboard`, which outlives the editor. `paste()` (`:416-433`) copies the media from the source project's folder, and only when `entry.source != project.id`.
- Failure scenario:
  - A: Cut a clip, close the editor, reopen the project, paste. The file is gone and the clip is silent and black. `source == project.id`, so nothing is copied and no error is shown.
  - B: Cut in project A, close A (file deleted), open B, paste. The `copyItem` fails and the user gets "Não foi possível copiar a mídia", so the cut content is lost for good.
- Fix: in `ProjectStore.removeUnusedMedia`, also keep `clipboard?.content.mediaFiles` for `clipboard?.source == project.id`. Better, let `paste()` fail early with a clear toast when the source file is missing, and skip the clipboard when its media is gone. The store already holds `clipboard`, so the change is local. Effort: S.
- Verify: a unit test in ModelTests: store plus project with 2 media, set `clipboard` for a clip that was removed from the project, call `removeUnusedMedia`, and expect the file to still exist. Add a UI test to ClipboardTests: cut, close, reopen, paste, and the clip still plays.

## 2. `removeUnusedMedia` also deletes `Media/Proxies`, so proxies are rebuilt on every open
- Severity: High for performance (4K proxies regenerated each session; heat and battery)
- Evidence: `MediaProxy.folder` is `Media/Proxies` (Engine/MediaProxy.swift:13-15). `removeUnusedMedia` treats the directory `Proxies` as an unused file because it is not in `used` (ProjectStore.swift:219-221). `EditorModel.init` then calls `makeProxies()` (EditorModel.swift:57) and re-exports every 4K clip. `EngineTests.swift:366` only tests `previewURL`, not the clean-up.
- Failure scenario: on every open, a project with 4K clips plays the original 4K files (stutter, heat) until the 720p export finishes. If the user closes the editor in the middle, the clean-up deletes the half-written `Proxies` folder, `moveItem` fails (swallowed with `try?`, EditorModel.swift:68), and nothing is saved.
- Fix: in `removeUnusedMedia`, skip directories, or skip `MediaProxy.folder(in:)`. Also delete the proxy of each removed file (name without extension). Effort: S.
- Verify: unit test: create `Media/Proxies/x.mp4` and an unused `y.mov`, call `removeUnusedMedia`, and expect `x.mp4` to exist and `y.mov` to be gone.

## 3. Microphone and speech permission prompts are not guarded for LiveContainer
- Severity: High (hard crash, same class as the Photos crash that was already worked around)
- Evidence:
  - `Engine/VoiceRecorder.swift:15-17` calls `AVAudioApplication.requestRecordPermission()` directly.
  - `Engine/Captioner.swift:49-55` calls `SFSpeechRecognizer.requestAuthorization` directly.
  - `Editor/EditorModel.swift:148` and `:31` call these as soon as the user taps record or captions.
  - The app's own Info.plist has `NSMicrophoneUsageDescription` and `NSSpeechRecognitionUsageDescription`, but under LiveContainer the host process answers TCC, so a missing host key terminates the process.
- Failure scenario: tap "Narração" or "Legendas" for the first time inside LiveContainer, and the app dies with no message and the unsaved edits are lost (see item 5).
- Fix:
  - Read the current status first (`AVAudioApplication.shared.recordPermission`, `SFSpeechRecognizer.authorizationStatus()`) and only prompt when it is `.undetermined`.
  - Before the system prompt, show an in-app alert ("O sistema vai pedir acesso; se o app fechar, importe o áudio de um arquivo"). Call `saveNow()` before the prompt so a crash loses nothing.
  - Document the host-side limitation in the help topic.
  - Offer an alternative path to the microphone: import audio from a file, which already exists.
  - I could not verify the exact LiveContainer behaviour here (it is a device and host question). Treat it as a risk and add it to the device batch. Effort: S for the guard and the save, M if the Help text and a test seam are added.
- Verify: the authorization wrapper behind a protocol (`PermissionProvider`) with a fake in the unit tests: `.denied` shows the toast and never prompts; `.undetermined` saves first. UI test: with a launch argument that fakes `.denied`, the toast appears.

## 4. Corrupt or unreadable `project.json` cannot be seen, recovered or deleted
- Severity: High (silent data loss, storage leak)
- Evidence:
  - `ProjectStore.reload` (ProjectStore.swift:82-90): `guard let data = try? Data(...) else { continue }` skips folders without readable JSON with no trace. A failed decode only increments a counter shown as a message (`:92`), and the folder gets no row, so there is no way to delete it.
  - There is no backup: `save` writes over the only copy (`:109`), so a writer failure on disk-full or a bug leaves one file.
  - `Project.swift:470` has `currentVersion = 1` and there is no migration. All types use synthesized `Codable`, so any new non-optional field makes every earlier `project.json` fail with `keyNotFound`. The code already knows this (`markers` and `layer` are optional "to keep old files readable"), but only by convention. `ModelTests.swift:596` round-trips the current encoder, so it cannot catch it.
  - `load()` (`:103`) does not check `version`, so a newer file is opened and saved back, dropping unknown keys.
- Failure scenario: a feature in the next release adds `var foo = 1` to `Clip`; every project made with 0.2.1 shows "n projeto(s) não puderam ser lidos", cannot be opened, and keeps its media on disk.
- Fix, all in `ProjectStore` and `Project`:
  - Write `project.json.bak` (copy of the previous good file) before each save, and fall back to it in `reload`/`load`.
  - Show unreadable folders as a "Recover/Delete" row.
  - Reject `version > currentVersion` in `load`.
  - Add `init(from:)` with `decodeIfPresent` and defaults to the big structs, or a fixture test (below) that makes the break visible in CI. Effort: M.
- Verify: a unit test with a fixture `project.json` from 0.2.1 checked into `OpenCutTests/Fixtures` that must still decode (fails in CI when a field becomes required). Tests: a truncated JSON falls back to `.bak`; a `version: 99` file is refused and not overwritten.

## 5. Autosave has no lifecycle hook: edits from the last 0.7 s are lost when the app goes to the background
- Severity: Medium-High (frequent with sideloaded apps that get killed in the background, and with item 3)
- Evidence: `EditorModel.scheduleSave` waits 700 ms (EditorModel.swift:140-147) and a new edit cancels the previous task. Slider and gesture drags call `edit` many times, so the save only happens after the drag stops. `scenePhase` is not used anywhere (grep returns nothing). `saveNow` is only called by the timer and by `close()` (`:163`).
- Failure scenario: finish a drag, switch app within 0.7 s, or let iOS suspend and kill the process: the last edit is gone. A crash during an export or a stabilisation loses everything since the last quiet second.
- Fix: in `EditorView`, observe `@Environment(\.scenePhase)` and call `model.saveNow()` on `.inactive`/`.background`. Effort: S.
- Verify: unit test: `edit` then `saveNow` writes the file (already near ModelTests store tests); a UI test with `XCUIDevice.shared.press(.home)` then terminate then relaunch, checking the edit survived (the matrix lists "Interrupts" as a gap, ui-test-matrix.md:46).

## 6. Timeline thumbnails: cancelled generation is cached as the final result, and the cache never shrinks
- Severity: Medium (visible bug plus unbounded memory)
- Evidence:
  - `UI/EditorTimeline.swift:714-728`: `.task(id: key)` stores `result` in `TimelineMediaCache.shared.frames[key]` unconditionally.
  - `Engine/MediaTools.swift:112`: `try? await generator.image(...)` turns the `CancellationError` into a skipped frame. When the view's task is cancelled (key changes while the user trims or zooms), the function returns a short or empty array, and that array is cached forever for that key.
  - Memory: the key includes `sourceStart*10`, `sourceDuration*10` and `count` (`:698-700`); each trim or zoom step creates a new entry of up to 40 `CGImage`s at `height*2` (`MediaTools.frames`, `:104-114`). `TimelineMediaCache` (`:5-9`) has no limit and is not cleared on `close()`. A 5-second trim drag creates about 50 sets.
  - Same shape for waveforms: `MediaTools.waveform` returns `[]` on any failure (`:131-134`) and `[]` is cached under the file name (`:625`), so one failed read blanks the waveform until relaunch.
- Failure scenario: the user trims a clip, some blocks stay grey after returning to the same zoom; memory climbs during long edits on an iPhone with several 4K clips.
- Fix: in `ThumbnailStrip.task`, `guard !Task.isCancelled` and `!result.isEmpty` before storing; make `TimelineMediaCache` an LRU capped by total pixel count (about 64 MB) and clear it in `EditorModel.close()`; round `sourceStart`/`sourceDuration` in the key to the zoom tile. Effort: S for the guard, M for the LRU.
- Verify: unit test of the cache type (extract it from the view): insert beyond the cap and expect eviction; `frames` of a cancelled task must not return a cacheable result (make it `throws`). UI/performance test: scrolling and trimming with 50 clips (matrix item 10).

## 7. Proxy generation: duplicate concurrent exports, not cancelled on close, failures swallowed
- Severity: Medium (heat, battery, memory with several 4K clips)
- Evidence: `EditorModel.makeProxies` (EditorModel.swift:61-73) starts a new unstructured `Task` on every call: from `init` (`:57`) and from every `importMedia` (`:327`). Each call filters on "proxy file not there yet", so while the first export is running a second call (importing one more clip) starts a second `AVAssetExportSession` for the same file. The second `moveItem` in `MediaProxy.generate` (MediaProxy.swift:39) fails because the target exists, and `try?` (`:68`) hides it; the temporary `UUID.mp4` stays in `Proxies/`. The Task is not stored, so `close()` cannot cancel it: after the editor is closed, a 4K export keeps running. `MediaProxy.generate` has no `Task.checkCancellation` and does not remove its temporary file on error. Photos are not filtered by `needsProxy` (it checks `.video`), which is fine.
- Failure scenario: import 3 clips one after the other; 3 overlapping 4K to 720p transcodes run, the phone gets hot and the preview stutters; after closing the editor the work continues and the result is thrown away.
- Fix: keep one `proxyTask` and a `Set<String>` of names in flight in `EditorModel`; cancel it in `close()`; in `MediaProxy.generate`, remove the temporary file in a `catch`/`defer` and treat "target exists" as success; surface a toast when it fails (the preview silently stays on the original). Effort: S-M.
- Verify: unit test with a fake generator closure: two quick `makeProxies` calls generate each file once; `close()` cancels. Check that no stray `*.mp4` remains in `Proxies/` after a forced failure.

## 8. Package export leaves a full copy of the media in the temporary folder
- Severity: Medium (storage), with a smaller correctness point
- Evidence: `exportPackage` copies every used media file into `temporaryDirectory/<uuid>/<name>.opencutproj` (ProjectStore.swift:160-179). Nothing deletes it after the share sheet closes (`ProjectsView.swift:155-157`, `SharedPackage`). Each tap doubles the project's size on disk. Also, `fileExists` false is skipped with `continue` (`:175`), so a package can be exported with a missing file and no warning (see item 1). `importPackage` reports a `project.json` with unknown new keys or a too-new schema as "not a project" because decode runs before the version check (`:191-192`).
- Failure scenario: sharing a 3 GB project twice fills the device and iOS kills the app; low storage then makes `save` fail (the toast is shown but repeats every 0.7 s).
- Fix: delete the package folder in the share sheet's completion handler (`UIActivityViewController.completionWithItemsHandler`) and at app launch (clean `temporaryDirectory` of `*.opencutproj` and `captions-*`/`voice-*` files); count missing files and tell the user; decode only `version` first. Effort: S.
- Verify: unit test: after `exportPackage` + cleanup helper the temp folder is empty; import of a JSON with `version: 99` and an unknown required field returns `newerVersion`. UI test: share then dismiss leaves no `.opencutproj` (inspect via `UITestSeed` hook).

## 9. Picked media failures are invisible, and an empty project is created anyway
- Severity: Medium (the "Unknowns" list already says PhotosPicker file types are unverified)
- Evidence: `PickedFile.load` drops failing items with `try?` (ProjectsView.swift:25) and `createProject` creates the project first (`:301-308`). If every item fails (for example a Live Photo or a format without a `.movie`/`.image` representation), the user lands in an empty editor with no message. The temp copy keeps the picker's extension or `.dat` (`:16-17`); `MediaImporter.importFile` then throws `unsupported` for `.dat` (MediaTools.swift:38) and the toast is shown only for the importer, not for the skipped items.
- Failure scenario: in LiveContainer or with HEIC/ProRAW/Live Photos, the project opens empty and the user thinks the app lost the clips.
- Fix: return `(urls, failures)` from `PickedFile.load`, create the project only if at least one URL came back (or delete the empty project), and show "N arquivo(s) não puderam ser importados". Add a `.dat` sniff (`UTType(tag:)` / `AVURLAsset` probe) before giving up. Effort: S.
- Verify: unit test of the loader with a failing transferable (inject a closure); UI test with the document-picker seed using an unsupported file: toast text appears and no empty project is added.

## 10. Voice-over: interruptions and crashes lose the recording; meter task is not tied to the recorder
- Severity: Medium-Low
- Evidence: `VoiceRecorder` records to `temporaryDirectory/voice-<uuid>.m4a` (VoiceRecorder.swift:23) and only imports on the next tap (`EditorModel.swift:136-146`). There is no `AVAudioSession.interruptionNotification` observer and no `AVAudioRecorderDelegate`, so after a call or Siri the recorder stops while `isRecording` stays true, and the next tap imports a partial file, or `stop()` returns nil if shorter than 0.2 s (`:60`). The `setCategory`/`setActive` errors on stop are swallowed (`:59`), so playback can stay on `.playAndRecord` (earpiece route) after a failure. `close()` calls `recorder.stop()` and discards the result (`EditorModel.swift:162`), dropping a take in progress.
- Failure scenario: record 2 minutes, a call arrives, the take is partly lost, and the UI shows "recording". Closing the editor during a take throws it away.
- Fix: observe interruption and delegate callbacks in `VoiceRecorder` to end the take and import it; in `close()`, import the result of `stop()` instead of ignoring it. Effort: M.
- Verify: unit test with the interruption notification posted manually (recorder behind a protocol); UI test of "record, close editor, reopen" with a fake recorder that returns a canned file.

## 11. Captions: continuation can hang forever, and the recognition task is not retained or cancellable
- Severity: Medium-Low
- Evidence: `Captioner.words` resumes the continuation only on `result.isFinal` or an `error` (Captioner.swift:67-77). With `shouldReportPartialResults = false`, a cancelled or empty recognition can end with neither (nil result, nil error), and the `await` never returns, so `busy` ("Gerando legendas…") stays on and blocks the editor. The returned `SFSpeechRecognitionTask` is not kept (`:68`), so it cannot be cancelled, and the surrounding `Task` has no cancel UI (`EditorModel.swift:27-58`). `exportSound` also runs the export on the main actor (`:114-122`) for a whole project.
- Failure scenario: a video without speech or a recogniser that is interrupted by the system leaves the busy overlay forever. Only a force quit helps (and the 0.7 s save may not have run, see item 5).
- Fix: keep the task, wrap the call in `withTaskCancellationHandler { task.cancel() }`, add a timeout, and add a Cancel button to the busy overlay (the overlay already exists). Effort: M.
- Verify: unit test of `Captioner.words` behind a protocol: a recogniser that calls back with `(nil, nil)` must throw `noSpeech` after the timeout; a cancelled `Task` resumes the continuation.

## 12. Smaller risks worth one ticket
- Severity: Low
- `BlankVideo.url()` caches the Caches path in a static and never checks the file again (CompositionBuilder.swift:338-345). If iOS purges Caches while the app is alive, every preview and export fails with a build error until relaunch. Fix: check `fileExists` on each call (S).
- `ProjectStore.rename` and `delete` use `try?` (ProjectStore.swift:128,133-138), so a failed rename or delete is silent and the list is changed anyway (`summaries.removeAll`, `:129`). Return/throw and show a toast (S). `duplicate` also leaves a half-copied folder when `save` fails (`:149-150`) and copies `Proxies` and unused media (disk x2); copy only used media and clean up on error (S).
- `Exporter` has no free-space check and no cleanup of a half-written file on failure or cancel (Exporter.swift:67-90); a quick cancel then restart races on `session = nil` (`:91`) since the old `run` still finishes after `phase` is already `.idle`. Check `volumeAvailableCapacityForImportantUsageKey` (about 1.5x the estimated size) before starting, delete the partial `url` in the failure and cancel branches, and compare session identity before setting `nil` (S-M).
- `Segmenter.cutOut` runs a Vision request on every frame under one lock, at the render size (Keying.swift:78-107; FrameRenderer.swift:141). During a 4K export this serialises the compositor threads and is the likely slowest step in the "Unknowns" list; the failure branch returns the unmasked image without telling anyone. Fix: run it on a downscaled copy (about 512 px) and cache the last mask per source frame (M). Verify with `measure` on the 4K export, device only.
- `CompositionBuilder.cache` (the `[URL: Loaded]` at CompositionBuilder.swift:80) grows with every media URL for the life of the preview and is never trimmed after media is replaced by reverse, effects or proxies (S-M).

---

## Test gaps for the risky areas
- No test of `removeUnusedMedia` at all (items 1, 2); no test with a clipboard that outlives the editor.
- No fixture test of an old `project.json`; `oldProjectsWithoutMarkersStillDecode` only round-trips the current encoder (item 4).
- No test of corrupt, truncated or newer-version files in `ProjectStore.reload`/`load`/`importPackage` (items 4, 8).
- No scene-phase, background, kill-and-relaunch test (matrix "Interrupts", ui-test-matrix.md:46) (item 5).
- No concurrency test for `makeProxies` or for a cancelled thumbnail task (items 6, 7).
- No injectable seam for permissions (microphone, speech); a protocol plus fake would make items 3, 10 and 11 testable on the simulator.
- Export cancel, low disk space and 4K export are device-only; keep them in the device batch list (`specs/004-render-engine/quickstart.md`).

## Suggested order
1, 2, 5 (one small PR, S each) -> 6 guard + 7 -> 3 -> 4 -> 9, 8 -> 10, 11, 12.

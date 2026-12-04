# Squad A (Robustness): development report, cycle 2026-12-05

Branch: `worktree-agent-abc717f492c8c8231`. Unit tests (`-only-testing:OpenCutTests`): 156 tests, all green, on a cloned simulator
(`squad-a`) with `-derivedDataPath build-a`. No UI tests were run (none were essential for this scope).

## 1. Flaky `EngineTests.compositorDrawsTheRightClipAtEachMoment`

- CI evidence (run 47262546591): the first expectation failed, `r1 > 200` false at 0.5 s, on a runner where `buildsTheWholeTimeline`
  took 23 s. So the frame came back without the red source picture (black), i.e. the compositor was asked for a frame before the decoder
  had delivered the source frame. I could not reproduce it locally.
- Fix: `settledFrame(of:at:accept:)` in `EngineTests.swift` renders the frame again, with a new `AVAssetImageGenerator`, up to 5 times
  with growing waits (400 ms, 800 ms, ...) until the colour check holds. The expectations are unchanged and apply to the last attempt,
  so a real defect (wrong clip, no dissolve) still fails with the colour it drew.

## 2. Backlog 2: proxies

- `ProxyQueue` (`Engine/MediaProxy.swift`): one task, FIFO, set of names in flight (a name is never queued twice), failures counted and
  reported once when the queue empties (`onIdle`), `cancel()` stops the running export and forgets the queue.
- `EditorModel` owns the queue (injectable `proxyGenerator` for tests); `close()` cancels it; a toast "Não foi possível criar a cópia
  leve de N vídeo(s)..." is shown on failures; the preview is rebuilt when the queue is empty.
- `MediaProxy.generate`: removes its temporary file on any error (also on cancellation), checks `Task.checkCancellation` before the move,
  and treats "the proxy exists now" as success.
- Tests: each file made once when queued twice; file queued while running joins the run; failures counted/reported once and retried
  later; cancel stops the export and the second file never starts; closing the editor cancels; failure toast; a failed generation
  leaves `Proxies/` empty.

## 3. Backlog 4: unreadable projects, defaults, migration

- Already in the tree from the previous cycle (kept): `.bak` backup, fallback, refusing newer versions, `removeUnusedMedia` keeps
  `Proxies`/clipboard media, 0.2.1 fixture test.
- New: `ProjectStore.unreadable: [UnreadableProject]` (reasons `damaged`, `missingFile`, `newer`); folders with only `Media/` are
  listed too. Projects screen shows a row per item with **Recuperar** (when `canRecover`) and **Excluir** (with confirmation).
  `recover` rebuilds a project from the media files in the folder (videos/photos become main-track clips in name order), moves the
  damaged file aside to `project.json.damaged`. A `newer` folder is never recoverable (it would be overwritten).
- `Model/LenientDecoding.swift`: `init(from:)` with defaults for every Codable struct (22 structs) through the `LenientFields` helper:
  a missing key keeps the property default; required keys (ids of media, `media`, `sourceDuration`, `text`, `content`, ...) still fail.
  Encoding is unchanged (synthesized). The struct bodies in `Project.swift` were not touched, to avoid merge conflicts with squads B and F.
  **Merge note for leadership:** a property added to a struct by another squad is NOT decoded until it is added to that struct's
  `init(from:)` in `LenientDecoding.swift`. The test `everyStoredPropertyIsDecoded` fails with the exact missing key
  ("Clip.gap is not read by its init(from:)"); it only knows the types in `richProject()`, so squads adding a new Codable struct
  should add it to that test. After merging B and F, run the unit tests and fix those failures first.
- `ProjectMigration` (same file): `steps[n]` turns version n into n+1; `ProjectStore.decode` runs it. `Project.currentVersion` stays 1
  (no format change yet), so the table is empty; the mechanism is tested with injected steps.
- `importPackage` now decodes with the version check first (a v99 package with unknown keys reports "newer", not "not a project").
- Tests: damaged row + delete, backup still opens, newer is listed and not recoverable, media-only folder, recover rebuilds from media,
  recover without media fails and keeps the folder, full-project round trip, every property decoded, missing keys keep defaults,
  missing required key fails, migration order, missing step, current version untouched, v99 package.

## 4. Backlog 5: captions and voice-over

- `Captioner.recognize(timeout:start:)` (pure, protocol-free: `start` closure gets a `deliver` callback and returns a handle):
  first event wins, task cancellation cancels the recogniser and throws `CancellationError` (also when cancelled before the
  continuation is installed), a timeout (`max(30 s, 2 x audio + 30 s)`) cancels the recogniser and throws `CaptionError.timedOut`.
  `words(in:locale:audioSeconds:)` uses it. The recognition result with neither final nor error no longer hangs.
- `EditorModel.generateCaptions` runs in a stored task; `cancelBusy()`; the busy overlay shows a **Cancelar** button while the
  task is cancellable (`busyCancellable`); `close()` cancels it; "Legendas canceladas." toast.
- `VoiceRecorder` now has an `AudioCaptureBackend` protocol (real: `SystemAudioCapture`), observes
  `AVAudioSession.interruptionNotification` (began), ends the take and hands it to `onInterrupted`; `EditorModel` imports it as a
  voice-over where the recording began and shows a toast. `close()` during a take imports it (then saves and cleans unused media).
  Session restore falls back to `setActive(false)` when `setCategory(.playback)` fails.
- Tests: timeout, cancel (before and after start), result from another thread / immediate, first event wins, start throws, timeout
  formula; recorder stop/short take/interruption/notification; interruption imports a voice-over; closing during a take keeps it.

## 5. Backlog 6 rest and 16: caches

- `LRUCache` (Support) + `Engine/MediaCache.swift` (`TimelineMediaCache` moved out of `EditorTimeline.swift`, the only change to D's
  file is deleting that class at the top): frames capped by pixel count (16 M pixels, about 64 MB), waveforms by count (64), least
  recently used evicted; `close()` clears the shared cache. A failed (empty) waveform is not cached (this was already true; now tested).
  The API used by the views (`frames[key]`, `waveforms[key]`, `storeFrames`, `storeWaveform`) is unchanged.
- `CompositionBuilder`: asset cache is an LRU of 48 entries; a cached asset whose file no longer exists is loaded again.
- `BlankVideo.url(in:)`: checks the file on every call and writes it again when purged.
- Tests: LRU order, oversize newest entry kept, replacing a key, pixel cap, clearing, waveform failure, close clears, blank video rewritten.

## 6. Backlog 7 (picker failures)

- `PickedFile.load` now returns `PickResult` (urls + failure count); generic `PickResult.load(items, using:)` is unit-tested.
  `ProjectsView.createProject` loads first: if nothing could be read, no project is created and the user is told; if the importer
  rejects every file, the empty project is deleted and the importer's message is shown; partial failures show "N arquivo(s) não
  puderam ser importados." in the editor. `EditorView` picker reports skipped files too.
- Not done: the `.dat` sniff (probing an extension-less file with `AVURLAsset`); it needs real PhotosPicker items (device batch).

## 7. Backlog 8 and 16: packages, rename/delete/duplicate, export

- `exportPackageReport` (`PackageExport(url, missing)`): missing media is counted and reported in a toast; a failed export removes
  its temporary folder. `ShareSheet.onFinish` (completion handler) and the sheet's `onDismiss` delete the package folder; app launch
  runs `ProjectStore.cleanTemporaryFiles()` (package folders, `captions-*`, `voice-*`). `temporaryRoot` is injectable.
- `delete`, `rename` now `throws`; errors are shown as toasts ("Não foi possível renomear/excluir: ..."), the list changes only on
  success. `duplicate` copies only the used media (not `Proxies`, not unused files) and removes the half copy on failure.
- `Exporter`: `ExportSpace` estimates the size (bitrate by resolution, HEVC x0.6, +25 % margin, 5 MB floor) and fails before building
  when `volumeAvailableCapacityForImportantUsage` is lower ("Sem espaço para exportar..."); the partial output file is deleted when
  the export fails or is cancelled. `availableSpace` is injectable.
- Tests: discard empties temp, launch cleanup keeps unrelated files, failed export cleans up, missing media listed, duplicate used
  media only, failed duplicate leaves no folder, failed delete keeps the row (read-only folder), rename errors, space estimate order of
  magnitude, full disk stops before starting, cancelled export leaves no partial file.

## Docs, help, strings

- `docs/guide/troubleshooting.md` and `docs/en/guide/troubleshooting.md`: 6 new entries (project that will not open, captions stuck,
  voice-over interrupted, no space to export, media not imported, package with missing files).
- `Help/HelpContent.swift`: one new topic `safety` ("Se algo der errado") appended after `keys`; existing topic bodies untouched
  (squad E edits that file: it is a pure addition).
- `Localizable.xcstrings`: 21 new keys (pt-BR key + English value) incl. the new help body.

## Skipped / not covered

- Segmenter downscale: device-only, as agreed.
- `.dat` sniff for picked files (above).
- No unit test for the builder's 48-entry asset cache (the LRU itself is tested; a 49-file build is slow) and none for the
  `AVAudioSession` category fallback (needs a device).
- Voice-over `AVAudioRecorderDelegate` callbacks (encode errors) are not handled; only system interruptions.
- Device batch additions: real call interruption of a recording; recogniser timeout on a long project; low-disk export.

# Squad C (Engine/Export), cycle 2026-12-05

Unit tests: 114 tests in 24 suites pass (`-only-testing:OpenCutTests`, simulator clone squad-c). New file `app/OpenCutTests/ExportLookDuckTests.swift`.

## 20. Export presets, save frame, GIF: done
- Presets (`Model/ExportPresets.swift`): Redes sociais (1080p30 H.264), YouTube 1080p60, YouTube 4K (HEVC 30), Rápido (720p30), Arquivo pequeno (720p24 HEVC). They set resolution, frame rate and codec only; the canvas aspect is not touched. Capsule row at the top of the export settings; the active one is highlighted when settings match.
- GIF (`Exporter.startGIF`): 480 px short side, 12 fps, at most 15 s from the start, via `AVAssetImageGenerator` on the same composition and custom compositor, written with ImageIO (loops forever). Progress and cancel reuse the export phase UI; the result goes through the existing ShareLink.
- Save current frame (`Exporter.frame(of:at:)`): PNG at export resolution at the playhead, then a ShareLink ("Salvar Imagem" in the share sheet puts it in Photos). No Photos permission needed.
- Tests: preset uniqueness and matching, GIF frame times (spacing, 15 s cap, tiny/empty durations), frame delay.
- Device-only unknowns: `AVAssetImageGenerator` with the custom `AVVideoCompositing` (frame and GIF paths), GIF size/time for 15 s, memory while holding 180 frames.

## 21. Audio ducking: done
- Model: `AudioItem.ducking: AudioDucking?` (nil = off; optional so old projects decode), `amount` 0.1...0.95 (default 0.6 drop).
- Pure maths in `Model/Ducking.swift`: trigger merge/clip (`intervals`), duck breakpoints (`gainPoints`: attack 0.2 s before speech, release 0.5 s after, speech at item start begins low, release truncated at item end), `envelope` = volume x fades x duck as breakpoints.
- Engine: `CompositionBuilder` collects "sound" spans (unmuted main clips with audio, overlay clip audio, non-music audio items) and, for music items with ducking, plays the envelope as straight ramps (`setEnvelope`). Items without ducking keep the old `setVolume` path.
- UI: Volume panel, music item only: toggle "Abaixar sob a voz" + slider "Quanto abaixar".
- Tests: no triggers, ramp shape, merge, clipping, speech at start/end, envelope product, backward-compatible decode.
- Decision to review: main-track clips count as triggers. Opt-in per item, so left as is; narrow to voice-over only if preferred.
- Device-only unknowns: audible quality of the 0.2/0.5 s ramps; mix swap in `PreviewPlayer` during playback.

## 22. LUT import: done
- `Model/CubeLUT.swift`: `.cube` parser (comments, TITLE, DOMAIN_MIN/MAX, LUT_1D/3D_SIZE and input range, size limits, pt-BR error messages); `cubeData()` gives the float RGBA cube for `CIColorCubeWithColorSpace` (1D tables expanded per channel to 33^3; output mapped from the file domain to 0...1).
- Storage: copy at `Media/lut-<uuid>.cube`, listed in `Project.luts: [ImportedLUT]?` (id = file name, name from TITLE or file name). `removeUnusedMedia` and `exportPackage` keep/copy those files. Filter id is `lut:<file>`, so intensity slider and "apply to all" work unchanged.
- Render: `RenderPlan.luts`, `RenderCaches.lut` (parsed once, failures cached), `FrameRenderer.applyLUT` with the intensity dissolve. A missing file leaves the picture unchanged.
- UI: Filters panel: imported looks after the built-ins, tile "Importar .cube" opens a file importer and applies the look to the selected clip.
- Tests: 3D and 1D parse, domain mapping, error cases, id round trip, Core Image really applies an inverting cube, Codable defaults.
- Limits: no thumbnail for imported looks; a clip with a LUT look pasted into another project loses the look; no delete-LUT UI.
- Device-only unknowns: `.cube` picker types in LiveContainer; colour match vs other editors (sRGB cube space assumed); preview speed with 65^3 cubes.

## Also
- Localizable.xcstrings: pt-BR keys with English values for all new strings; help bodies for audio/looks/export extended (keys renamed with their English text). Docs: `docs/guide` and `docs/en/guide` export, audio, looks. No version numbers or media touched.

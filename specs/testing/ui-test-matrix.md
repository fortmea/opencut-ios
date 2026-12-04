# UI tests: interaction matrix and roadmap

The UI suite (`app/OpenCutUITests`, scheme `OpenCutUI`) drives the real app on a simulator with
gestures: taps, long-press drags, pinch, rotate, slider drags. The app exposes its state through
accessibility identifiers and values (`k=v;k=v`); a DEBUG-only seed (`-UITestScenario basic|library|blank`)
builds a project with generated media and a hidden field (`debug-seek`) moves the playhead exactly.

Run: `xcodebuild test -project OpenCut.xcodeproj -scheme OpenCutUI -destination 'platform=iOS Simulator,name=iPhone 17'`
(~10 s per test; ~15 min for everything). One simulator at a time; run `xcrun simctl shutdown all` if it reports "Busy".

## Matrix (interaction → suite)

| Area | Interactions | Suite | Status |
|---|---|---|---|
| Timeline | tap select (clip/overlay/text/audio), tap again, tap empty, chevron deselect | TimelineTests | covered |
| Timeline | scroll seeks, pinch zoom, zoom clamp, time label | TimelineTests | covered |
| Timeline | trim leading/trailing (clip, overlay, text, audio), limit by media, one undo step | TimelineTests | covered |
| Timeline | long-press drag: move overlay/audio in time, reorder main clips, not before 0 | TimelineTests | covered |
| Layers | vertical drag up/down, overlap goes to another layer, layer buttons | TimelineTests | covered |
| Timeline | transition marker, add-media button | TimelineTests | covered |
| Timeline | height grip, pinned main track with many layers, selection scrolls into view | TimelineDragTests | covered |
| Timeline | layer drag drop row/badge/limit toast, edge auto-scroll, reorder marker | TimelineDragTests | covered |
| Audio | fade in/out handles on the timeline (one undo step, clamp, trim still works) | TimelineDragTests | covered |
| Preview | tap select overlay/main clip, tap outside deselect | PreviewTests | covered |
| Preview | drag, pinch, rotate, snap, one undo step, keyframes, play/pause | PreviewTests | covered |
| Preview | tap on the selected item keeps it; open panel follows a new selection | PanelsLayoutTests | covered |
| Panels | scrub bar moves the playhead; Transform sliders in two columns; Speed presets all on screen | PanelsLayoutTests | covered |
| Tool bar | pinned Excluir/Camada, reason toast on disabled tool, empty-project add button | PanelsLayoutTests | covered |
| iPad | panel as sidebar beside the timeline (run on an iPad simulator; skipped on iPhone) | PanelsLayoutTests | covered |
| Clip tools | split, duplicate, delete, move back/forward, tool set per selection | ClipToolTests | covered |
| Clip tools | speed presets/slider/curves, volume/mute, animation in/out, filters, adjust, effects | ClipToolTests | covered |
| Clip tools | transform sliders, crop/rotate/flip, blend, chroma key, mask, remove background | ClipToolTests | covered |
| Clip tools | transition panel, extract audio, freeze, reverse, stabilise | ClipToolTests | covered |
| Text/audio | add text, edit text, stickers, captions panel | TextAudioTests | covered |
| Audio | volume, speed, split/duplicate/delete, voice and beats panels | TextAudioTests | covered |
| Multi-select | enter, pick, duplicate, mute, delete, leave, disabled state | MultiSelectTests | covered |
| Projects | open, close, empty project, duplicate/delete, rename, canvas, background, export panel | ProjectTests | covered |
| Features | markers add/jump/remove, resume shortcut, audio-only export | FeatureTests | covered |
| Clipboard | copy/paste clip and overlay | ClipboardTests | covered |
| Undo | undo/redo, redo cleared by new edit, slider = one step | UndoTests | covered |

Estimated coverage of distinct user interactions: ~85 % (about 90 of ~105 listed in the matrix above and the roadmap below).

## Roadmap (not yet automated)

1. Photo picker and Files picker flows (system UI; needs fixtures in the simulator photo library).
2. Export end to end: run, progress, cancel, "export again", saved file exists; resolution/fps menu.
3. Captions: run recognition (needs on-device speech model), edit/delete cues.
4. Text styling: every preset, colours, font size, alignment, stroke/glow/shadow sliders.
5. Transitions: every kind and "apply to all"; transition on overlaps.
6. Project library: import project package, share package, context menu rename, delete confirmation text.
7. iPad: pointer/keyboard, rotation; landscape iPhone (layout exists, no UI test yet).
8. Interrupts: app background/foreground during playback and export; low storage; incoming call.
9. Accessibility: VoiceOver labels on every tool, Dynamic Type XL, Reduce Motion. (Machine state strings are now only attached under `-UITestScenario`: `View.machineState`.)
10. Performance baselines (`measure`): scroll with 50 clips, preview rebuild time, export time 1080p/4K (device only).
11. Localisation: run the whole suite once in English (`-AppleLanguages (en)`).
12. Visual snapshots of rendered frames for filters, masks and blend modes (engine tests already cover pixels).
13. Device batch: heat, memory, background removal frame rate, PhotosPicker file types.
14. Hardware keyboard shortcuts (space, ⌘Z, ⌘C/X/V, ⌘D, ⌘B, ⌘M, arrows) and file drag-and-drop onto the editor (iPad).
15. Copy/paste between two projects (media copied across); proxies for 4K (needs a 4K sample on device).

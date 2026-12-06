# Release v0.6.0 (2026-12-06)

- Contents: cycles 2026-12-06 (039–041), 2026-12-07 (on-device AI, 042–051) and 2026-12-08 (model packs, 052–054).
- `release.yml` (tag `v0.6.0`): unit tests, unsigned `OpenCut.ipa`, GitHub release with generated notes.
- `model-packs.yml` with input `tag=v0.6.0`: attaches `RIFE.opencutmodel.zip` and its `.sha256` to the release
  (optional pack for "Câmera lenta suave"; imported by the user in Ajustes → Modelos de IA).

## UI tests in CI (first full run, main)

- 80 tests passed, 6 failed. All six were fixed:
  - "0.5x"/"0.25x" matched both the speed presets and the new smooth slow motion buttons. The slow motion buttons
    now have their own accessibility label ("Câmera lenta suave, 0.5x"), which also helps VoiceOver.
  - Help list: lazy, more topics → the test scrolls to each one.
  - Tool tiles: only tiles wholly inside the scrolling bar are compared (a half-scrolled tile reaches under the
    pinned buttons).
  - Resume shortcut: the first "library" launch builds the media under the "preparing" overlay; the test waits.
  - Volume/mute passed on re-run (not reproduced).
- `ui-tests.yml` gained the input `only` (comma separated `Class` or `Class/test`) and prints the steps before
  each failure in the job log (the result bundle artifact is not reachable from a cloud session).

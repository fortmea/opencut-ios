# 041 Engine polish (ducking trigger, Seguir objeto, LUT management)

Cycle 2026-12-06, squad I. Closes the gaps listed in `specs/pipeline/2026-12-05/03-dev-C.md` and `03-dev-F.md`.

## Goal

Make three engine features behave the way a user expects: the music ducks under speech (not under everything),
the subject follower follows the subject the user pointed at, and imported LUT looks can be previewed, deleted and
travel with a pasted clip.

## A. Ducking trigger

Per item choice "Abaixar sob": **Narração** or **Todo o som**.

- Model: `AudioDucking.trigger: DuckTrigger` (`.voice`, `.allSound`), default `.voice` for new items.
- `.voice` triggers are the audio items with role `.voiceover` (recorded voice-over and text to speech both use it).
  `.allSound` triggers are what 2026-12-05 used: unmuted main clips with audio, overlay clip audio and every
  non-music audio item.
- Migration: `AudioDucking` decodes `trigger` with `decodeIfPresent` (`LenientDecoding.swift`); a missing key means
  `.allSound`, so a project saved before this change sounds the same. No version bump (key-level default).
  Encoding always writes the key.
- UI: under the ducking toggle, a segmented picker (id `ducking-trigger`).
- Acceptance: pure test of trigger selection (voice vs all), decode of old JSON gives `.allSound`, a new item is `.voice`,
  round trip keeps the choice, existing ramp tests unchanged.

## B. Seguir objeto

- The user taps **Seguir objeto**; the panel closes, the preview shows a hint "Toque no objeto" with Cancel; a tap on
  the preview picks the subject. The tap is mapped back through the clip's current motion (keyframes, scale, rotation),
  fit, rotation steps, flips and crop to a point in the source picture; a box of 20 % around it (clamped inside) is the
  initial box for Vision. A tap outside the clip's picture keeps waiting.
- Tracking runs from the playhead to the end of the clip (frames before the playhead hold the first position; put the
  playhead at the clip start to cover all of it). Progress (0...1 by source time) is shown in the busy overlay with a
  Cancel button; cancelling stops the reader and changes nothing.
- Time mapping honours speed curves: source offset to timeline time through `Clip.speedSlices`
  (`Tracking.localTime(ofSourceOffset:slices:)`, pure).
- Result is one undo step as before (`edit`).
- Non-goals: re-detecting when the subject is lost, several subjects, tracking backwards from the playhead.
- Acceptance: pure tests for point mapping (identity, scale, offset, rotation, crop, flips, outside), box clamping,
  time mapping with and without curve; a UI test for the pick flow if the seed scenario allows it.

## C. LUT management

- Thumbnail: the tile of an imported look shows the built-in test card through the look (`LookPreview.lut(URL)`).
- Delete: context menu "Excluir look" on the tile. One `edit`: removes the look from `project.luts` and sets
  `filter = nil` on every main and overlay clip that used it. The `.cube` file is deleted by the existing
  unused-media cleanup when the editor closes, so undo keeps working during the session. After closing, the file is gone.
- Paste between projects: copy stores the `ImportedLUT` entries the content uses (`ProjectStore.clipboardLUTs`); paste
  copies the `.cube` file into the target media folder (if absent) and registers the look in the target project in the
  same undo step. `removeUnusedMedia` keeps files the clipboard still needs. If the source file is gone, the clip is
  pasted and the look renders as no change (as for a missing file today).
- Non-goals: renaming looks, sharing looks between projects other than by paste, thumbnails from the user's footage.

## Decisions

- Default is Narração because the common case is music under a voice; existing items keep today's behaviour.
- Deleting a look keeps the file until the editor closes (cheap undo, no tombstones).
- Subject chosen by tap instead of saliency; the saliency pick rarely matched the user's intent.

## Risks

- Vision tracking quality and the 20 % box size on real footage (device only).
- Mapping taps through crop plus rotation plus flips is only tested with synthetic data.
- Preview-area tap routing: picking mode must win over selection and play toggling.

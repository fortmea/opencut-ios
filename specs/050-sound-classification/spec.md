# 050 Sound classification (sound markers, ducking under detected speech)

Cycle 2026-12-07, squad L. Builds on 033 (markers) and 041 (ducking trigger).

## Goal

Use Apple's built-in sound classifier (`SoundAnalysis`, `SNClassifySoundRequest(classifierIdentifier: .version1)`,
on the device) to (a) put named markers where laughter, applause, music or speech happens, and (b) let music duck
only where speech is actually heard in clips, not under every clip with sound.

## User stories

- As an editor of a stand-up or party video, I tap **Sons → Marcar sons** and get markers named "Risadas" and
  "Aplausos" on the ruler, and jump between them with the marker buttons.
- As an editor with a vlog under music, I choose **Abaixar sob: Fala** and the music dips only while someone talks in
  the clips (and under voice-overs), not under wind or street noise.

## Acceptance criteria

### Sound markers

- Tool **Sons** (project tools, no selection) opens the panel: toggles **Risadas**, **Aplausos**, **Música**, **Fala**
  (ids `sounds-<group>`; laughter and applause on by default), button **Marcar sons** (id `sounds-mark`), and
  **Apagar marcadores de sons** (id `sounds-clear`) when there are labelled markers.
- The project's mix (same composition and audio mix as export) is exported to audio like captions do, decoded, and
  classified (windows of about 1 s, overlap 0.5).
- Pure (`Model/SoundClasses.swift`, tested):
  - Groups of classifier identifiers: laughter (`laughter`, `baby_laughter`, `belly_laugh`, `chuckle_chortle`,
    `giggling`, `snicker`), applause (`applause`, `clapping`, `cheering`), music (`music`, `singing`), speech
    (`speech`, `shout`, `yell`, `whispering`). A group's confidence in a window is its most confident identifier.
  - Thresholds: 0.5 (laughter, applause, speech), 0.6 (music). Windows at or above it merge when they overlap or are
    ≤ 0.75 s apart.
  - A marker at the start of each detection lasting at least 0.5 s (laughter, applause) or 1.5 s (music, speech),
    labelled with the group's name, never within 1 s of another marker (new or existing), at most 60 per run.
- Markers are ordinary markers (`Project.markers`) plus a label (`Project.markerLabels: [MarkerLabel]?`, time + text).
  Adding is **one undo step**. The ruler draws the label next to the flag; jumping to a labelled marker shows its label
  in a toast. Removing a marker with the Marcador button drops its label; ripple delete moves labels with their markers;
  **Apagar marcadores de sons** removes only labelled markers (one undo step).

### Ducking under detected speech

- The volume panel's **Abaixar sob** picker has three choices: **Narração**, **Fala**, **Todo o som**.
- **Fala** = voice-overs (as Narração) **plus** spans where speech was detected in the sound of main clips (also inside
  groups), overlay clips and non-music audio items, mapped from source time to the timeline through each piece's
  speed or speed curve (`SoundDetection.timelineSpans`). Muted or silent pieces do not count.
- Choosing **Fala** analyses every candidate file not analysed yet (busy overlay with progress and Cancel), then stores
  the spans and switches the item in **one undo step**. When all files are analysed already, the choice is immediate.
  Under the picker, **Analisar** (new clips without analysis) or **Analisar de novo** (all files) re-runs the analysis.
- Storage (charter: analysis is stored only when applied): `Project.detectedSpeech: [DetectedSpeech]?`, one entry per
  media **file name** with speech spans in source seconds. Keyed by file, the spans survive split, trim, duplicate,
  copy/paste and speed changes; a reversed clip or replaced media is a new file and has no entry. Entries for files the
  project no longer uses are pruned whenever new analysis is stored.
- Compatibility: the choice is stored as `trigger: .voice` + `AudioDucking.detectedSpeech: true`. An app version that does
  not know the flag ignores it and ducks under voice-overs (no decoding failure, unlike a new enum case). New fields are
  optional, decoded in `LenientDecoding.swift`; old files decode with them nil.

## Non-goals

- Custom classifiers, choosing any of the ~300 classes, per-class colours on the ruler, editing marker labels by hand.
- Ducking under laughter/music; detecting speech in the music item itself.
- Live (during playback) classification.

## Design decisions

- Whole-mix analysis for markers (times are timeline times directly, and the user marks what they hear); per-file
  analysis for ducking (spans must follow clips when they move).
- Labels as a parallel optional list keyed by time (with the marker tolerance of 0.15 s), so `markers: [Double]?` keeps its
  format and old versions keep reading markers.
- The identifier list is matched by string; identifiers that do not exist in the classifier are simply never reported.

## Risks

- Exact identifier names of `version1` (e.g. whether `cheering` or `whispering` exist): unmatched names are harmless.
- `SNAudioFileAnalyzer.analyze()` is synchronous and cannot be cancelled mid-file from our cancel (the result is dropped).
- Classifier accuracy on music-heavy mixes (speech under music) may be lower.

## Device-only checks

- Markers on a clip with laughter and applause land within about a second of the event.
- Music under a talking-head clip with **Fala**: ducks while talking, back up in pauses longer than ~0.7 s.
- Analysis time for a 10-minute project.

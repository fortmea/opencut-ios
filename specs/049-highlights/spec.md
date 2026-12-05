# 049 Highlights (auto cut of the best moments)

Cycle 2026-12-07, squad L.

## Goal

From long raw footage on the main track, one tap builds a short reel (15, 30 or 60 s) of the best moments:
scene cuts are found with Vision feature prints, moments are scored (aesthetics, faces, sharpness, motion,
exposure), the best pieces fill the target length, and the cuts can land on the beats of the project's music.
Everything runs on the device.

## User stories

- As someone with three minutes of holiday clips, I tap **Destaques**, choose 30 s, and get a 30 s edit of the
  best bits, in the order they happened.
- As someone with a song whose beats are marked, I turn on **Cortar nas batidas da música** and the cuts fall on
  the rhythm.
- As someone who does not like the result, one Desfazer gives me my original main track back.

## Acceptance criteria

- Tool **Destaques** (project tools, no selection; enabled when the main track has clips) opens the panel:
  duration picker 15/30/60 s (id `highlights-target`), toggle **Cortar nas batidas da música** (id
  `highlights-beats`, disabled with an explanation when no music item has beats), button **Criar destaques**
  (id `highlights-create`), and a note that the main track is replaced and undo restores it.
- Sources: main-track video clips (not gaps, groups or photos), each analysed over its used source range.
- Sampling: 2 frames per second, at most 240 per clip (`Highlights.sampleTimes`).
- Per frame (`Engine/HighlightAnalyzer.swift`): `VNGenerateImageFeaturePrintRequest` (distance to the previous frame =
  change), `VNDetectFaceRectanglesRequest` (face count), `VNCalculateImageAestheticsScoresRequest` (overall score and
  utility flag; after one failure the analyser stops asking and the score falls back to sharpness), Core Image
  `CIEdges` + `CIAreaAverage` (sharpness) and `CIAreaAverage` (brightness).
- Pure algorithm (`Model/Highlights.swift`, tested):
  - **Score** per frame ≈ 0.45 beauty (aesthetics mapped to 0…1, or relative sharpness) + 0.2 faces (0, 1, 2+) +
    0.15 motion (change relative to the clip's median: rising to 2× the median, then falling, so a cut is not "motion")
    + 0.1 sharpness + 0.1 exposure (mid-grey best); −0.3 for utility pictures.
  - **Scenes**: a frame whose change is ≥ 3× the median change (and ≥ 0.05) starts a new scene; the cut is halfway
    between the two frames.
  - **Candidates**: one per scene at least 1 s long: its best window of up to `pieceLength(target)` = clamp(target/8, 2, 5) s
    (highest mean frame score).
  - **Selection**: candidates by score (ties: earlier first) until the target is reached; the last piece is shortened
    (around its middle) to fit when at least 1 s is left; then back in story order (clip order, then time). With too
    little material every candidate is used.
  - **Beat snapping**: walking the reel from 0, each piece's end moves to the nearest beat within 0.6 s, as long as the
    piece stays ≥ 1 s and inside its scene. Beats are the timeline beats of the first music item with beats (feature
    `BeatDetector`), which play from the reel's start.
- **Result**: the main track is replaced by the picks (`Project.applyHighlights`), **one undo step**. Each piece is a
  copy of its clip (filter, adjustments, effects, crop, mask, volume, stabilization kept) at speed 1 with no speed curve,
  keyframes, animations, fades or transition (they belonged to the old timing). Overlays, texts, captions, audio and
  markers stay where they are. Photos, gaps and groups leave the main track.
- Progress (0…1 over all clips) in the busy overlay, with Cancel; cancelling changes nothing. An unreadable clip is
  skipped; if none can be read, an error toast.

## Decision: replace the main track (not a new project)

Replacing the main track as one undo step is the cheapest safe option: no new project, no navigation, the user can
compare with Desfazer/Refazer, and music already in the project stays and drives beat snapping. A "new project" variant
would need `ProjectStore` copies of media and navigation from the editor; deferred.

## Non-goals

- Using speech/transcripts to pick moments (squad M's assistant can add that).
- Reordering for story beyond source order; transitions between pieces; automatic music choice.
- Analysing photos or the inside of groups.

## Risks

- `VNCalculateImageAestheticsScoresRequest` may be missing or fail on some devices/simulators: fallback to sharpness.
- The feature-print distance scale differs by revision: the scene threshold is relative (median-based), not absolute.
- Analysis time: about 4 Vision requests per frame; a 5-minute clip is 240 frames (capped).
- Texts and captions positioned for the old timeline will no longer match the picture (documented; undo restores).

## Device-only checks

- Reel quality on mixed footage (people, landscapes, screen recordings).
- Time and heat for 5 minutes of 4K footage.
- Beat snapping audibly on the beat with a marked song.

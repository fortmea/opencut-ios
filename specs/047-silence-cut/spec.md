# 047 Silence and filler-word cut

Cycle 2026-12-07, squad K (Speech). Charter: `specs/pipeline/2026-12-07/00-charter.md`.

## Goal

Remove silences and filler words from talking-head footage: analyse the main track's sound on the device, propose
stretches to cut, let the user review each one, then cut the ticked ones in one undo step.

## User stories

- As a creator I tap Silêncios, Analisar, and get a list of silent stretches; I untick the pauses I want to keep and tap
  Cortar; the dead air is gone and everything after it stays in sync.
- As a creator I also remove "hum", "ãh", "um", "uh"; words that are also real words ("é", "tipo", "né", "like",
  "you know") are proposed but unticked, so I check them one by one.
- If I edit the main track after analysing, applying is refused (the times no longer match) and I analyse again.

## Design

- Pure maths in `Model/SilenceCut.swift`:
  - `LevelMeter`: RMS per 20 ms window, fed in chunks (no full sample array in memory).
  - `silences(levels:window:settings:)`: runs of windows below the threshold (dBFS, default −40) lasting at least the
    minimum silence (default 0.6 s), shrunk by the padding (default 0.15 s) on each side except at the very start/end.
  - Fillers: default list per language (pt: é, ãh, hum, tipo, né; en: um, uh, like, you know; others: empty),
    editable as a comma list in the panel; matching is case- and punctuation-insensitive (accents kept: "e" is not
    "é"), multi-word phrases first; ambiguous fillers start unticked.
  - `eligibleSpans(clips)`: only video clips whose sound is heard (has audio, not muted, volume > 0), not gaps, photos
    or compound clips, minus the time shared with transitions. Proposals are clipped to these spans.
  - `proposals(...)`: silences (merged) + filler cuts, in time order.
  - `Project.cutMainSpans(_:)`: union of the spans, clipped to eligible spans, applied from last to first. Each piece
    lies inside one main clip: the clip is split at the piece's edges (`Project.split`, so speed and speed curves map
    to the right source), a sliver under `Timeline.minimumDuration` at either side goes with the cut, and the middle
    part is removed with the existing `rippleDeleteClip`.
- Sync decision: **ripple like "Excluir e fechar espaço"**. Overlays, texts, audio and markers that start at or after
  a cut move earlier by its length; markers inside a cut are dropped; captions entirely inside a cut are removed (they
  were the removed words); other items that start before or inside a cut keep their start (music keeps playing across
  the cut). This matches what users already know from ripple delete and never touches overlays' content.
- Engine: `Engine/SoundLevels.swift` reads the mixed-down main-track sound (`CompositionBuilder` on a copy of the
  project with only the main track, exported with `Captioner.exportSound`) in 64 k-frame chunks. Filler words use
  `SpeechTranscription.words` (045) on the same file, with the speech permission flow.
- Editor: `Editor/EditorModel+SilenceCut.swift`: `analyzeCuts` (busy overlay, returns `CutAnalysis` = analysed clips
  + proposals; nothing changes) and `applyCuts` (refuses if `project.clips` changed; one `edit`; toast with seconds
  removed).
- UI: tool **Silêncios** in the project tool bar (no selection) opens `Panel.silenceCut` (`UI/SilenceCutPanel.swift`):
  options (silences on/off with threshold, minimum and margin sliders; fillers on/off with language and list), Analisar
  (id `silence-analyze`), then the review list (rows id `silence-cut-row`, tap the circle to toggle, tap the row to seek),
  Marcar/Desmarcar todos, Voltar, Cortar N (id `silence-apply`). The panel does not follow the selection.

## Acceptance criteria

- Pure tests: meter windows/partial window/chunk independence, dB, silences with padding/edges/threshold, filler
  defaults, list parsing, matching (case, punctuation, phrases, accents, ambiguity), eligible spans (transitions,
  photos, gaps, muted, no audio), clip/union, proposals, cutting (source times, ripple of overlays/audio/markers,
  captions inside removed, several cuts, edges, across two clips, speed 2×, ineligible clips untouched).
- Editor tests: apply is one undo step and skips unticked cuts; changed main track refused; nothing ticked → no step;
  analysis with no eligible clip → toast.

## Non-goals

- Cutting overlay or audio-track sound; adaptive thresholds; noise gating; jump-cut zoom; analysing inside compound
  clips from outside (open the group first).

## Risks

- Speech recognisers often drop hesitations ("um", "hum") from transcripts, so filler detection may find fewer than
  expected; silences work regardless.
- Long timelines: one export of the main-track sound plus a linear pass; speech recognition time as captions.

## Device-only checks

1. A 1-minute talking clip: proposals look right at −40 dB; applying keeps lips in sync after each cut.
2. Fillers in pt-BR and en-US: what the recognisers actually report.
3. Music track and captions after a cut: music continues, captions after the cut stay aligned.

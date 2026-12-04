# Feature Specification: Clipes compostos (grupos na faixa principal)

**Feature Branch**: `039-compound-clips`

**Created**: 2026-12-06

**Status**: Implemented (untested on device)

**Input**: Charter 2026-12-06, squad G. Agrupar clipes contíguos da faixa principal em um único clipe composto, que
recebe filtros, efeitos, animação e keyframes como um clipe só, e que pode ser aberto para editar o que há dentro.

## Goal

Treat several main-track clips as one unit (move, reorder, apply a look, animate, duplicate) without losing the
ability to edit what is inside. Runs 100 % on the device; same render path for preview and export.

## User Scenarios & Testing

### User Story 1 - Agrupar e desagrupar (P1)
In "Selecionar" mode I pick two or more adjacent main-track clips and tap **Agrupar**. They become one clip on the
main track, same place and length. With the compound selected, **Desagrupar** puts the clips back. Both are one undo step.

### User Story 2 - Aplicar um visual ao grupo (P1)
I select the compound and use Filtros, Ajustar, Efeitos, Animação, Transformar, keyframes, Máscara, Volume, Transição
like on any clip; the look applies to the picture of the whole group (inner clips already rendered).

### User Story 3 - Abrir e sair (P1)
With the compound selected I tap **Abrir grupo**. The timeline shows only the inner clips and every ordinary clip tool
works there (split, trim, speed, move, delete, filters, transitions between inner clips). **Sair do grupo** returns to
the project; the compound has the new length and the inner edits are one single undo step in the project.

### User Story 4 - Persistência (P2)
Saving, reopening, duplicating the project, exporting the project package and freeing unused media all know the media
used inside compounds.

## Acceptance criteria

- **AC-1** `Project.group(ids)` accepts only 2+ main-track clips, contiguous, none already compound; otherwise no change.
- **AC-2** The compound has the same start and duration on the timeline as the clips it replaced (transitions between
  inner clips included); the transition after the last inner clip moves to the compound with the same effective length.
- **AC-3** `ungroup` restores the inner clips in order (ids kept) and the compound's transition goes to the last one;
  group followed by ungroup gives back the original clips (when the compound had no look of its own).
- **AC-4** Rendering a compound with a neutral look gives the same frames as the flat clips (tested by rendering both
  through `CompositionBuilder` and comparing pixels).
- **AC-5** Compound-level filter, adjust, effects, mask, transform, opacity, animations, keyframes, volume, mute,
  fades and transition apply to the compound as a whole.
- **AC-6** Enter/exit: while inside, the `project` the editor shows is the inner timeline; undo/redo inside affect only
  inner edits; exiting writes the clips back, recomputes the duration and pushes one undo snapshot of the outer project.
- **AC-7** Autosave, close and export always use the whole project (opening the export panel exits the group first).
- **AC-8** `allMedia`, `ProjectStore.usedMedia` (duplicate, package export), `removeUnusedMedia`, clipboard media
  files and the project cover include inner clips' media.
- **AC-9** The new Codable field decodes leniently (`LenientDecoding`); old files are unchanged.
- **AC-10** The timeline block of a compound shows the thumbnails of its inner clips; strings pt-BR key + English
  value; guide (pt-BR/en) and in-app help describe the feature.

## Non-goals (v1)

- Overlays, texts, audio items and markers inside a compound; compounds on overlay lanes.
- Compound inside compound from the UI (grouping inside a group is refused). The renderer and the media walkers are
  recursive anyway, so a pasted nested compound still plays.
- Split, trim, speed (and speed curve), freeze, reverse, stabilize, extract audio and replace on the compound itself;
  open it and edit the inner clips instead (they would need a time remap of the inner timeline).
- Non-contiguous selection.

## Design decisions

- **Model**: `Clip.compound: CompoundContent?` (`struct CompoundContent { var clips: [Clip] }`). A compound is an
  ordinary `Clip` (so look, keyframes, volume, transition, move, duplicate, copy/paste, selection and undo need no new
  code path) whose `media` is a placeholder like a gap's (empty file name, `.photo`) carrying the width, height and
  audio flag of the first inner clip (so `canvasAspect` "Original" keeps working). `sourceDuration` is the inner
  timeline length (`Timeline.mainDuration`), `speed` stays 1. The nested clips are a value inside the clip, so the
  project is still one `Codable` value and undo snapshots include them.
- **Rendering, one path**: `CompositionBuilder` places the inner clips on their own pair of A/B video and audio tracks
  (per compound, so outer transitions never collide), at the compound's start. `PlanSource.nested(RenderPlan)`: a sub
  plan whose `main` holds the inner visuals (absolute times, own transitions) and the canvas background.
  `FrameRenderer.processedPicture` for `.nested` draws the sub plan's main frame (the same `mainFrame` function, so
  transitions between inner clips and backgrounds are identical to flat clips) and then runs the compound's own look
  steps (crop, rotate, key, mask, filter, adjust, effects) before `place`. The compound picture is canvas-sized, so
  with a neutral look it equals the flat render. Audio: inner clips get volume x compound volume (0 when muted); the
  compound's fades and transition crossfades are added at its edges; ducking triggers include the inner sound.
- **TimelineStructure** lists the inner spans so the preview rebuilds the player item when inner tracks change.
- **Editing**: `EditorModel` keeps a `CompoundSession` (outer project, outer undo/redo stacks, clip id). Entering
  swaps `project` for a view project (inner clips as main track, no overlays/audio/markers, same canvas) with fresh
  undo stacks; every existing operation works on it unchanged. Exiting merges the view back
  (`Project.mergingCompoundEdit`: clips, duration, canvas, export, luts, name) and restores the stacks, adding one
  snapshot. `fullProject` is what is saved, closed and exported. Grouping is refused inside a group.
- **Ungroup** bakes the compound's volume/mute into the inner clips; its own look, animation and keyframes are
  dropped (a toast says so when it had any). Undo restores them.
- **Transitions**: at group time the compound's `transitionOut` is the last inner clip's, with its effective duration
  frozen, so the timeline does not change.

## Risks

- Preview cost: a compound draws the inner frames then its look: the flat cost plus one compositing step; decoders
  of inner tracks only while active. Many compounds mean many tracks.
- Device-only: preview frame rate of a compound with heavy effects; memory of nested builds on 4K export.
- "Original" canvas aspect of a compound is taken from its first inner clip at group time (stored in the placeholder).
- Inner clip ids repeat if a compound is duplicated (harmless: ids are only looked up inside one list).

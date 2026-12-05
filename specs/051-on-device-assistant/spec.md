# 051 On-device assistant (Foundation Models)

Cycle 2026-12-07, squad M. Charter: `specs/pipeline/2026-12-07/00-charter.md`.

## Goal

One **Assistente** tool that uses Apple's on-device language model (`FoundationModels`, iOS 26, Apple Intelligence) to
help with the parts of editing that are about words: publishing text, caption punctuation, picking the best spoken
moments, and simple edits asked in plain language. Nothing leaves the device; the model is managed by the system.
Every result is shown for review and becomes ordinary edits (one undo step) only when the user confirms.

## User stories

1. As a creator with captions on my video, I tap **Título, descrição e hashtags** and get a title, a short description
   and hashtags I can copy to paste into my post.
2. As a creator with automatic captions, I tap **Revisar pontuação das legendas**, see each corrected line next to the
   original, and apply all corrections in one step without the timings changing.
3. As a creator with a long talking video, I choose 15/30/60/90 s and tap **Escolher os melhores momentos**; the
   assistant proposes runs of captions, I see how long the result will be and which lines stay, and **Cortar o vídeo**
   cuts the main track down to them.
4. As any user, I type "deixa tudo mais rápido", "põe as legendas em amarelo" or "adiciona um marcador aqui", see the
   list of what will be done, and tap **Aplicar**.
5. As a user whose device cannot run Apple Intelligence (or has it off, or the model is still downloading), I see a
   clear message saying which, and nothing tries a server.

## Acceptance criteria

- Availability: `SystemLanguageModel.default.availability` is mapped to `AssistantAvailability` (available, device not
  eligible, Apple Intelligence off, model not ready, other). The panel shows the reason's message instead of the tools.
- No captions: the caption-based actions say "Gere as legendas primeiro…" and offer **Abrir Legendas**.
- Title/description/hashtags: plain transcript (captions in time order, cut at a word to 5 000 characters); output
  cleaned (single-line title without quotes; hashtags one word, one `#`, unique, at most 10). Copy title / copy all
  through `UIPasteboard` (local).
- Caption clean-up: captions sent in chunks of 25 numbered lines. A proposal is accepted only if its index is one of the
  chunk's lines (first proposal per index), the text changed, it is at most `max(84, original length)` characters, and
  the **words are the same** once case, accents and punctuation are ignored (so only punctuation, capitals and accents
  can change). Applying keeps start and duration; karaoke words take the new spelling when the word count matches,
  else they are dropped. One undo step.
- Highlights: numbered lines with durations (5 000-character budget; only the lines sent can be picked). The model's
  ranges `(first, last)` are validated strictly in pure code: not empty, every index in range, `first <= last`, no two
  ranges sharing a line (exact repeats dropped); any violation discards the whole answer ("A resposta do assistente não
  pôde ser usada"). Ranges become spans from the first line's start to the last line's end, padded 0.15 s, clamped to
  the main track, merged when touching. Applying (`Project.keepOnlyMainTrack`) cuts each main clip to the spans with the
  existing `Project.split`, gives every piece its own id, keeps a transition only where the kept time runs into the next
  clip, maps overlays/audio/markers that start in a kept span, deletes captions and markers in removed time and moves
  other items that start in removed time to the next kept span. One undo step.
- Commands: structured output (`@Generable` list of `{action, scope, number, name}`), decoded by pure
  `AssistantCommand.parse` into the safe set: faster/slower (×1.5 default or the given factor), exact speed (0.1–10),
  mute/unmute, volume (percent 0–200 or factor ≤ 2), caption colour (pt/en colour names → palette), add marker at the
  playhead (never removes one), canvas ratio (labels and words such as vertical/quadrado), filter by name (pt/en, "preto e
  branco"), remove filter. Unknown actions or nonsensical parameters are dropped, repeats removed, at most 5. Scope
  `all` = every main clip (not gaps) and overlay clip; `selection` = the selected clip/overlay clip/audio, or the main
  clip under the playhead when nothing is selected. Applied with existing operations (`setSpeed`, `setMuted`,
  `updateClip`, `toggleMarker`, `canvas.aspect`) in one `edit`.
- All mapping, validation and edit logic is pure and covered by host tests that never load the model
  (`OpenCutTests/AssistantTests.swift`).

## Non-goals

- Chat or conversation history; free-form edits outside the safe set; any server fallback.
- Translating captions (spec 046), removing silences/filler words (047), visual highlight detection (049).
- Cutting audio items in the highlight cut (they move, they are not cut); cutting inside compound clips (a compound clip
  is kept whole when at least half of it is inside a span, dropped otherwise).
- Storing assistant output in the project: only the applied edits are saved.

## Design decisions

- All `FoundationModels` code is in `Engine/Assistant.swift` (`enum Assistant`, the `@Generable` structs). Each request
  uses a fresh `LanguageModelSession` with instructions, no tools, no history: requests are independent and stay inside
  the small context window. The functions are nonisolated `async` statics that convert the model's output to plain
  `Sendable` values before returning.
- Structured output over the `Tool` protocol: the model only describes the edit; the app decides and applies it after the
  user confirms, so no tool can change the project behind the review.
- Command fields are plain strings and a number (not `@Generable` enums) so decoding, aliases and limits live in tested
  pure code and a slightly-off answer ("Dramático", "tudo") still maps.
- The panel follows every selection (`Panel.follows`) so the user can select a clip with the panel open and the command
  acts on it.
- The work runs in a task owned by the panel with its own progress row and **Cancelar** (no global busy overlay, no edit
  to `cancelBusy`); closing the panel cancels it.

## Risks

- Exact FoundationModels API spellings (listed in the squad report) are unverified without a compiler.
- Model quality in Portuguese: the caption clean-up may return few acceptable lines (rejections keep the original).
- Context window (about 4 096 tokens): budgets are conservative character counts; a long video's highlights only
  consider the first ~5 000 characters of captions.
- `GenerationError` (guardrails, unsupported language) is shown as its system description.

## Device-only checks

1. On an Apple Intelligence device with it on: each of the four actions returns a result in Portuguese.
2. With Apple Intelligence off / on an unsupported device: the matching message appears.
3. Caption clean-up keeps timings and karaoke highlighting works after applying.
4. Highlight cut: result length near the target, captions still in sync with speech after the cut; undo restores.
5. Commands: "deixa tudo mais rápido", "põe as legendas em amarelo", "adiciona um marcador aqui", "formato vertical",
   "filtro noir em tudo", "silencia este clipe".

# Cycle 2026-12-05: charter (leadership)

**Goal:** close the pending items of cycle 2026-12-04 and implement its whole backlog
(`specs/pipeline/2026-12-04/02-analysis.md` §4, items 1–27).

**Constraints:** same as 2026-12-04 (100 % on device, Swift 6, every change through `EditorModel.edit`,
pt-BR keys + English in `Localizable.xcstrings`, tests for everything, warnings are errors in Release).

**Squads (parallel, one git worktree and branch each, own cloned simulator and `-derivedDataPath`):**

| Squad | Backlog items | Main files owned |
|---|---|---|
| A Robustness | CI flake fix; 2, 4, 5, 6, 7, 8, 16 | Persistence/*, Engine/MediaProxy, Captioner, VoiceRecorder, Exporter, package export, pickers |
| B Model | 1 (ripple), 18 (easing), 24 (gap clip), 17 (SRT) | Model/*, matching EditorModel regions |
| C Engine/Export | 20 (presets, save frame, GIF), 21 (ducking), 22 (LUT) | Engine/*, export UI |
| D Timeline UI | 3, 11 (layer drag), 14, 15, 19 (fade handles) | UI/EditorTimeline.swift |
| E Panels/a11y/iPad | 9, 10, 12, 13, 25 | UI/Panels, Components, EditorView, EditorToolbar, Help |
| F Content | 23 (text templates, karaoke), 26 (project templates; auto reframe via Vision tracking as stretch) | Model/Text, Engine text, ProjectsView |

**Decisions (leadership, owner delegated by asking for the full backlog):**
- Ripple delete is a separate action ("Excluir e fechar espaço"); the plain delete keeps today's behaviour (no migration surprise).
- Compound clips stay out (listed in the backlog as "not this half-year", no design exists).
- Item 27 is device-only: it stays in `specs/testing` device batch; not verifiable here.
- Squads never edit `docs/` media or version numbers; docs text and Help are updated by each squad for its feature, media regenerated in the publishing stage.

**Gates:** squad report `03-dev-<squad>.md` + green unit tests in the squad's worktree → leadership merges branches in order A, B, C, F, D, E, resolving conflicts → full unit + UI tests (QA) → docs media → release.

# Cycle 2026-12-06: charter (leadership)

**Goal:** spec and build compound clips, and close every gap listed after cycle 2026-12-05
(`specs/pipeline/2026-12-05/04-qa.md` risks, `03-dev-*.md` known gaps).

Every squad writes the spec first (`specs/<NNN>-<name>/spec.md`: goal, user stories, acceptance criteria, non-goals,
design decisions, risks), then implements it with tests. Same constraints as before (100 % on device, Swift 6,
`EditorModel.edit`, pt-BR key + English value, new Codable fields in `LenientDecoding.swift`, docs text + Help).

| Squad | Spec | Scope |
|---|---|---|
| G Compound | 039-compound-clips | Group selected main-track clips into one compound clip; enter/exit to edit; render recursively through the one render path; package export and media cleanup aware |
| H Interface polish | 040-interface-polish | Short English tool names (no overlap, test all tool titles fit); investigate and fix pinch leaving a clip selected; audio leading-trim UI test failure (find real cause); fade handle aligned with the fade wedge end; phone-landscape UI test |
| I Engine polish | 041-engine-polish | Ducking trigger choice; Seguir objeto (tap to pick subject, progress + cancel, speed curves); LUT thumbnails, delete, pasted clip carries its LUT file across projects |

**Decisions (leadership):**
- Ducking: new per-item choice "Abaixar sob: Narração / Todo o som"; default **Narração** (voice-over + text to speech
  only); existing items that already had ducking on keep today's behaviour ("Todo o som") so old projects sound the same.
- Compound clip v1: only main-track clips, contiguous selection, one level of nesting (no compound inside compound),
  flattened to its own timeline of clips; overlays/audio stay outside. Ungroup supported.
- Worktrees may start from an older commit: first thing, `git reset --hard main` in your worktree.

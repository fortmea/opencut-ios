# 052 Model packs (import, validate, compile, store, list, remove)

Cycle 2026-12-08, squad N. Constitution 1.1.0: third-party model weights only as optional **model packs** the user
imports from Files. Contract: `specs/pipeline/2026-12-08/00-charter.md`.

## Goal

Let the user install an optional Core ML model (first: RIFE frame interpolation) from a `<Name>.opencutmodel` folder,
see what is installed with its licence, and remove it. Features that need a model ask the store for the installed pack of
their kind. The app works fully without any pack and never downloads one.

## User stories

1. As a user, I download `RIFE.opencutmodel.zip` from the repository's Releases page and import the zip as it is (or the unzipped folder),
   from **Ajustes → Modelos de IA → Importar pacote**; after a few seconds the pack is listed.
2. As a user, I see each pack's name, version, kind (in Portuguese), size on disk and licence; tapping the licence shows
   its full text and source.
3. As a user, I remove a pack with a confirmation.
4. As a user who picked the wrong folder or an incompatible pack, I get a clear message and nothing changes.
5. As a feature (slow motion, squad O), I call `ModelPackStore.shared.installed(kind: .frameInterpolation)` and get the
   compiled model URL, or nil.

## Pack format (from the charter)

Folder `<Name>.opencutmodel` with `manifest.json`, the licence file and the model (`Model.mlpackage`, ML Program).
Manifest fields: `format` (1), `id`, `kind`, `name`, `version`, `licence`, `licenceFile`, `source`, `model`,
`sizeBytes` (optional).

## Validation rules (pure, `Model/ModelPackManifest.swift`)

- Not JSON / not an object → `notAPack` ("Esta pasta não é um pacote de modelo do OpenCut…"). A folder without
  `manifest.json` gives the same.
- `format` missing or < 1 → `missingField("format")`; `format` > 1 → `unsupportedFormat(n)` ("…formato n, mais novo… Atualize").
- `kind` unknown → `unknownKind` (only `frameInterpolation` this cycle; the enum grows).
- Each of `id`, `kind`, `name`, `version`, `licence`, `licenceFile`, `source`, `model` must be present and not blank →
  `missingField(name)`. `sizeBytes` optional, ≥ 0.
- `id` names the store folder: `[A-Za-z0-9._-]`, ≤ 64 characters, not hidden, not `.`/`..` → `unsafeName`.
- `licenceFile` and `model` are plain file names in the pack: no `/`, `\`, `:`, not `.`/`..`, not hidden, no control
  characters (so `../x` cannot escape the pack) → `unsafeName`.
- `model` extension `.mlpackage` or `.mlmodel` → else `unsupportedModel`.
- The licence file and the model must exist (`checkContents`) → `missingFile`; the licence must be non-empty UTF-8 text.

## I/O contract (pure, over `ModelIODescription`)

`ModelFeature` (`.multiArray(dataType, shape, constraint)` or `.other`) is derived from `MLFeatureDescription`
(`ModelPackStore.feature(_:)`): data type, default shape and the shape constraint (fixed, enumerated shapes, or ranges per
dimension). `ModelContract.validate(_:for:)` checks for `frameInterpolation`:
- inputs `img0`, `img1`: Float32 or Float16, rank 4, `[1, 3, H, W]` where an allowed H and W are positive multiples of 64
  (fixed shape, at least one enumerated shape, or ranges that contain 1, 3 and a multiple of 64);
- input `timestep`: Float32/Float16 with one element;
- no other inputs (the app could not feed them);
- output `output`: same rule as the images.
Failures → `wrongModel(detail)` with the first problem.

## Store (`Engine/ModelPacks.swift`)

`ModelPackStore(root:)`, `shared` at `Application Support/ModelPacks`. Layout: `<root>/<id>/manifest.json`,
`<root>/<id>/<licenceFile>`, `<root>/<id>/Model.mlmodelc`.

Install:
1. `startAccessingSecurityScopedResource` on the picked folder (Files URLs), stopped at the end.
2. Read and validate the manifest, check the files, read the licence.
3. Copy the model into a temporary work folder; `MLModel.compileModel(at:)` (async); errors → `compileFailed`.
4. Load the compiled model (CPU only) and validate its description against the kind's contract.
5. Under the lock: write manifest + licence and move the compiled model into `<root>/.staging-<uuid>`, move an existing
   `<root>/<id>` aside to `.old-<uuid>`, rename staging to `<id>`, delete the old one (restore it if the rename fails).
   Leftover `.staging-`/`.old-` folders are cleaned at the next install. The work folder and compiler output are deleted.

`installed()` lists non-hidden folders whose stored manifest decodes, whose folder name equals the id and which have
`Model.mlmodelc`, sorted by name. `installed(kind:)` returns the first by name. `remove(id:)` deletes the folder (no-op if
absent; unsafe ids are refused).

## UI

- Library header: a gear button (id `settings`) next to Help opens **Ajustes** (`SettingsView`), with a row
  **Modelos de IA** (id `settings-models`). (Text "Modelos" alone already means *templates* in the catalogue, so the
  screen is "Modelos de IA".)
- **Modelos de IA** (`ModelPacksView`): "Importar pacote" (id `import-model-pack`) opens the system folder picker
  (`fileImporter`, types: the `.opencutmodel` package type, `.package`, `.folder`, as project package import does);
  a progress overlay while installing; a toast with the result or the error message. Footer says where to get packs
  (Releases page, `RIFE.opencutmodel.zip`, unzip in Files). Each row: name, version, kind, size, "Licença: …" (sheet with
  the licence text and source as plain, non-tappable text) and "Remover" with a confirmation dialog.
- Info.plist: exported type `io.github.fortmea.opencut.modelpack` (conforms to `com.apple.package`, extension
  `opencutmodel`) so Files shows the folder as one item.
- No "Abrir com"/drag-and-drop path: the app has no document-type handler for `.opencutproj` either.

## Acceptance criteria

- Manifest tests: valid, optional size, newer format, missing/zero format, unknown kind, every required field missing or
  blank, not JSON, unsafe file names and ids, non-Core ML model, missing licence/model, every error has a message.
- Contract tests: flexible, fixed and Float16 pass; enumerated with one good size passes; non-multiples, missing features,
  wrong types/ranks/channels, timestep with two values, extra inputs fail.
- Store tests with the fixture `Fixtures/ModelPacks/TinyBlend.opencutmodel`: install → listed, compiled model exists,
  licence read, stored model still honours the contract; same id again replaces (one folder, no leftovers); two ids listed
  by name; bad packs (newer format, missing licence, empty folder, non-model file) throw and install nothing; remove.

## Non-goals

- Downloading packs, opening URLs, checking signatures or hashes, several packs of the same kind chosen by the user,
  other kinds than frame interpolation, opening packs from other apps ("Abrir com").

## Design decisions

- The I/O check is expressed over a Foundation-only description so it is unit-tested without Core ML models; the
  Core ML conversion is a thin function also usable by consumers to read allowed sizes.
- The compiled `.mlmodelc` is stored (not the `.mlpackage`): compiling once at import keeps feature start fast.
- The stored manifest is the validated one, re-encoded; the licence text is stored as UTF-8 under the manifest's name.
- Errors are `ModelPackError` (`LocalizedError`), messages in pt-BR with English in the catalogue.

## Risks

- `MLMultiArrayShapeConstraint.sizeRangeForDimension` NSRange semantics: read as `location...location+length`; if Core ML
  stores the upper bound in `length`, the derived upper bound is too large by `location` (validation is unaffected; a
  consumer that picks the largest size should clamp to the contract's 2048).
- Compiling a large `.mlpackage` takes seconds and memory; done off the main actor with a progress overlay.
- Moving between temporary and Application Support folders is a copy if they are on different volumes (still correct).

## Device-only checks

- Folder picker shows `RIFE.opencutmodel` as one item after unzipping in Files; importing it works (security scope).
- Compile time and memory for the real RIFE pack on an older iPhone.
- The list, licence sheet and removal on iPhone and iPad.

# 03 Development, Squad N (Model packs), cycle 2026-12-08

Spec: `specs/052-model-packs/spec.md`. Not compiled here (Linux, no Swift): leadership compiles in CI. New test file
`app/OpenCutTests/ModelPackTests.swift` (3 suites: `ModelPackManifestTests`, `ModelContractTests`, `ModelPackStoreTests`).

## Done
- **Contract API, names as in the charter**: `ModelKind`, `ModelPackManifest` (Codable, Equatable),
  `InstalledModel`, `ModelPackStore` (`shared`, `init(root:)`, `installed()`, `installed(kind:)`,
  `install(packFolder:) async throws`, `remove(id:)`). Extras: `InstalledModel.folder`, `ModelPackStore.size(of:)`,
  `ModelPackStore.feature(_:)` / `describe(_:)` / `describe(compiledAt:)` (consumers can read allowed sizes from
  `ModelFeature`), `ModelPackStore.defaultRoot`, `compiledName = "Model.mlmodelc"`.
- **Manifest validation** (`ModelPackManifest.decode`): not a pack, missing/zero format, newer format, unknown kind,
  required fields (missing or blank), safe id (folder name), safe file names (no `../`, `/`, `\`, `:`, hidden, control
  characters), Core ML extension, `checkContents` for licence and model. `ModelPackError` (LocalizedError, Equatable) with
  pt-BR messages.
- **I/O contract**: `ModelFeature` / `ModelIODescription` / `TensorShapeConstraint` (Foundation only) and
  `ModelContract.validate(_:for:)`; frame interpolation rules from the charter, extra inputs refused.
- **Store**: security-scoped access, copy to temp, `MLModel.compileModel(at:)` (async), load CPU-only and validate, then
  staging folder + rename into `<root>/<id>/` under a lock; replacing moves the old folder aside and restores it on failure.
  Leftover staging folders are cleaned on the next install.
- **UI**: gear button in the library header (id `settings`) → `SettingsView` "Ajustes" → "Modelos de IA"
  (`ModelPacksView`): import with `fileImporter` (`.opencutmodel` type, `.package`, `.folder`, like project import),
  progress overlay, toast with result/error, rows with name, version, kind, size, licence sheet (plain text, source not
  tappable), remove with confirmation. File: `app/OpenCut/UI/ModelPacksView.swift`.
- **Info.plist**: exported UTI `io.github.fortmea.opencut.modelpack` (package, extension `opencutmodel`).
- **Strings**: 32 new pt-BR keys with English in `Localizable.xcstrings` (sorted insert, file format unchanged).
- **Help/docs**: Help topic `models` ("Modelos de IA") in `HelpContent.swift` + catalogue; section "Modelos de IA
  (opcionais)" / "AI models (optional)" in `docs/guide/start.md` and `docs/en/guide/start.md` (Releases page,
  `RIFE.opencutmodel.zip`, unzip in Files, import).

## Files
- New: `app/OpenCut/Model/ModelPackManifest.swift`, `app/OpenCut/Engine/ModelPacks.swift`,
  `app/OpenCut/UI/ModelPacksView.swift`, `app/OpenCutTests/ModelPackTests.swift`, `specs/052-model-packs/spec.md`.
- Edited: `app/OpenCut/UI/ProjectsView.swift` (gear button + sheet), `app/OpenCut/Info.plist`,
  `app/OpenCut/Help/HelpContent.swift`, `app/OpenCut/Resources/Localizable.xcstrings`, `docs/guide/start.md`,
  `docs/en/guide/start.md`.

## Tests
- Manifest: 12 tests (valid, optional size + round trip, newer/missing/zero format, unknown kind, each required field
  missing and blank, not JSON, unsafe file names, unsafe ids, non-Core ML model, missing files, messages).
- Contract: 8 tests (flexible, fixed + Float16, enumerated, non-multiples, missing features, wrong types/shapes/channels/
  timestep, extra input, `containsMultiple`).
- Store (need the fixture, run on the simulator): fixture manifest valid; install/list/remove (+ stored model re-validated);
  replace by id (one folder, no leftovers); two ids sorted by name; bad packs change nothing (newer format, missing
  licence, empty folder); a non-model `.mlmodel` fails to compile.
- Fixture lookup (`ModelPackStoreTests.fixture()`): `Bundle(for:)` with subdirectory `ModelPacks`, then
  `Fixtures/ModelPacks`, then bundle root, then the source tree via `#filePath` (the simulator can read it). Needs the
  folder reference in `project.yml` (leadership) — or the `#filePath` fallback works without it.

## Gaps / notes for leadership
- **Screen name**: "Modelos" alone is already the catalogue key for *templates* ("Templates" in English), so the screen
  is **"Modelos de IA"** reached by **Ajustes → Modelos de IA**. Squad O's message "Instale o pacote RIFE (Ajustes →
  Modelos)" should say "(Ajustes → Modelos de IA)" to match.
- No "Abrir com"/drag-and-drop: the app has no `CFBundleDocumentTypes` / `onOpenURL` for `.opencutproj` either.
- `installed(kind:)` returns the first pack of that kind by name; there is no user choice between packs of one kind.
- UI tests not written (no seed scenario for packs); ids are in place (`settings`, `settings-models`,
  `import-model-pack`, `model-pack-<id>`, `model-pack-licence-<id>`, `model-pack-remove-<id>`).

## Device-only unknowns
- Files shows the unzipped `RIFE.opencutmodel` as one item and the picker returns it with working security scope.
- Compile time/memory of the real RIFE pack; whether CPU-only loading for validation is slow for large models.

## APIs I was not 100% sure about (check first when compiling)
- `app/OpenCut/Engine/ModelPacks.swift:67` `try await MLModel.compileModel(at:)` (async overload, iOS 16+).
- `app/OpenCut/Engine/ModelPacks.swift:126` `MLModel(contentsOf:configuration:)`.
- `app/OpenCut/Engine/ModelPacks.swift:139-146` switch on `MLMultiArrayDataType` with `default` (`.float16` iOS 16+).
- `app/OpenCut/Engine/ModelPacks.swift:149-160` `MLMultiArrayShapeConstraint.type` (`.enumerated`, `.range`),
  `enumeratedShapes`, `sizeRangeForDimension` + `NSValue.rangeValue`; NSRange read as `location...location+length`.
- `app/OpenCut/Engine/ModelPacks.swift:216-221` `FileManager.enumerator(at:includingPropertiesForKeys:)` with
  `for case let url as URL` (sync function).
- `app/OpenCut/UI/ModelPacksView.swift:6` `UTType(exportedAs:conformingTo:)` as a static stored property.
- `app/OpenCut/UI/ModelPacksView.swift:124` `Int64.formatted(.byteCount(style: .file))`.
- `app/OpenCutTests/ModelPackTests.swift:330-345` `await #expect(throws: <Equatable error>) { try await ... }`.
- `app/OpenCutTests/ModelPackTests.swift:207` `catch let ModelPackError.wrongModel(detail)` pattern.

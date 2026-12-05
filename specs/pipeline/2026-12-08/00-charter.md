# Cycle 2026-12-08: charter (leadership): model packs + smooth slow motion

**Goal:** optional third-party models as user-imported **model packs** (constitution 1.1.0), and the first one:
**smooth slow motion** with RIFE frame interpolation. Each squad writes its spec first, then implements with tests.
Same constraints as cycle 2026-12-07 (see its charter): 100 % on device, no networking code, Swift 6, warnings are
errors, `EditorModel.edit`, pt-BR key + English in `Localizable.xcstrings`, `LenientDecoding.swift`, docs + Help.
**No Mac:** leadership compiles in CI. Mind the Swift Testing pitfalls in AGENTS.md "Facts learnt" (2026-12-07).

| Squad | Spec | Scope |
|---|---|---|
| N Packs | 052-model-packs | Import, validate, compile, store, list and remove model packs; Settings screen "Modelos"; API below |
| O Slow motion | 053-smooth-slow-motion | Render a clip at speed < 1 with interpolated frames into a new clip, using the installed `frameInterpolation` model |
| P Conversion | 054-model-pack-builds | Scripts + workflow that convert RIFE to Core ML and build the pack; the tiny test pack fixture; licences |

## Contract (authoritative; all squads code against it)

**Pack format.** A folder named `<Name>.opencutmodel` (distributed zipped in a GitHub release; the Files app unzips it;
the user imports the folder with a folder picker, like `.opencutproj` packages). Contents:
- `manifest.json`:
  ```json
  { "format": 1, "id": "rife-4.6", "kind": "frameInterpolation", "name": "RIFE 4.6", "version": "4.6.0",
    "licence": "MIT", "licenceFile": "LICENSE.txt", "source": "https://github.com/hzwer/Practical-RIFE",
    "model": "Model.mlpackage", "sizeBytes": 12345678 }
  ```
  `kind` is one of `frameInterpolation` (only this one this cycle; the enum is open for `superResolution`,
  `styleTransfer`, `sourceSeparation` later). Unknown `format` > 1 → refused with a clear message.
- `LICENSE.txt`, and the model as `Model.mlpackage` (ML Program).

**Swift API (squad N provides, squad O consumes)** in `app/OpenCut/Engine/ModelPacks.swift` and `Model/ModelPackManifest.swift`:
```swift
enum ModelKind: String, Codable, Sendable { case frameInterpolation }
struct ModelPackManifest: Codable, Sendable, Equatable { let format: Int; let id: String; let kind: ModelKind
    let name: String; let version: String; let licence: String; let licenceFile: String; let source: String
    let model: String; let sizeBytes: Int? }
struct InstalledModel: Sendable, Equatable { let manifest: ModelPackManifest; let compiledURL: URL; let licenceText: String }
final class ModelPackStore: @unchecked Sendable {
    static let shared: ModelPackStore
    init(root: URL)                                   // tests use a temp root
    func installed() -> [InstalledModel]
    func installed(kind: ModelKind) -> InstalledModel?
    func install(packFolder: URL) async throws -> InstalledModel   // validates, compiles (MLModel.compileModel), copies
    func remove(id: String) throws
}
```
Storage: `Application Support/ModelPacks/<id>/` (manifest, licence, compiled `.mlmodelc`). Installing the same id replaces it.
Validation also loads the compiled model and checks the I/O contract below for its kind.

**`frameInterpolation` I/O contract (squad P produces, squad O consumes, squad N validates):**
- inputs `img0`, `img1`: MLMultiArray Float32 (Float16 accepted), shape `[1, 3, H, W]`, RGB in 0…1;
- input `timestep`: MLMultiArray Float32, shape `[1]`, in (0, 1);
- output `output`: MLMultiArray Float32 or Float16, shape `[1, 3, H, W]`, RGB 0…1.
- H and W are multiples of 64. The model either takes a flexible range (64…2048 each) or fixed sizes; the consumer reads the
  shape constraint from `MLModelDescription` and resizes/pads to the nearest allowed size, then crops back.

**Test fixture (squad P provides):** `app/OpenCutTests/Fixtures/ModelPacks/TinyBlend.opencutmodel/` — a real tiny ML Program
honouring the contract that returns `img0 * (1 - t) + img1 * t`, flexible H/W, licence "MIT (test fixture)". It is added to the
test target as a **folder reference** (leadership edits `project.yml`) so Xcode copies it as is and does not compile it.
Squads N and O write tests that load it via `Bundle(for:)`/`Bundle.module`-style lookup of
`ModelPacks/TinyBlend.opencutmodel` (match how existing fixtures are found in `app/OpenCutTests`); leadership fixes paths
after merging if needed.

**Decisions (leadership):**
- The pack is imported by the user only (constitution 1.1.0). The app contains no URL opening for packs; Help and the guide
  say where to download it (the repository's Releases page, asset `RIFE.opencutmodel.zip`).
- Interpolated slow motion writes a **new clip file** (like Reverse), replacing the clip's media in one undo step; audio
  follows the existing speed path (pitch kept). Speeds 0.5x, 0.25x, 0.125x (2×, 4×, 8× frames). Max 1920 px long side.
- Without the pack, the button shows "Instale o pacote RIFE (Ajustes → Modelos)".
- Merge order N, P, O.

import Foundation
import Testing
@testable import OpenCut

private final class SeparationBundleAnchor {}

/// A fixture from `Fixtures/ModelPacks` (copied as a folder reference under `ModelPacks/` in the test bundle; the
/// simulator can also read the source tree). Nil when it is missing.
private func separationFixture(_ name: String, _ ext: String) -> URL? {
    let bundle = Bundle(for: SeparationBundleAnchor.self)
    let candidates: [URL?] = [
        bundle.url(forResource: name, withExtension: ext, subdirectory: "ModelPacks"),
        bundle.url(forResource: name, withExtension: ext, subdirectory: "Fixtures/ModelPacks"),
        bundle.url(forResource: name, withExtension: ext),
        URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/ModelPacks/\(name).\(ext)"),
    ]
    return candidates.compactMap { $0 }.first { FileManager.default.fileExists(atPath: $0.path) }
}

/// The Demucs `separation` block of the charter, with fields replaced or removed (nil removes the key).
private func separationBlock(_ changes: [String: Any?] = [:]) -> [String: Any] {
    var fields: [String: Any] = [
        "sampleRate": 44100, "nfft": 4096, "hop": 1024, "segment": 343_980, "overlap": 0.25,
        "stems": ["drums", "bass", "other", "vocals"], "spectral": "cac",
    ]
    for (key, value) in changes {
        if let value { fields[key] = value } else { fields.removeValue(forKey: key) }
    }
    return fields
}

/// A `sourceSeparation` manifest as JSON; `separation` nil removes the block, other values replace it.
private func separationManifest(separation: Any? = separationBlock(), _ changes: [String: Any] = [:]) throws -> Data {
    var fields: [String: Any] = [
        "format": 1, "id": "htdemucs-ft-vocals", "kind": "sourceSeparation", "name": "Demucs (voz)", "version": "4.0.1",
        "licence": "MIT", "licenceFile": "LICENSE.txt", "source": "https://github.com/facebookresearch/demucs",
        "model": "Model.mlpackage", "sizeBytes": 85_000_000,
    ]
    if let separation { fields["separation"] = separation }
    for (key, value) in changes { fields[key] = value }
    return try JSONSerialization.data(withJSONObject: fields)
}

private func demucsParameters() -> SeparationParameters {
    SeparationParameters(sampleRate: 44100, nfft: 4096, hop: 1024, segment: 343_980, overlap: 0.25,
                         stems: ["drums", "bass", "other", "vocals"], spectral: "cac")
}

/// The parameters of the `TinySeparator` fixture pack.
private func tinyParameters() -> SeparationParameters {
    SeparationParameters(sampleRate: 44100, nfft: 256, hop: 64, segment: 4096, overlap: 0.25,
                         stems: ["drums", "bass", "other", "vocals"], spectral: "cac")
}

private func packManifest(_ parameters: SeparationParameters) throws -> ModelPackManifest {
    let block: [String: Any] = [
        "sampleRate": parameters.sampleRate, "nfft": parameters.nfft, "hop": parameters.hop, "segment": parameters.segment,
        "overlap": parameters.overlap, "stems": parameters.stems, "spectral": parameters.spectral,
    ]
    return try ModelPackManifest.decode(separationManifest(separation: block))
}

private func array(_ type: TensorDataType = .float32, _ shape: [Int], _ constraint: TensorShapeConstraint = .fixed) -> ModelFeature {
    .multiArray(dataType: type, shape: shape, constraint: constraint)
}

/// A description that honours the source separation contract for `parameters`, with fixed shapes.
private func separationIO(_ parameters: SeparationParameters, _ type: TensorDataType = .float32) -> ModelIODescription {
    let stems = parameters.stems.count
    return ModelIODescription(
        inputs: ["spec": array(type, [1, 4, parameters.bins, parameters.frames]),
                 "wave": array(type, [1, 2, parameters.segment])],
        outputs: ["spec_out": array(type, [1, 4 * stems, parameters.bins, parameters.frames]),
                  "wave_out": array(type, [1, 2 * stems, parameters.segment])]
    )
}

/// A chirp with a little noise-free harmonic content, deterministic.
private func chirp(_ count: Int) -> [Float] {
    (0..<count).map { index in
        let t = Double(index) / 44100
        return Float(0.5 * sin(2 * Double.pi * (200 + 4000 * t) * t) + 0.2 * cos(2 * Double.pi * 3000 * t))
    }
}

private func maxDifference(_ a: ArraySlice<Float>, _ b: ArraySlice<Float>) -> Float {
    zip(a, b).reduce(Float(0)) { max($0, abs($1.0 - $1.1)) }
}

// MARK: Manifest

struct SeparationManifestTests {
    @Test func demucsManifestDecodes() throws {
        let manifest = try ModelPackManifest.decode(separationManifest())
        #expect(manifest.kind == .sourceSeparation)
        let parameters = try #require(manifest.separation)
        #expect(parameters == demucsParameters())
        #expect(parameters.bins == 2048)
        #expect(parameters.frames == 336)
        #expect(parameters.vocalsIndex == 3)
        #expect(parameters.stems.count == 4)
    }

    @Test func roundTripsThroughTheStore() throws {
        let manifest = try ModelPackManifest.decode(separationManifest())
        let again = try JSONDecoder().decode(ModelPackManifest.self, from: JSONEncoder().encode(manifest))
        #expect(again == manifest)
        #expect(again.separation == demucsParameters())
    }

    @Test func blockIsRequiredForSeparation() throws {
        let missing = try separationManifest(separation: nil)
        #expect(throws: ModelPackError.missingField("separation")) { try ModelPackManifest.decode(missing) }
        let text = try separationManifest(separation: "cac")
        #expect(throws: ModelPackError.missingField("separation")) { try ModelPackManifest.decode(text) }
        let null = try separationManifest(separation: NSNull())
        #expect(throws: ModelPackError.missingField("separation")) { try ModelPackManifest.decode(null) }
    }

    @Test func blockIsIgnoredForOtherKinds() throws {
        let data = try separationManifest(["kind": "frameInterpolation"])
        let manifest = try ModelPackManifest.decode(data)
        #expect(manifest.kind == .frameInterpolation)
        #expect(manifest.separation == nil)
        // Even an invalid block does not matter there.
        let invalid = try separationManifest(separation: separationBlock(["nfft": 1000]), ["kind": "frameInterpolation"])
        #expect(try ModelPackManifest.decode(invalid).separation == nil)
    }

    @Test func everyFieldIsRequired() throws {
        for field in ["sampleRate", "nfft", "hop", "segment", "overlap", "stems", "spectral"] {
            let missing = try separationManifest(separation: separationBlock([field: nil]))
            #expect(throws: ModelPackError.missingField("separation.\(field)")) { try ModelPackManifest.decode(missing) }
        }
    }

    @Test func mistypedFieldsAreNamed() throws {
        let cases: [(String, Any)] = [("sampleRate", "fast"), ("nfft", "4096"), ("hop", [1024]), ("segment", true),
                                      ("overlap", "a quarter"), ("stems", "vocals"), ("spectral", 1)]
        for (field, value) in cases {
            let data = try separationManifest(separation: separationBlock([field: value]))
            #expect(throws: ModelPackError.missingField("separation.\(field)")) { try ModelPackManifest.decode(data) }
        }
    }

    @Test func nfftIsAPowerOfTwoOfAtLeast64() throws {
        for nfft in [1000, 32, 0, -4096, 4095] {
            let data = try separationManifest(separation: separationBlock(["nfft": nfft, "hop": 8]))
            #expect(throws: ModelPackError.missingField("separation.nfft")) { try ModelPackManifest.decode(data) }
        }
        let small = try ModelPackManifest.decode(separationManifest(separation: separationBlock(["nfft": 64, "hop": 16])))
        #expect(small.separation?.bins == 32)
    }

    @Test func hopDividesNfft() throws {
        for hop in [0, -1024, 1000, 8192] {
            let data = try separationManifest(separation: separationBlock(["hop": hop]))
            #expect(throws: ModelPackError.missingField("separation.hop")) { try ModelPackManifest.decode(data) }
        }
        let whole = try ModelPackManifest.decode(separationManifest(separation: separationBlock(["hop": 4096])))
        #expect(whole.separation?.hop == 4096)
    }

    @Test func segmentIsPositive() throws {
        for segment in [0, -1] {
            let data = try separationManifest(separation: separationBlock(["segment": segment]))
            #expect(throws: ModelPackError.missingField("separation.segment")) { try ModelPackManifest.decode(data) }
        }
    }

    @Test func overlapIsAFraction() throws {
        for overlap in [-0.1, 1.0, 1.5] {
            let data = try separationManifest(separation: separationBlock(["overlap": overlap]))
            #expect(throws: ModelPackError.missingField("separation.overlap")) { try ModelPackManifest.decode(data) }
        }
        let none = try ModelPackManifest.decode(separationManifest(separation: separationBlock(["overlap": 0])))
        #expect(none.separation?.overlap == 0)
    }

    @Test func stemsAreUniqueAndHoldVocals() throws {
        let bad: [[String]] = [[], ["drums", "bass"], ["vocals", "vocals"], ["drums", "vocals", "drums"]]
        for stems in bad {
            let data = try separationManifest(separation: separationBlock(["stems": stems]))
            #expect(throws: ModelPackError.missingField("separation.stems")) { try ModelPackManifest.decode(data) }
        }
        let two = try ModelPackManifest.decode(separationManifest(separation: separationBlock(["stems": ["vocals", "accompaniment"]])))
        #expect(two.separation?.vocalsIndex == 0)
    }

    @Test func onlyComplexAsChannels() throws {
        let data = try separationManifest(separation: separationBlock(["spectral": "magnitude"]))
        #expect(throws: ModelPackError.unsupportedModel("magnitude")) { try ModelPackManifest.decode(data) }
    }

    @Test func sampleRateIsPositive() throws {
        let data = try separationManifest(separation: separationBlock(["sampleRate": 0]))
        #expect(throws: ModelPackError.missingField("separation.sampleRate")) { try ModelPackManifest.decode(data) }
    }

    @Test func derivedSizesRoundUp() {
        let parameters = SeparationParameters(sampleRate: 44100, nfft: 256, hop: 64, segment: 1000, overlap: 0.25,
                                              stems: ["vocals"], spectral: "cac")
        #expect(parameters.frames == 16)
        #expect(parameters.bins == 128)
        #expect(tinyParameters().frames == 64)
    }

    @Test func kindHasATitle() {
        #expect(!ModelKind.sourceSeparation.title.isEmpty)
        #expect(ModelKind.sourceSeparation.title != ModelKind.frameInterpolation.title)
    }
}

// MARK: I/O contract

struct SeparationContractTests {
    @Test func demucsShapesPass() throws {
        let parameters = demucsParameters()
        try ModelContract.validate(separationIO(parameters), manifest: packManifest(parameters))
        try ModelContract.validate(separationIO(parameters, .float16), manifest: packManifest(parameters))
        try ModelContract.validate(separationIO(tinyParameters()), manifest: packManifest(tinyParameters()))
    }

    @Test func undeclaredOutputShapesPass() throws {
        let parameters = demucsParameters()
        var io = separationIO(parameters)
        io.outputs["spec_out"] = array(.float32, [])
        io.outputs["wave_out"] = array(.float16, [])
        try ModelContract.validate(io, manifest: packManifest(parameters))
    }

    @Test func undeclaredInputShapesFail() throws {
        let parameters = demucsParameters()
        let manifest = try packManifest(parameters)
        var io = separationIO(parameters)
        io.inputs["spec"] = array(.float32, [])
        #expect(throws: ModelPackError.self) { try ModelContract.validate(io, manifest: manifest) }
    }

    @Test func rangesAndEnumeratedShapesNeedTheSize() throws {
        let parameters = tinyParameters()
        let manifest = try packManifest(parameters)
        var io = separationIO(parameters)
        io.inputs["wave"] = array(.float32, [1, 2, 1024], .ranges([1...1, 2...2, 1...Int.max]))
        io.inputs["spec"] = array(.float32, [1, 4, 128, 16], .enumerated([[1, 4, 128, 16], [1, 4, 128, 64]]))
        try ModelContract.validate(io, manifest: manifest)
        io.inputs["wave"] = array(.float32, [1, 2, 1024], .ranges([1...1, 2...2, 1...2048]))
        #expect(throws: ModelPackError.self) { try ModelContract.validate(io, manifest: manifest) }
        io = separationIO(parameters)
        io.inputs["spec"] = array(.float32, [1, 4, 128, 16], .enumerated([[1, 4, 128, 16]]))
        #expect(throws: ModelPackError.self) { try ModelContract.validate(io, manifest: manifest) }
    }

    @Test func missingFeaturesAreRefused() throws {
        let parameters = demucsParameters()
        let manifest = try packManifest(parameters)
        for name in ["spec", "wave"] {
            var io = separationIO(parameters)
            io.inputs.removeValue(forKey: name)
            #expect(throws: ModelPackError.self) { try ModelContract.validate(io, manifest: manifest) }
        }
        for name in ["spec_out", "wave_out"] {
            var io = separationIO(parameters)
            io.outputs.removeValue(forKey: name)
            do {
                try ModelContract.validate(io, manifest: manifest)
                Issue.record("a missing \(name) was accepted")
            } catch let ModelPackError.wrongModel(detail) {
                #expect(detail.contains(name))
            } catch {
                Issue.record("unexpected error \(error)")
            }
        }
    }

    @Test func extraInputsAreRefusedButExtraOutputsAreFine() throws {
        let parameters = demucsParameters()
        let manifest = try packManifest(parameters)
        var io = separationIO(parameters)
        io.outputs["debug"] = array(.float32, [1])
        try ModelContract.validate(io, manifest: manifest)
        io.inputs["length"] = array(.int32, [1])
        do {
            try ModelContract.validate(io, manifest: manifest)
            Issue.record("an extra input was accepted")
        } catch let ModelPackError.wrongModel(detail) {
            #expect(detail.contains("length"))
        } catch {
            Issue.record("unexpected error \(error)")
        }
    }

    @Test func wrongTypesAndShapesAreRefused() throws {
        let parameters = demucsParameters()
        let manifest = try packManifest(parameters)
        let cases: [(input: Bool, name: String, feature: ModelFeature)] = [
            (true, "spec", array(.int32, [1, 4, 2048, 336])),
            (true, "spec", array(.double, [1, 4, 2048, 336])),
            (true, "spec", .other),
            (true, "spec", array(.float32, [1, 4, 2049, 336])),
            (true, "spec", array(.float32, [1, 2, 2048, 336])),
            (true, "spec", array(.float32, [4, 2048, 336])),
            (true, "spec", array(.float32, [1, 4, 2048, 337])),
            (true, "wave", array(.float32, [1, 2, 343_981])),
            (true, "wave", array(.float32, [1, 1, 343_980])),
            (false, "spec_out", array(.float32, [1, 4, 2048, 336])),
            (false, "spec_out", array(.int32, [])),
            (false, "wave_out", array(.float32, [1, 2, 343_980])),
            (false, "wave_out", .other),
        ]
        for item in cases {
            var io = separationIO(parameters)
            if item.input { io.inputs[item.name] = item.feature } else { io.outputs[item.name] = item.feature }
            #expect(throws: ModelPackError.self) { try ModelContract.validate(io, manifest: manifest) }
        }
    }

    @Test func stemCountComesFromTheManifest() throws {
        let two = SeparationParameters(sampleRate: 44100, nfft: 4096, hop: 1024, segment: 343_980, overlap: 0.25,
                                       stems: ["vocals", "accompaniment"], spectral: "cac")
        let manifest = try packManifest(two)
        try ModelContract.validate(separationIO(two), manifest: manifest)
        #expect(throws: ModelPackError.self) { try ModelContract.validate(separationIO(demucsParameters()), manifest: manifest) }
    }

    @Test func kindDispatch() throws {
        // A frame interpolation model is not a separation model, and the reverse.
        let parameters = demucsParameters()
        let separation = try packManifest(parameters)
        let interpolation = try ModelPackManifest.decode(separationManifest(separation: nil, ["kind": "frameInterpolation"]))
        let rife = ModelIODescription(
            inputs: ["img0": array(.float32, [1, 3, 256, 256]), "img1": array(.float32, [1, 3, 256, 256]),
                     "timestep": array(.float32, [1])],
            outputs: ["output": array(.float32, [1, 3, 256, 256])]
        )
        try ModelContract.validate(rife, manifest: interpolation)
        #expect(throws: ModelPackError.self) { try ModelContract.validate(rife, manifest: separation) }
        #expect(throws: ModelPackError.self) { try ModelContract.validate(separationIO(parameters), manifest: interpolation) }
        // Without the manifest's numbers the separation contract cannot be checked.
        #expect(throws: ModelPackError.missingField("separation")) {
            try ModelContract.validate(separationIO(parameters), for: .sourceSeparation)
        }
    }
}

// MARK: Separation math

struct SeparationMathTests {
    @Test func meanAndUnbiasedStd() {
        let result = SeparationMath.meanStd([1, 2, 3, 4])
        #expect(abs(result.mean - 2.5) < 1e-6)
        #expect(abs(result.std - 1.2909944) < 1e-6)
        let constant = SeparationMath.meanStd([Float](repeating: 0.75, count: 1000))
        #expect(abs(constant.mean - 0.75) < 1e-6)
        #expect(constant.std < 1e-6)
    }

    @Test func degenerateStatsStayFinite() {
        let empty = SeparationMath.meanStd([])
        #expect(empty.mean == 0)
        #expect(empty.std == 0)
        let one = SeparationMath.meanStd([3])
        #expect(one.mean == 3)
        #expect(one.std == 0)
    }

    @Test func meanStdIsAccurateOnLongInput() {
        // Two Demucs chunks of a full-scale sine: mean 0, std 1/sqrt(2).
        let values = (0..<687_960).map { Float(sin(Double($0) * 0.0123)) }
        let result = SeparationMath.meanStd(values)
        #expect(abs(result.mean) < 1e-3)
        #expect(abs(result.std - Float(0.5.squareRoot())) < 1e-3)
    }

    @Test func chunkStartsFollowApplyModel() {
        #expect(SeparationMath.chunkStarts(length: 687_960, segment: 343_980, overlap: 0.25) == [0, 257_985, 515_970])
        #expect(SeparationMath.chunkStarts(length: 10, segment: 4, overlap: 0.25) == [0, 3, 6, 9])
        #expect(SeparationMath.chunkStarts(length: 10, segment: 4, overlap: 0) == [0, 4, 8])
        #expect(SeparationMath.chunkStarts(length: 3, segment: 4096, overlap: 0.25) == [0])
        #expect(SeparationMath.chunkStarts(length: 0, segment: 4096, overlap: 0.25).isEmpty)
        // int() truncates: (1 - 0.55) * 100 = 44.99999999999999 → 44 in Python.
        #expect(SeparationMath.chunkStarts(length: 100, segment: 100, overlap: 0.55) == [0, 44, 88])
    }

    @Test func weightsAreTriangular() {
        #expect(SeparationMath.weights(segment: 4) == [0.5, 1, 1, 0.5])
        let five = SeparationMath.weights(segment: 5)
        let expected: [Float] = [1.0 / 3, 2.0 / 3, 1, 2.0 / 3, 1.0 / 3]
        #expect(five.count == 5)
        #expect(maxDifference(five[...], expected[...]) < 1e-6)
        #expect(SeparationMath.weights(segment: 1) == [1])
        #expect(SeparationMath.weights(segment: 0).isEmpty)
        let demucs = SeparationMath.weights(segment: 343_980)
        #expect(demucs.count == 343_980)
        #expect(demucs.max() == 1)
        #expect(abs(demucs[0] - 1.0 / 171_990) < 1e-9)
        #expect(demucs[171_989] == 1)
        #expect(demucs[171_990] == 1)
    }

    @Test func everySampleGetsWeight() {
        let length = 20_000
        let segment = 4096
        let weights = SeparationMath.weights(segment: segment)
        var sum = [Float](repeating: 0, count: length)
        for start in SeparationMath.chunkStarts(length: length, segment: segment, overlap: 0.25) {
            for index in 0..<segment where start + index < length { sum[start + index] += weights[index] }
        }
        #expect((sum.min() ?? 0) > 0)
    }
}

// MARK: Demucs spectrogram

struct DemucsSpectrogramTests {
    /// `_spec` zeroes torch frames 0, 1, le + 2 and le + 3, so demucs's own spectrogram round trip is exact only from
    /// 1.5 hops after the start to 1.5 hops before `frames * hop` (the trained model makes up for the edges).
    private func exactRange(length: Int, hop: Int) -> Range<Int> {
        let frames = (length + hop - 1) / hop
        let lower = hop / 2 * 3
        let upper = min(length, frames * hop - hop / 2 * 3)
        return lower..<max(lower, upper)
    }

    @Test func shapes() {
        let spectrogram = DemucsSpectrogram(nfft: 256, hop: 64)
        #expect(spectrogram.bins == 128)
        #expect(spectrogram.frames(length: 1000) == 16)
        let (re, im) = spectrogram.forward(chirp(1000))
        #expect(re.count == 128 * 16)
        #expect(im.count == 128 * 16)
        #expect(spectrogram.inverse(re: re, im: im, length: 1000).count == 1000)
        let empty = spectrogram.forward([])
        #expect(empty.re.isEmpty)
        #expect(spectrogram.inverse(re: [], im: [], length: 0).isEmpty)
    }

    @Test func windowIsPeriodicHann() {
        let window = DemucsSpectrogram(nfft: 256, hop: 64).window
        #expect(window.count == 256)
        #expect(window[0] == 0)
        #expect(abs(window[128] - 1) < 1e-6)
        #expect(abs(window[64] - 0.5) < 1e-6)
        #expect(abs(window[1] - window[255]) < 1e-6)
    }

    /// A constant signal (reflect padding keeps it constant): with the periodic Hann window and normalized=True,
    /// bin 0 is (N/2)/sqrt(N), bin 1 is −(N/4)/sqrt(N) and every other bin is 0 (checked against torch: 8, −4 for 256).
    @Test func constantSignalHasKnownBins() {
        for (nfft, hop) in [(256, 64), (4096, 1024)] {
            let spectrogram = DemucsSpectrogram(nfft: nfft, hop: hop)
            let length = hop * 6
            let (re, im) = spectrogram.forward([Float](repeating: 1, count: length))
            let frames = spectrogram.frames(length: length)
            let root = Float(Double(nfft).squareRoot())
            for frame in 0..<frames {
                #expect(abs(re[frame] - Float(nfft / 2) / root) < 1e-3)
                #expect(abs(re[frames + frame] + Float(nfft / 4) / root) < 1e-3)
                #expect(abs(im[frames + frame]) < 1e-3)
                for bin in 2..<spectrogram.bins {
                    #expect(abs(re[bin * frames + frame]) < 1e-3 && abs(im[bin * frames + frame]) < 1e-3)
                }
            }
        }
    }

    @Test func roundTripSmall() {
        let spectrogram = DemucsSpectrogram(nfft: 256, hop: 64)
        for length in [4096, 1000] {
            let samples = chirp(length)
            let (re, im) = spectrogram.forward(samples)
            let back = spectrogram.inverse(re: re, im: im, length: length)
            let range = exactRange(length: length, hop: 64)
            #expect(!range.isEmpty)
            #expect(maxDifference(back[range], samples[range]) < 1e-4)
        }
    }

    @Test func roundTripDemucsSize() {
        let spectrogram = DemucsSpectrogram(nfft: 4096, hop: 1024)
        let length = 1024 * 24
        let samples = chirp(length)
        let (re, im) = spectrogram.forward(samples)
        #expect(re.count == 2048 * 24)
        let back = spectrogram.inverse(re: re, im: im, length: length)
        let range = exactRange(length: length, hop: 1024)
        #expect(maxDifference(back[range], samples[range]) < 1e-4)
    }

    @Test func paddingMatchesTorch() {
        #expect(DemucsSpectrogram.reflectPad([1, 2, 3, 4], left: 2, right: 2) == [3, 2, 1, 2, 3, 4, 3, 2])
        #expect(DemucsSpectrogram.pad1dReflect([1, 2, 3, 4], left: 2, right: 3) == [3, 2, 1, 2, 3, 4, 3, 2, 1])
        // pad1d on an input not longer than the padding adds zeros first (checked against demucs).
        #expect(DemucsSpectrogram.pad1dReflect([1, 2], left: 3, right: 3) == [0, 0, 2, 1, 2, 0, 0, 0])
    }

    private struct Golden: Decodable {
        let nfft: Int
        let hop: Int
        let samples: [Float]
        let re: [Float]
        let im: [Float]
        /// demucs `_ispec` of `re`/`im` (the real inverse: it drops the Nyquist bin and outer frames, so it is not `samples`).
        let inverse: [Float]?
    }

    /// `demucs-spec-golden.json` comes from the real demucs `HTDemucs._spec` (squad S, `convert_demucs.py`).
    @Test func matchesDemucsGolden() throws {
        let url = try #require(separationFixture("demucs-spec-golden", "json"),
                               "Fixtures/ModelPacks/demucs-spec-golden.json is missing (made by scripts/model-packs, spec 057)")
        let golden = try JSONDecoder().decode(Golden.self, from: Data(contentsOf: url))
        let spectrogram = DemucsSpectrogram(nfft: golden.nfft, hop: golden.hop)
        let (re, im) = spectrogram.forward(golden.samples)
        try #require(re.count == golden.re.count && im.count == golden.im.count,
                     "shape: \(re.count) values, golden \(golden.re.count)")
        #expect(maxDifference(re[...], golden.re[...]) < 1e-4)
        #expect(maxDifference(im[...], golden.im[...]) < 1e-4)
        let back = spectrogram.inverse(re: golden.re, im: golden.im, length: golden.samples.count)
        let inverse = try #require(golden.inverse, "golden has no demucs inverse")
        try #require(back.count == inverse.count)
        // Whole signal, edges included: the port must match demucs' own inverse, not the original samples.
        #expect(maxDifference(back[...], inverse[...]) < 1e-4)
        // In the middle the round trip is close to the input (5e-5 in torch on this chirp).
        let range = exactRange(length: golden.samples.count, hop: golden.hop)
        #expect(maxDifference(back[range], golden.samples[range]) < 5e-4)
    }
}

// MARK: Fixture pack

/// Installs the `TinySeparator` fixture (squad S: a real ML Program honouring the contract).
struct SeparationPackStoreTests {
    @Test func tinySeparatorInstallsAndValidates() async throws {
        let fixture = try #require(separationFixture("TinySeparator", "opencutmodel"),
                                   "Fixtures/ModelPacks/TinySeparator.opencutmodel is missing (spec 057)")
        let manifest = try ModelPackManifest.decode(Data(contentsOf: fixture.appendingPathComponent("manifest.json")))
        #expect(manifest.kind == .sourceSeparation)
        #expect(manifest.separation == tinyParameters())

        let base = FileManager.default.temporaryDirectory.appendingPathComponent("separation-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let store = ModelPackStore(root: base.appendingPathComponent("ModelPacks", isDirectory: true))
        let model = try await store.install(packFolder: fixture)
        #expect(model.manifest.kind == .sourceSeparation)
        #expect(model.manifest.separation == tinyParameters())
        #expect(store.installed(kind: .sourceSeparation) == model)
        #expect(store.installed(kind: .frameInterpolation) == nil)

        let io = try ModelPackStore.describe(compiledAt: model.compiledURL)
        try ModelContract.validate(io, manifest: model.manifest)
    }
}

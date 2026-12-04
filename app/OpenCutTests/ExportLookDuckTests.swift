import CoreImage
import Foundation
import Testing
@testable import OpenCut

@Suite("Cube LUT")
struct CubeLUTTests {
    private func floats(_ data: Data) -> [Float] {
        data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }

    @Test func parses3DWithCommentsAndTitle() throws {
        let text = """
        # made by hand
        TITLE "Warm look"
        LUT_3D_SIZE 2
        DOMAIN_MIN 0 0 0
        DOMAIN_MAX 1 1 1
        0 0 0
        1 0 0
        0 1 0
        1 1 0
        0 0 1
        1 0 1
        0 1 1
        1 1 1
        """
        let lut = try CubeLUT.parse(text)
        #expect(lut.is3D)
        #expect(lut.size == 2)
        #expect(lut.title == "Warm look")
        #expect(lut.values.count == 24)
        let data = floats(lut.cubeData())
        #expect(data.count == 2 * 2 * 2 * 4)
        // Entry 1 (red fastest) is pure red, alpha 1.
        #expect(Array(data[4 ..< 8]) == [1, 0, 0, 1])
    }

    @Test func parses1DAndExpandsPerChannel() throws {
        let lut = try CubeLUT.parse("LUT_1D_SIZE 3\n0 0 0\n0.25 0.5 1\n1 1 1\n")
        #expect(!lut.is3D)
        #expect(lut.cubeSize == CubeLUT.expandedSize)
        let n = CubeLUT.expandedSize
        let data = floats(lut.cubeData())
        #expect(data.count == n * n * n * 4)
        // Last red-axis entry of the first row: red input 1 -> red output 1.
        #expect(abs(data[(n - 1) * 4] - 1) < 1e-5)
        // Middle of the red axis (input 0.5 = table entry 1): 0.25 in the red channel.
        let mid = (n - 1) / 2
        #expect(abs(data[mid * 4] - 0.25) < 1e-5)
        // Green input 0.5 maps to 0.5 in the green channel; blue to 1.
        let g = mid * n
        #expect(abs(data[g * 4 + 1] - 0.5) < 1e-5)
        let b = mid * n * n
        #expect(abs(data[b * 4 + 2] - 1) < 1e-5)
    }

    @Test func mapsTheDomainToZeroOne() throws {
        let lut = try CubeLUT.parse("LUT_1D_SIZE 2\nDOMAIN_MIN 0 0 0\nDOMAIN_MAX 2 2 2\n0 0 0\n2 1 4\n")
        let data = floats(lut.cubeData())
        let n = CubeLUT.expandedSize
        #expect(abs(data[(n - 1) * 4] - 1) < 1e-5)
        #expect(abs(data[(n - 1) * n * 4 + 1] - 0.5) < 1e-5)
        #expect(abs(data[(n - 1) * n * n * 4 + 2] - 1) < 1e-5)
    }

    @Test func rejectsBrokenFiles() {
        #expect(throws: CubeLUT.ParseError.empty) { try CubeLUT.parse("# nothing\n\n") }
        #expect(throws: CubeLUT.ParseError.missingSize) { try CubeLUT.parse("0 0 0\n1 1 1\n") }
        #expect(throws: CubeLUT.ParseError.invalidSize(1)) { try CubeLUT.parse("LUT_3D_SIZE 1\n0 0 0\n") }
        #expect(throws: CubeLUT.ParseError.invalidSize(200)) { try CubeLUT.parse("LUT_3D_SIZE 200\n") }
        #expect(throws: CubeLUT.ParseError.wrongCount(expected: 8, found: 1)) { try CubeLUT.parse("LUT_3D_SIZE 2\n0 0 0\n") }
        #expect(throws: CubeLUT.ParseError.invalidNumber(line: 2)) { try CubeLUT.parse("LUT_1D_SIZE 2\n0 x 0\n") }
    }

    @Test func filterIDsRoundTrip() {
        let lut = ImportedLUT(id: "lut-1.cube", name: "Teal")
        #expect(ImportedLUT.fileName(of: lut.filterID) == "lut-1.cube")
        #expect(ImportedLUT.fileName(of: "vivid") == nil)
    }

    @Test func coreImageAcceptsTheCube() throws {
        let lut = try CubeLUT.parse("LUT_1D_SIZE 2\n1 1 1\n0 0 0\n")  // inverts
        let image = CIImage(color: CIColor(red: 1, green: 0, blue: 0)).cropped(to: CGRect(x: 0, y: 0, width: 4, height: 4))
        let out = image.applyingFilter("CIColorCubeWithColorSpace", parameters: [
            "inputCubeDimension": lut.cubeSize,
            "inputCubeData": lut.cubeData(),
            "inputColorSpace": CGColorSpace(name: CGColorSpace.sRGB)!,
        ])
        let context = CIContext(options: [.workingColorSpace: NSNull()])
        var pixel = [UInt8](repeating: 0, count: 4)
        context.render(out, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                       format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        #expect(pixel[0] < 40)
        #expect(pixel[1] > 215)
    }
}

@Suite("Ducking")
struct DuckingTests {
    private func gain(_ points: [EnvelopePoint], _ t: Double) -> Double { Ducking.value(of: points, at: t) }

    @Test func noTriggersMeansNoPoints() {
        #expect(Ducking.gainPoints(triggers: [], itemStart: 0, itemEnd: 10, amount: 0.6).isEmpty)
    }

    @Test func rampsDownBeforeAndUpAfterTheVoice() {
        let points = Ducking.gainPoints(triggers: [(4, 6)], itemStart: 0, itemEnd: 20, amount: 0.6)
        #expect(abs(gain(points, 3) - 1) < 1e-9)
        #expect(abs(gain(points, 3.8) - 1) < 1e-9)
        #expect(abs(gain(points, 4) - 0.4) < 1e-9)
        #expect(abs(gain(points, 5) - 0.4) < 1e-9)
        #expect(abs(gain(points, 6) - 0.4) < 1e-9)
        #expect(abs(gain(points, 6.25) - 0.7) < 1e-9)
        #expect(abs(gain(points, 6.5) - 1) < 1e-9)
        #expect(abs(gain(points, 12) - 1) < 1e-9)
        #expect(abs(gain(points, 3.9) - 0.7) < 1e-9)
    }

    @Test func closeTriggersMergeAndFarOnesDoNot() {
        let merged = Ducking.intervals(triggers: [(1, 2), (2.3, 3), (10, 11)], itemStart: 0, itemEnd: 20)
        #expect(merged.count == 2)
        #expect(merged[0].start == 1 && merged[0].end == 3)
        #expect(merged[1].start == 10)
        let points = Ducking.gainPoints(triggers: [(1, 2), (2.3, 3)], itemStart: 0, itemEnd: 20, amount: 0.5)
        #expect(abs(gain(points, 2.15) - 0.5) < 1e-9)
    }

    @Test func triggersAreClippedToTheItem() {
        let spans = Ducking.intervals(triggers: [(-5, 2), (8, 30), (50, 60)], itemStart: 0, itemEnd: 10)
        #expect(spans.count == 2)
        #expect(spans[0].start == 0 && spans[0].end == 2)
        #expect(spans[1].start == 8 && spans[1].end == 10)
    }

    @Test func voiceAtTheStartBeginsLow() {
        let points = Ducking.gainPoints(triggers: [(0, 3)], itemStart: 0, itemEnd: 20, amount: 0.8)
        #expect(abs(gain(points, 0) - 0.2) < 1e-9)
        #expect(abs(gain(points, 3.5) - 1) < 1e-9)
    }

    @Test func voiceAtTheEndStopsMidRamp() {
        let points = Ducking.gainPoints(triggers: [(8, 10)], itemStart: 0, itemEnd: 10.25, amount: 0.6)
        // Half of the release fits: halfway between 0.4 and 1.
        #expect(abs(gain(points, 10.25) - 0.7) < 1e-9)
    }

    @Test func envelopeMultipliesVolumeFadesAndDuck() {
        let duck = Ducking.gainPoints(triggers: [(4, 6)], itemStart: 0, itemEnd: 10, amount: 0.5)
        let envelope = Ducking.envelope(start: 0, duration: 10, volume: 0.8, fadeIn: 1, fadeOut: 1, duck: duck)
        #expect(abs(Ducking.value(of: envelope, at: 0)) < 1e-9)
        #expect(abs(Ducking.value(of: envelope, at: 1) - 0.8) < 1e-9)
        #expect(abs(Ducking.value(of: envelope, at: 5) - 0.4) < 1e-9)
        #expect(abs(Ducking.value(of: envelope, at: 10)) < 1e-9)
        #expect(envelope.map(\.time) == envelope.map(\.time).sorted())
    }

    @Test func envelopeWithoutDuckingKeepsVolumeFlat() {
        let envelope = Ducking.envelope(start: 2, duration: 6, volume: 1, fadeIn: 0, fadeOut: 0, duck: [])
        #expect(envelope.count == 2)
        #expect(envelope.allSatisfy { $0.volume == 1 })
        #expect(envelope.first?.time == 2 && envelope.last?.time == 8)
    }

    @Test @MainActor func oldAudioItemsDecodeWithoutDucking() throws {
        var project = Project(name: "x")
        project.created = Date(timeIntervalSince1970: 1_790_000_000)
        project.modified = Date(timeIntervalSince1970: 1_790_000_123)
        project.addAudio(MediaRef(fileName: "m.m4a", kind: .audio, width: 0, height: 0, duration: 30, hasAudio: true), role: .music, at: 0)
        var json = try #require(String(data: ProjectStore.encode(project), encoding: .utf8))
        #expect(!json.contains("ducking"))
        json = json.replacingOccurrences(of: "\"luts\"", with: "\"other\"")
        let decoded = try ProjectStore.decode(Data(json.utf8))
        #expect(decoded.audio[0].ducking == nil)
        #expect(decoded.luts == nil)
        project.audio[0].ducking = AudioDucking(amount: 0.7)
        project.luts = [ImportedLUT(id: "lut-1.cube", name: "Teal")]
        let again = try ProjectStore.decode(ProjectStore.encode(project))
        #expect(again == project)
    }
}

@Suite("Export presets and GIF")
struct ExportPresetTests {
    @Test func presetsAreDistinctAndRecognised() {
        let all = ExportPreset.allCases.map(\.settings)
        #expect(Set(all.map { "\($0.resolution.rawValue)-\($0.frameRate)-\($0.codec.rawValue)" }).count == all.count)
        for preset in ExportPreset.allCases {
            #expect(ExportPreset.matching(preset.settings) == preset)
        }
        #expect(ExportPreset.matching(ExportSettings(resolution: .p480, frameRate: 25, codec: .h264)) == nil)
    }

    @Test func gifFrameTimesAreEvenAndCapped() {
        let times = GIFPlan.frameTimes(duration: 2)
        #expect(times.count == 24)
        #expect(times.first == 0)
        #expect(abs(times[1] - 1.0 / 12) < 1e-9)
        #expect(GIFPlan.frameTimes(duration: 100).count == Int(GIFPlan.maxDuration) * GIFPlan.framesPerSecond)
        #expect(GIFPlan.frameTimes(duration: 0).isEmpty)
        #expect(GIFPlan.frameTimes(duration: 0.01).count == 1)
        #expect(GIFPlan.frameDelay() == 0.08)
    }
}

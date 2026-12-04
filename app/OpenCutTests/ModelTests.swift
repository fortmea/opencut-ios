import CoreGraphics
import Foundation
import Testing
@testable import OpenCut

private func video(_ name: String = "a.mov", duration: Double = 4, width: Double = 1920, height: Double = 1080, audio: Bool = true) -> MediaRef {
    MediaRef(fileName: name, kind: .video, width: width, height: height, duration: duration, hasAudio: audio)
}

private func photo(_ name: String = "p.jpg") -> MediaRef {
    MediaRef(fileName: name, kind: .photo, width: 1000, height: 1500, duration: 0, hasAudio: false)
}

@Suite("Timeline")
struct TimelineTests {
    @Test func startsAreCumulative() {
        let clips = [Clip(media: video(), sourceDuration: 2), Clip(media: video(), sourceDuration: 3), Clip(media: photo(), sourceDuration: 1)]
        #expect(Timeline.starts(of: clips) == [0, 2, 5])
        #expect(Timeline.mainDuration(of: clips) == 6)
    }

    @Test func speedChangesLength() {
        var clip = Clip(media: video(), sourceDuration: 4)
        clip.speed = 2
        #expect(clip.duration == 2)
        clip.speed = 0.5
        #expect(clip.duration == 8)
    }

    @Test func transitionsOverlapAndAreLimitedToHalfAClip() {
        var a = Clip(media: video(), sourceDuration: 2)
        a.transitionOut = ClipTransition(kind: .dissolve, duration: 0.5)
        var b = Clip(media: video(), sourceDuration: 0.6)
        b.transitionOut = ClipTransition(kind: .dissolve, duration: 1)
        let c = Clip(media: video(), sourceDuration: 2)
        let clips = [a, b, c]
        #expect(Timeline.transitionDuration(after: 0, in: clips) == 0.3)
        #expect(Timeline.transitionDuration(after: 1, in: clips) == 0.3)
        #expect(Timeline.transitionDuration(after: 2, in: clips) == 0)
        let starts = Timeline.starts(of: clips)
        #expect(abs(starts[1] - 1.7) < 1e-9)
        #expect(abs(starts[2] - 2.0) < 1e-9)
    }

    @Test func lastClipTransitionIsIgnored() {
        var a = Clip(media: video(), sourceDuration: 2)
        a.transitionOut = ClipTransition(kind: .dissolve, duration: 0.5)
        #expect(Timeline.transitionDuration(after: 0, in: [a]) == 0)
        #expect(Timeline.mainDuration(of: [a]) == 2)
    }

    @Test func clipUnderPlayhead() {
        let clips = [Clip(media: video(), sourceDuration: 2), Clip(media: video(), sourceDuration: 3)]
        #expect(Timeline.clipIndex(at: 0, in: clips) == 0)
        #expect(Timeline.clipIndex(at: 1.99, in: clips) == 0)
        #expect(Timeline.clipIndex(at: 2, in: clips) == 1)
        #expect(Timeline.clipIndex(at: 5, in: clips) == 1)
        #expect(Timeline.clipIndex(at: 5.5, in: clips) == nil)
    }

    @Test func durationIncludesOverlaysAndAudio() {
        var project = Project(name: "t")
        project.clips = [Clip(media: video(), sourceDuration: 2)]
        project.addOverlay(.text(TextItem(text: "oi", duration: 3)), at: 4)
        #expect(Timeline.duration(of: project) == 7)
        project.addAudio(video("m.m4a", duration: 10), role: .music, at: 1)
        #expect(Timeline.duration(of: project) == 11)
    }

    @Test func lanesNeverOverlap() {
        let ids = (0 ..< 4).map { _ in UUID() }
        let lanes = Timeline.lanes(for: [
            (ids[0], 0, 3), (ids[1], 1, 2), (ids[2], 2, 5), (ids[3], 3, 4),
        ])
        #expect(lanes[ids[0]] == 0)
        #expect(lanes[ids[1]] == 1)
        #expect(lanes[ids[2]] == 1)
        #expect(lanes[ids[3]] == 0)
    }
}

@Suite("Edit operations")
struct EditOperationsTests {
    @Test func splitKeepsSourceAndTime() throws {
        var project = Project(name: "t")
        var clip = Clip(media: video(duration: 10), sourceStart: 1, sourceDuration: 4)
        clip.speed = 2
        clip.keyframes = [Keyframe(time: 0.5, transform: .identity, opacity: 1), Keyframe(time: 1.5, transform: .identity, opacity: 0.5)]
        clip.transitionOut = ClipTransition(kind: .dissolve)
        project.clips = [clip]
        let split = project.splitClip(at: 1)
        let second = try #require(split)
        #expect(project.clips.count == 2)
        #expect(project.clips[0].sourceStart == 1)
        #expect(project.clips[0].sourceDuration == 2)
        #expect(project.clips[0].transitionOut == nil)
        #expect(project.clips[0].keyframes.count == 1)
        #expect(project.clips[1].id == second)
        #expect(project.clips[1].sourceStart == 3)
        #expect(project.clips[1].sourceDuration == 2)
        #expect(project.clips[1].transitionOut != nil)
        #expect(project.clips[1].keyframes.first?.time == 0.5)
        #expect(Timeline.mainDuration(of: project.clips) == 2)
    }

    @Test func splitRefusesTinyPieces() {
        var project = Project(name: "t")
        project.clips = [Clip(media: video(), sourceDuration: 2)]
        #expect(project.splitClip(at: 0.05) == nil)
        #expect(project.splitClip(at: 1.97) == nil)
        #expect(project.clips.count == 1)
    }

    @Test func splitPhotoKeepsSourceStartAtZero() {
        var project = Project(name: "t")
        project.clips = [Clip(media: photo(), sourceDuration: 3)]
        project.splitClip(at: 1)
        #expect(project.clips.map(\.sourceStart) == [0, 0])
        #expect(project.clips.map(\.sourceDuration) == [1, 2])
    }

    @Test func trimStaysInsideMedia() {
        let clip = Clip(media: video(duration: 5), sourceStart: 1, sourceDuration: 2)
        let longer = Project.trimmed(clip, sourceStart: 1, sourceDuration: 10)
        #expect(longer.sourceDuration == 4)
        let earlier = Project.trimmed(clip, sourceStart: -3, sourceDuration: 2)
        #expect(earlier.sourceStart == 0)
        let tiny = Project.trimmed(clip, sourceStart: 1, sourceDuration: 0.01)
        #expect(tiny.sourceDuration == Timeline.minimumDuration)
        let still = Project.trimmed(Clip(media: photo(), sourceDuration: 3), sourceStart: 5, sourceDuration: 20)
        #expect(still.sourceStart == 0)
        #expect(still.sourceDuration == 20)
    }

    @Test func speedScalesKeyframes() {
        var project = Project(name: "t")
        var clip = Clip(media: video(), sourceDuration: 4)
        clip.keyframes = [Keyframe(time: 2, transform: .identity, opacity: 1)]
        project.clips = [clip]
        project.setSpeed(clip.id, 2)
        #expect(project.clips[0].duration == 2)
        #expect(project.clips[0].keyframes[0].time == 1)
        project.setSpeed(clip.id, 100)
        #expect(project.clips[0].speed == 10)
    }

    @Test func deletingTheLastClipClearsTheDanglingTransition() {
        var project = Project(name: "t")
        var a = Clip(media: video(), sourceDuration: 2)
        a.transitionOut = ClipTransition(kind: .slideLeft)
        let b = Clip(media: video(), sourceDuration: 2)
        project.clips = [a, b]
        project.deleteClip(b.id)
        #expect(project.clips.count == 1)
        #expect(project.clips[0].transitionOut == nil)
    }

    @Test func moveSwapsNeighbours() {
        var project = Project(name: "t")
        let a = Clip(media: video("a.mov"), sourceDuration: 1)
        let b = Clip(media: video("b.mov"), sourceDuration: 1)
        project.clips = [a, b]
        project.moveClip(a.id, by: 1)
        #expect(project.clips.map(\.id) == [b.id, a.id])
        project.moveClip(a.id, by: 1)
        #expect(project.clips.map(\.id) == [b.id, a.id])
    }

    @Test func extractAudioMutesTheClip() throws {
        var project = Project(name: "t")
        let clip = Clip(media: video(duration: 6), sourceStart: 1, sourceDuration: 3)
        project.clips = [Clip(media: photo(), sourceDuration: 2), clip]
        let extracted = project.extractAudio(fromClip: clip.id)
        let audioID = try #require(extracted)
        let audio = try #require(project.audio.first { $0.id == audioID })
        #expect(audio.start == 2)
        #expect(audio.sourceStart == 1)
        #expect(audio.sourceDuration == 3)
        #expect(project.clips[1].muted)
    }

    @Test func extractAudioNeedsSound() {
        var project = Project(name: "t")
        let clip = Clip(media: video(audio: false), sourceDuration: 2)
        project.clips = [clip]
        #expect(project.extractAudio(fromClip: clip.id) == nil)
    }

    @Test func splitTextOverlay() throws {
        var project = Project(name: "t")
        let id = project.addOverlay(.text(TextItem(text: "oi", duration: 4)), at: 1)
        let split = project.splitOverlay(id, at: 2)
        let second = try #require(split)
        #expect(project.overlays.count == 2)
        #expect(project.overlays[0].duration == 1)
        let right = try #require(project.overlays.first { $0.id == second })
        #expect(right.start == 2)
        #expect(right.duration == 3)
    }

    @Test func overlayClipSharesItsID() {
        var project = Project(name: "t")
        let clip = Clip(media: video(), sourceDuration: 2)
        let id = project.addOverlay(.clip(clip), at: 0)
        #expect(id == clip.id)
        project.updateClip(id) { $0.opacity = 0.5 }
        #expect(project.overlays[0].clip?.opacity == 0.5)
    }

    @Test func splitAudio() throws {
        var project = Project(name: "t")
        let id = project.addAudio(video("m.m4a", duration: 10), role: .music, at: 2)
        let split = project.splitAudio(id, at: 5)
        let second = try #require(split)
        #expect(project.audio[0].sourceDuration == 3)
        let right = try #require(project.audio.first { $0.id == second })
        #expect(right.start == 5)
        #expect(right.sourceStart == 3)
        #expect(right.sourceDuration == 7)
    }

    @Test func keyframesUpsert() {
        var frames: [Keyframe] = []
        frames = Project.upsertKeyframe(frames, at: 1, transform: .identity, opacity: 1)
        frames = Project.upsertKeyframe(frames, at: 0.5, transform: .identity, opacity: 1)
        frames = Project.upsertKeyframe(frames, at: 1.001, transform: Transform(x: 0.2), opacity: 0.4)
        #expect(frames.count == 2)
        #expect(frames.map(\.time) == [0.5, 1])
        #expect(frames[1].opacity == 0.4)
    }
}

@Suite("Motion")
struct MotionTests {
    @Test func noKeyframesUsesBaseValues() {
        var text = TextItem(text: "a")
        text.transform = Transform(x: 0.1, y: 0.2, scale: 2, rotation: 30)
        text.opacity = 0.7
        let state = Motion.keyframed(text, at: 1)
        #expect(state.transform == text.transform)
        #expect(state.opacity == 0.7)
    }

    @Test func keyframesInterpolateWithEasing() {
        var text = TextItem(text: "a", duration: 4)
        text.keyframes = [
            Keyframe(time: 1, transform: Transform(x: 0), opacity: 0),
            Keyframe(time: 3, transform: Transform(x: 1), opacity: 1),
        ]
        #expect(Motion.keyframed(text, at: 0).transform.x == 0)
        #expect(Motion.keyframed(text, at: 4).transform.x == 1)
        let middle = Motion.keyframed(text, at: 2)
        #expect(abs(middle.transform.x - 0.5) < 1e-9)
        #expect(abs(middle.opacity - 0.5) < 1e-9)
        let quarter = Motion.keyframed(text, at: 1.5)
        #expect(quarter.transform.x < 0.25)
    }

    @Test func animationsFitTheItem() {
        var text = TextItem(text: "a", duration: 1)
        text.animationIn = ItemAnimation(kind: .fade, duration: 1)
        text.animationOut = ItemAnimation(kind: .fade, duration: 1)
        let spans = Motion.animationSpans(text)
        #expect(spans.in == 0.5)
        #expect(spans.out == 0.5)
    }

    @Test func fadeInAndOut() {
        var text = TextItem(text: "a", duration: 4)
        text.animationIn = ItemAnimation(kind: .fade, duration: 1)
        text.animationOut = ItemAnimation(kind: .fade, duration: 1)
        #expect(Motion.state(of: text, at: 0).opacity == 0)
        #expect(abs(Motion.state(of: text, at: 0.5).opacity - 0.5) < 1e-9)
        #expect(Motion.state(of: text, at: 2).opacity == 1)
        #expect(abs(Motion.state(of: text, at: 3.5).opacity - 0.5) < 1e-9)
    }

    @Test func typewriterReveals() {
        var text = TextItem(text: "abcd", duration: 2)
        text.animationIn = ItemAnimation(kind: .typewriter, duration: 1)
        #expect(Motion.state(of: text, at: 0.5).reveal == 0.5)
        #expect(Motion.state(of: text, at: 1.5).reveal == 1)
    }

    @Test func slideStartsOffCanvas() {
        var text = TextItem(text: "a", duration: 2)
        text.animationIn = ItemAnimation(kind: .slideLeft, duration: 0.5)
        #expect(Motion.state(of: text, at: 0).transform.x == 1)
        #expect(Motion.state(of: text, at: 1).transform.x == 0)
    }
}

@Suite("Project file")
struct ProjectCodingTests {
    @Test @MainActor func roundTrip() throws {
        var project = Project(name: "Férias 🏖️")
        // Project files store dates to the second.
        project.created = Date(timeIntervalSince1970: 1_790_000_000)
        project.modified = Date(timeIntervalSince1970: 1_790_000_123)
        var clip = Clip(media: video(), sourceStart: 0.5, sourceDuration: 2)
        clip.filter = FilterSetting(id: "vivid", intensity: 0.8)
        clip.effects = [EffectSetting(id: "shake", amount: 0.3)]
        clip.chromaKey = ChromaKey()
        clip.transitionOut = ClipTransition(kind: .zoomIn, duration: 0.7)
        clip.keyframes = [Keyframe(time: 1, transform: Transform(x: 0.1, y: -0.1, scale: 1.2, rotation: 15), opacity: 0.9)]
        project.clips = [clip, Clip(media: photo(), sourceDuration: 3)]
        var text = TextItem(text: "Olá\nmundo", style: TextStyle(fontName: "Futura-Bold", strokeColor: .black))
        text.animationIn = ItemAnimation(kind: .typewriter, duration: 1)
        project.addOverlay(.text(text), at: 1)
        project.addOverlay(.clip(Clip(media: video("b.mov"), sourceDuration: 1)), at: 0.5)
        project.addAudio(MediaRef(fileName: "m.m4a", kind: .audio, width: 0, height: 0, duration: 30, hasAudio: true), role: .music, at: 0)
        project.canvas = CanvasSettings(aspect: .r1x1, background: .color(.pink))
        project.export = ExportSettings(resolution: .p2160, frameRate: 60, codec: .hevc)

        let data = try ProjectStore.encode(project)
        let decoded = try ProjectStore.decode(data)
        #expect(decoded == project)
    }

    @Test func renderSizeIsEvenAndKeepsTheAspect() {
        var project = Project(name: "t")
        project.canvas.aspect = .r9x16
        #expect(project.renderSize(shortSide: 1080) == CGSize(width: 1080, height: 1920))
        project.canvas.aspect = .r16x9
        #expect(project.renderSize(shortSide: 720) == CGSize(width: 1280, height: 720))
        project.canvas.aspect = .r21x9
        let wide = project.renderSize(shortSide: 1080)
        #expect(Int(wide.width) % 2 == 0)
        project.canvas.aspect = .original
        project.clips = [Clip(media: video(width: 1080, height: 1920), sourceDuration: 1)]
        #expect(project.renderSize(shortSide: 720) == CGSize(width: 720, height: 1280))
        project.clips[0].rotationSteps = 1
        #expect(project.renderSize(shortSide: 720) == CGSize(width: 1280, height: 720))
    }

    @Test @MainActor func storeSavesListsAndDuplicates() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("store-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ProjectStore(documents: folder)
        var project = try store.create()
        project.name = "Um"
        try store.save(project)
        let copy = try store.duplicate(project.id)
        store.reload()
        #expect(store.summaries.count == 2)
        #expect(try store.load(copy.id).name == "Um" + String(localized: " (cópia)"))
        try store.delete(project.id)
        #expect(store.summaries.count == 1)
    }
}

@Suite("Captions and keying")
struct HelperTests {
    @Test func captionLinesBreakAtPausesAndLength() {
        let words = [
            HeardWord(text: "Olá", start: 0, duration: 0.3),
            HeardWord(text: "pessoal.", start: 0.35, duration: 0.4),
            HeardWord(text: "Hoje", start: 0.9, duration: 0.3),
            HeardWord(text: "vamos", start: 1.25, duration: 0.3),
            HeardWord(text: "editar", start: 3, duration: 0.4),
        ]
        let lines = Captioner.lines(from: words)
        #expect(lines.map(\.text) == ["Olá pessoal.", "Hoje vamos", "editar"])
        #expect(lines[0].start == 0)
        #expect(lines[1].end <= lines[2].start)
    }

    @Test func chromaKeyRemovesTheKeyHueOnly() {
        let green = ChromaKeyer.hsv(0, 1, 0).h
        #expect(ChromaKeyer.alphaFor(0, 0.9, 0.1, keyHue: green, tolerance: 0.2, softness: 0.1) == 0)
        #expect(ChromaKeyer.alphaFor(1, 0, 0, keyHue: green, tolerance: 0.2, softness: 0.1) == 1)
        #expect(ChromaKeyer.alphaFor(0.5, 0.5, 0.5, keyHue: green, tolerance: 0.2, softness: 0.1) == 1)
        let data = ChromaKeyer.cubeData(for: ChromaKey())
        #expect(data.count == ChromaKeyer.cubeSize * ChromaKeyer.cubeSize * ChromaKeyer.cubeSize * 4 * MemoryLayout<Float>.size)
    }

    @Test func orientationFromTransform() {
        #expect(MediaImporter.orientation(of: .identity) == .up)
        #expect(MediaImporter.orientation(of: CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 1080, ty: 0)) == .right)
        #expect(MediaImporter.orientation(of: CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 1920, ty: 1080)) == .down)
        #expect(MediaImporter.orientation(of: CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: 1920)) == .left)
    }

    @Test func textRasterizes() throws {
        var text = TextItem(text: "OpenCut\nteste", style: TextStyle(strokeColor: .black, backgroundColor: .white, shadow: true))
        text.style.alignment = .left
        let image = try #require(TextRasterizer.image(for: text, canvasHeight: 1920, revealedCharacters: 20))
        #expect(image.width > 100)
        #expect(image.height > 100)
        let size = TextRasterizer.size(of: text, canvasHeight: 1920)
        #expect(abs(size.width - CGFloat(image.width)) <= 1)
    }
}

@MainActor
struct PackageTests {
    @Test func exportedProjectImportsAsANewProject() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("pkg-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        let store = ProjectStore(documents: base)
        var project = try store.create()
        let media = MediaRef(fileName: "a.mov", kind: .video, width: 10, height: 10, duration: 2, hasAudio: false)
        project.clips = [Clip(media: media, sourceDuration: 2)]
        try store.save(project)
        try Data("x".utf8).write(to: store.mediaURL(project: project.id, fileName: "a.mov"))

        let package = try store.exportPackage(project.id)
        let imported = try store.importPackage(package)
        #expect(imported.id != project.id)
        #expect(imported.clips.count == 1)
        #expect(FileManager.default.fileExists(atPath: store.mediaURL(project: imported.id, fileName: "a.mov").path))
        #expect(store.summaries.count == 2)

        #expect(throws: PackageError.self) { try store.importPackage(base) }
    }
}

struct BeatTests {
    @Test func snapsCutsToTheNearestBeatAndKeepsTheLastClip() {
        var project = Project(name: "x")
        let media = video("a.mov", duration: 10)
        project.clips = [Clip(media: media, sourceDuration: 2), Clip(media: media, sourceDuration: 2), Clip(media: media, sourceDuration: 2)]
        let moved = project.snapCuts(to: [0.5, 1.8, 3.9, 6.0])
        #expect(moved == 2)
        #expect(abs(project.clips[0].duration - 1.8) < 1e-6)
        #expect(abs(project.clips[1].duration - 2.1) < 1e-6)
        #expect(project.clips[2].duration == 2)
    }

    @Test func ignoresBeatsThatWouldMakeAClipTooShort() {
        var project = Project(name: "x")
        let media = video("a.mov", duration: 10)
        project.clips = [Clip(media: media, sourceDuration: 2), Clip(media: media, sourceDuration: 2)]
        #expect(project.snapCuts(to: [0.1]) == 0)
        #expect(project.clips[0].duration == 2)
    }

    @Test func detectsPulsesInEnergy() {
        var energy = [Float](repeating: 0.001, count: 400)
        for beat in [50, 100, 150, 200, 250, 300] { for offset in 0 ..< 6 { energy[beat + offset] = 0.5 } }
        let found = BeatDetector.peaks(inEnergy: energy, hop: 0.01)
        #expect(found.count == 6)
        #expect(abs(found[0] - 0.5) < 0.03)
    }
}

struct BatchTests {
    @Test func editsSeveralItemsAtOnce() {
        var project = Project(name: "x")
        let media = video("a.mov", duration: 10)
        project.clips = [Clip(media: media, sourceDuration: 2), Clip(media: media, sourceDuration: 2), Clip(media: media, sourceDuration: 2)]
        project.clips[0].filter = FilterSetting(id: "mono")
        let all = project.clips.map { Selection.clip($0.id) }

        project.shareLook(of: all)
        #expect(project.clips.allSatisfy { $0.filter?.id == "mono" })

        project.setSpeed(2, for: all)
        #expect(project.clips.allSatisfy { $0.speed == 2 })
        project.setMuted(true, for: all)
        #expect(project.clips.allSatisfy { $0.muted })

        let copies = project.duplicate(Array(all.prefix(2)))
        #expect(copies.count == 2)
        #expect(project.clips.count == 5)
        project.delete(all)
        #expect(project.clips.count == 2)
    }
}

struct SpeedCurveTests {
    @Test func everyCurveKeepsTheClipLength() {
        for curve in SpeedCurve.allCases {
            var clip = Clip(media: video("a.mov", duration: 10), sourceDuration: 6)
            clip.speed = 2
            clip.speedCurve = curve
            let total = clip.speedSlices.reduce(0) { $0 + $1.length / $1.speed }
            #expect(abs(total - clip.duration) < 1e-9, "\(curve.rawValue)")
            #expect(abs(clip.sourceOffset(atLocal: clip.duration) - 6) < 1e-6)
            #expect(abs(clip.sourceOffset(atLocal: 0)) < 1e-9)
        }
    }

    @Test func splittingACurvedClipKeepsTheCutAndTotalLength() throws {
        var clip = Clip(media: video("a.mov", duration: 10), sourceDuration: 6)
        clip.speedCurve = .hero
        let (left, right) = try #require(Project.split(clip, atLocal: 2))
        #expect(left.speedCurve == nil && right.speedCurve == nil)
        #expect(abs(left.duration - 2) < 1e-9)
        #expect(abs(left.duration + right.duration - clip.duration) < 1e-9)
    }
}

struct LocalizationTests {
    @Test func englishTranslationsAreShipped() throws {
        let bundle = Bundle(for: EditorModel.self)
        let path = try #require(bundle.path(forResource: "en", ofType: "lproj"), "en.lproj missing")
        let english = try #require(Bundle(path: path))
        #expect(english.localizedString(forKey: "Dividir", value: nil, table: nil) == "Split")
        #expect(english.localizedString(forKey: "Novo projeto", value: nil, table: nil) == "New project")
        #expect(english.localizedString(forKey: "Excluir e fechar espaço", value: nil, table: nil) == "Delete and close gap")
    }
}

struct LayerTests {
    private func text(_ name: String, at start: Double, length: Double = 2) -> (OverlayContent, Double) {
        (.text(TextItem(text: name, duration: length)), start)
    }

    private func project() -> (Project, [UUID]) {
        var project = Project(name: "x")
        project.clips = [Clip(media: video("a.mov", duration: 10), sourceDuration: 10)]
        var ids: [UUID] = []
        for (name, start) in [("A", 0.0), ("B", 5.0)] {
            let (content, at) = text(name, at: start)
            ids.append(project.addOverlay(content, at: at))
        }
        return (project, ids)
    }

    @Test func itemsThatDoNotOverlapShareTheTopLayer() {
        let (project, ids) = project()
        #expect(project.overlayRows().count == 1)
        #expect(project.overlays.allSatisfy { $0.layer == project.overlays[0].layer })
        #expect(ids.count == 2)
    }

    @Test func anOverlappingItemGetsAHigherLayerAndDrawsOnTop() {
        var (project, ids) = project()
        project.updateOverlay(ids[1]) { $0.start = 1 } // now overlaps A
        project.normalizeOverlayLayers()
        let layers = project.overlayLayers()
        #expect(layers[ids[1]]! > layers[ids[0]]!)
        #expect(project.overlaysBackToFront().last?.id == ids[1])
        #expect(project.overlayRows().first?.first?.id == ids[1])
    }

    @Test func movingAnItemUpAndDownChangesTheDrawOrder() {
        var (project, ids) = project()
        project.updateOverlay(ids[1]) { $0.start = 1 }
        project.normalizeOverlayLayers()
        // B is in front; send it down one layer, to A's row, where it overlaps: it lands just above A again.
        project.moveOverlayLayer(ids[0], by: 1)
        #expect(project.overlaysBackToFront().last?.id == ids[0])
        project.moveOverlayLayer(ids[0], by: -1)
        #expect(project.overlaysBackToFront().last?.id == ids[1])
    }

    @Test func movingPastTheTopMakesANewLayerAndTheOnlyTopItemStaysPut() {
        var (project, ids) = project()
        let before = project.overlayLayers()
        project.moveOverlayLayer(ids[0], by: 1) // A shares the only layer with B: goes above
        #expect(project.overlayLayers()[ids[0]]! > before[ids[0]]!)
        let top = project.overlayLayers()[ids[0]]
        project.moveOverlayLayer(ids[0], by: 3) // alone in the top layer: no change
        #expect(project.overlayLayers()[ids[0]] == top)
    }

    @Test func oldProjectsKeepTheirLayoutUntilEdited() {
        var project = Project(name: "old")
        project.overlays = [
            OverlayItem(start: 0, content: .text(TextItem(text: "t", duration: 2))),
            OverlayItem(start: 0, content: .clip(Clip(media: video("b.mov"), sourceDuration: 2))),
        ]
        let layers = project.overlayLayers()
        // Media rows first, text rows above them.
        #expect(layers[project.overlays[1].id]! < layers[project.overlays[0].id]!)
        project.normalizeOverlayLayers()
        #expect(project.overlays.allSatisfy { $0.layer == nil })
    }
}

@Suite("Markers")
struct MarkerTests {
    @Test func toggleAddsAndRemoves() {
        var project = Project(name: "m")
        let first = project.toggleMarker(at: 2)
        let second = project.toggleMarker(at: 5)
        #expect(first && second)
        #expect(project.sortedMarkers == [2, 5])
        let third = project.toggleMarker(at: 2.05)
        #expect(!third, "near an existing marker removes it")
        #expect(project.sortedMarkers == [5])
        _ = project.toggleMarker(at: 5)
        #expect(project.markers == nil)
    }

    @Test func neighbours() {
        var project = Project(name: "m")
        for t in [1.0, 3.0, 6.0] { project.toggleMarker(at: t) }
        #expect(project.marker(after: 3) == 6)
        #expect(project.marker(before: 3) == 1)
        #expect(project.marker(before: 1) == nil)
        #expect(project.marker(after: 6) == nil)
    }

    @Test func oldProjectsWithoutMarkersStillDecode() throws {
        let data = try JSONEncoder().encode(Project(name: "old"))
        let decoded = try JSONDecoder().decode(Project.self, from: data)
        #expect(decoded.markers == nil)
    }
}

@Suite("Clipboard")
@MainActor
struct ClipboardTests {
    private func media(_ name: String) -> MediaRef {
        MediaRef(fileName: name, kind: .video, width: 320, height: 240, duration: 4, hasAudio: true)
    }

    @Test func pastedClipGetsNewIdsAndLandsAtThePlayhead() throws {
        var source = Project(name: "a")
        let clip = EditorModel.clip(for: media("a.mov"))
        source.clips = [clip, EditorModel.clip(for: media("b.mov"))]
        source.clips[0].transitionOut = ClipTransition(kind: .dissolve, duration: 0.5)
        let content = try #require(source.clipboardContent(of: .clip(clip.id)))
        var target = Project(name: "b")
        target.clips = [EditorModel.clip(for: media("c.mov"))]
        let selection = target.paste(content, at: 100)
        #expect(target.clips.count == 2)
        guard case .clip(let id) = selection else { Issue.record("not a clip"); return }
        #expect(id != clip.id)
        #expect(target.clips.last?.transitionOut == nil)
        #expect(content.mediaFiles == ["a.mov"])
    }

    @Test func pastedOverlayAndAudioStartAtTheTime() throws {
        var source = Project(name: "a")
        var text = TextItem(text: "oi")
        text.duration = 2
        let overlayID = source.addOverlay(.text(text), at: 1)
        let audioID = source.addAudio(media("m.m4a"), role: .music, at: 0)
        var target = Project(name: "b")
        let overlay = try #require(source.clipboardContent(of: .overlay(overlayID)))
        let audio = try #require(source.clipboardContent(of: .audio(audioID)))
        target.paste(overlay, at: 5)
        target.paste(audio, at: 7)
        #expect(target.overlays.first?.start == 5)
        #expect(target.audio.first?.start == 7)
        #expect(target.audio.first?.id != audioID)
    }
}


// MARK: - Data safety

/// A permission provider that never shows a prompt and records what was asked.
@MainActor
final class FakePermissions: PermissionProvider {
    var microphone: PermissionStatus
    var speech: PermissionStatus
    var grants = false
    private(set) var prompts = 0
    var onPrompt: (() -> Void)?

    init(microphone: PermissionStatus = .granted, speech: PermissionStatus = .granted) {
        self.microphone = microphone
        self.speech = speech
    }

    func microphoneStatus() -> PermissionStatus { microphone }
    func requestMicrophone() async -> Bool { prompts += 1; onPrompt?(); return grants }
    func speechStatus() -> PermissionStatus { speech }
    func requestSpeech() async -> Bool { prompts += 1; onPrompt?(); return grants }
}

private final class BundleAnchor {}

@MainActor
private func makeStore() -> (store: ProjectStore, base: URL) {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent("safety-\(UUID().uuidString)")
    return (ProjectStore(documents: base), base)
}

@MainActor
private func writeMedia(_ store: ProjectStore, _ project: Project, _ name: String) throws {
    let folder = store.mediaFolder(for: project.id)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data("x".utf8).write(to: folder.appendingPathComponent(name))
}

@Suite("Data safety")
@MainActor
struct DataSafetyTests {
    private func exists(_ store: ProjectStore, _ project: Project, _ path: String) -> Bool {
        FileManager.default.fileExists(atPath: store.mediaFolder(for: project.id).appendingPathComponent(path).path)
    }

    @Test func removeUnusedMediaKeepsClipboardMedia() throws {
        let (store, base) = makeStore()
        defer { try? FileManager.default.removeItem(at: base) }
        var project = try store.create()
        let cut = Clip(media: video("cut.mov"), sourceDuration: 2)
        project.clips = [Clip(media: video("a.mov"), sourceDuration: 2)]
        try writeMedia(store, project, "a.mov")
        try writeMedia(store, project, "cut.mov")
        try writeMedia(store, project, "y.mov")
        store.clipboard = (.clip(cut), project.id)
        store.removeUnusedMedia(of: project)
        #expect(exists(store, project, "a.mov"))
        #expect(exists(store, project, "cut.mov"))
        #expect(!exists(store, project, "y.mov"))
        // Media copied from another project is not this project's to keep.
        store.clipboard = (.clip(cut), UUID())
        store.removeUnusedMedia(of: project)
        #expect(!exists(store, project, "cut.mov"))
    }

    @Test func removeUnusedMediaKeepsProxiesFolder() throws {
        let (store, base) = makeStore()
        defer { try? FileManager.default.removeItem(at: base) }
        var project = try store.create()
        project.clips = [Clip(media: video("a.mov"), sourceDuration: 2)]
        try writeMedia(store, project, "a.mov")
        try writeMedia(store, project, "y.mov")
        let proxies = MediaProxy.folder(in: store.mediaURL(project: project.id, fileName: "a.mov"))
        try FileManager.default.createDirectory(at: proxies, withIntermediateDirectories: true)
        try Data("p".utf8).write(to: proxies.appendingPathComponent("a.mp4"))
        store.removeUnusedMedia(of: project)
        #expect(exists(store, project, "Proxies"))
        #expect(exists(store, project, "Proxies/a.mp4"))
        #expect(!exists(store, project, "y.mov"))
    }

    @Test func removeUnusedMediaDeletesProxyOfRemovedFile() throws {
        let (store, base) = makeStore()
        defer { try? FileManager.default.removeItem(at: base) }
        var project = try store.create()
        project.clips = [Clip(media: video("a.mov"), sourceDuration: 2)]
        try writeMedia(store, project, "a.mov")
        try writeMedia(store, project, "y.mov")
        let proxies = MediaProxy.folder(in: store.mediaURL(project: project.id, fileName: "a.mov"))
        try FileManager.default.createDirectory(at: proxies, withIntermediateDirectories: true)
        try Data("p".utf8).write(to: proxies.appendingPathComponent("a.mp4"))
        try Data("p".utf8).write(to: proxies.appendingPathComponent("y.mp4"))
        try Data("p".utf8).write(to: proxies.appendingPathComponent("gone.mp4"))
        store.removeUnusedMedia(of: project)
        #expect(exists(store, project, "Proxies/a.mp4"))
        #expect(!exists(store, project, "Proxies/y.mp4"))
        #expect(!exists(store, project, "Proxies/gone.mp4"))
    }

    @Test func pasteWithMissingMediaToastsAndDoesNothing() throws {
        let (store, base) = makeStore()
        defer { try? FileManager.default.removeItem(at: base) }
        var project = try store.create()
        project.clips = [Clip(media: video("a.mov"), sourceDuration: 2)]
        try store.save(project)
        let model = EditorModel(project: project, store: store, permissions: FakePermissions())
        let missing = Clip(media: video("missing.mov"), sourceDuration: 2)
        // Same project: the file must exist too.
        store.clipboard = (.clip(missing), project.id)
        model.paste()
        #expect(model.toast != nil)
        #expect(model.project.clips.count == 1)
        // Another project.
        model.toast = nil
        store.clipboard = (.clip(missing), UUID())
        model.paste()
        #expect(model.toast != nil)
        #expect(model.project.clips.count == 1)
        // And it works when the file is there.
        model.toast = nil
        try writeMedia(store, project, "missing.mov")
        store.clipboard = (.clip(missing), project.id)
        model.paste()
        #expect(model.project.clips.count == 2)
        model.close()
    }

    @Test func saveNowPersistsLastEditImmediately() throws {
        let (store, base) = makeStore()
        defer { try? FileManager.default.removeItem(at: base) }
        let project = try store.create()
        let model = EditorModel(project: project, store: store, permissions: FakePermissions())
        model.edit { $0.name = "Última edição" }
        model.saveNow()
        let reopened = ProjectStore(documents: base)
        #expect(try reopened.load(project.id).name == "Última edição")
        model.close()
    }

    @Test func voiceDeniedNeverPrompts() async throws {
        let (store, base) = makeStore()
        defer { try? FileManager.default.removeItem(at: base) }
        let project = try store.create()
        let fake = FakePermissions(microphone: .denied)
        let model = EditorModel(project: project, store: store, permissions: fake)
        await model.toggleRecording()
        #expect(fake.prompts == 0)
        #expect(model.toast?.contains("Microfone") == true)
        #expect(!model.recorder.isRecording)
        model.close()
    }

    @Test func voiceUndeterminedSavesBeforePrompt() async throws {
        let (store, base) = makeStore()
        defer { try? FileManager.default.removeItem(at: base) }
        let project = try store.create()
        let fake = FakePermissions(microphone: .undetermined)
        let model = EditorModel(project: project, store: store, permissions: fake)
        model.edit { $0.name = "Antes do microfone" }
        var savedAtPrompt: String?
        fake.onPrompt = { savedAtPrompt = try? store.load(project.id).name }
        await model.toggleRecording()
        #expect(fake.prompts == 1)
        #expect(savedAtPrompt == "Antes do microfone")
        #expect(model.toast != nil) // the fake refuses
        model.close()
    }

    @Test func captionUndeterminedSavesBeforePrompt() async throws {
        let (store, base) = makeStore()
        defer { try? FileManager.default.removeItem(at: base) }
        var project = try store.create()
        project.clips = [Clip(media: video("a.mov"), sourceDuration: 2)]
        try store.save(project)
        let fake = FakePermissions(speech: .undetermined)
        let model = EditorModel(project: project, store: store, permissions: fake)
        model.edit { $0.name = "Antes da fala" }
        var savedAtPrompt: String?
        fake.onPrompt = { savedAtPrompt = try? store.load(project.id).name }
        await model.generateCaptions(language: "pt-BR")
        #expect(fake.prompts == 1)
        #expect(savedAtPrompt == "Antes da fala")
        #expect(model.toast != nil)
        // Denied: never prompts.
        fake.speech = .denied
        await model.generateCaptions(language: "pt-BR")
        #expect(fake.prompts == 1)
        model.close()
    }

    @Test func truncatedProjectFallsBackToBackup() throws {
        let (store, base) = makeStore()
        defer { try? FileManager.default.removeItem(at: base) }
        var project = try store.create()
        project.name = "Um"
        try store.save(project)
        project.name = "Dois"
        try store.save(project)
        let main = store.folder(for: project.id).appendingPathComponent("project.json")
        #expect(FileManager.default.fileExists(atPath: main.path + ".bak"))
        let whole = try Data(contentsOf: main)
        try whole.prefix(whole.count / 2).write(to: main)
        let reopened = ProjectStore(documents: base)
        #expect(reopened.loadError == nil)
        #expect(reopened.summaries.count == 1)
        #expect(try reopened.load(project.id).name == "Um")
        // The main file was restored, so the next load reads it directly.
        #expect(try ProjectStore.decode(Data(contentsOf: main)).name == "Um")
        // Without a backup a damaged file is still an error.
        try Data("{".utf8).write(to: main)
        try FileManager.default.removeItem(atPath: main.path + ".bak")
        #expect(throws: (any Error).self) { try reopened.load(project.id) }
    }

    @Test func version99ProjectIsRefusedAndNotOverwritten() throws {
        let (store, base) = makeStore()
        defer { try? FileManager.default.removeItem(at: base) }
        var project = try store.create()
        project.name = "Futuro"
        try store.save(project)
        let main = store.folder(for: project.id).appendingPathComponent("project.json")
        var json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: main)) as? [String: Any])
        json["version"] = 99
        json["novidade"] = ["x": 1]
        let future = try JSONSerialization.data(withJSONObject: json)
        try future.write(to: main)
        #expect(throws: PackageError.self) { try store.load(project.id) }
        #expect(throws: PackageError.self) { try store.save(project) }
        #expect(try Data(contentsOf: main) == future)
        let reopened = ProjectStore(documents: base)
        #expect(reopened.loadError != nil)
    }

    @Test func fixture021StillDecodes() throws {
        let url = try #require(Bundle(for: BundleAnchor.self).url(forResource: "project-0.2.1", withExtension: "json"))
        let project = try ProjectStore.decodeChecked(Data(contentsOf: url))
        #expect(project.name == "Fixture 0.2.1")
        #expect(project.clips.count == 3)
        #expect(project.clips[0].keyframes.count == 2)
        #expect(project.clips[0].transitionOut != nil)
        #expect(project.overlays.count == 2)
        #expect(project.audio.count == 1)
        #expect(project.markers == [1.5, 3])
    }

    @Test func cancelledOrEmptyThumbnailsAreNotCached() throws {
        let cache = TimelineMediaCache()
        let context = try #require(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = SendableImage(image: try #require(context.makeImage()))
        #expect(!cache.storeFrames([image], for: "a", cancelled: true))
        #expect(!cache.storeFrames([], for: "a", cancelled: false))
        #expect(cache.frames["a"] == nil)
        #expect(cache.storeFrames([image], for: "a", cancelled: false))
        #expect(cache.frames["a"]?.count == 1)
        #expect(!cache.storeWaveform([0.1], for: "w", cancelled: true))
        #expect(cache.storeWaveform([0.1], for: "w", cancelled: false))
    }
}

@MainActor
@Suite("Interaction correctness")
struct InteractionTests {
    private func overlayProject(start: Double, duration: Double = 2) -> (Project, UUID) {
        var project = Project(name: "t")
        let item = OverlayItem(start: start, content: .text(TextItem(text: "t", duration: duration)))
        project.overlays = [item]
        return (project, item.id)
    }

    @Test func selectedMotionNilOutsideItemRange() throws {
        let (store, base) = makeStore()
        defer { try? FileManager.default.removeItem(at: base) }
        let (project, id) = overlayProject(start: 5)
        let model = EditorModel(project: project, store: store, permissions: FakePermissions())
        model.selection = .overlay(id)
        // The playhead is at 0, the item starts at 5.
        #expect(model.selectedLocalTime == nil)
        #expect(model.selectedMotion == nil)
        #expect(!model.hasKeyframeAtPlayhead)
        // Pure mapping: before, after, and the selection kinds that are not visual.
        #expect(project.localTime(of: .overlay(id), at: 4.9) == nil)
        #expect(project.localTime(of: .overlay(id), at: 7.1) == nil)
        #expect(project.localTime(of: .overlay(id), at: 6) == 1)
        #expect(project.localTime(of: .transition(UUID()), at: 6) == nil)
        // Gestures and keyframes do nothing outside the item.
        model.setSelectedMotion(transform: Transform(x: 0.5), opacity: 1)
        #expect(model.project == project)
        model.close()
    }

    @Test func selectedMotionNonNilAtEdges() throws {
        let (store, base) = makeStore()
        defer { try? FileManager.default.removeItem(at: base) }
        let (project, id) = overlayProject(start: 0)
        let model = EditorModel(project: project, store: store, permissions: FakePermissions())
        model.selection = .overlay(id)
        #expect(model.selectedMotion != nil) // playhead 0 is the first edge
        #expect(project.localTime(of: .overlay(id), at: 2) == 2) // last edge
        #expect(project.localTime(of: .overlay(id), at: 2.0 + 1.0 / 90) != nil) // inside the tolerance
        #expect(project.localTime(of: .overlay(id), at: 2.0 + 1.0 / 30) == nil)
        #expect(project.localTime(of: .overlay(id), at: -1.0 / 90) != nil)
        // Main clips: second clip starts at 2.
        var two = Project(name: "t")
        two.clips = [Clip(media: video("a.mov"), sourceDuration: 2), Clip(media: video("b.mov"), sourceDuration: 2)]
        #expect(two.localTime(of: .clip(two.clips[1].id), at: 1) == nil)
        #expect(two.localTime(of: .clip(two.clips[1].id), at: 3) == 1)
        #expect(two.localTime(of: .clip(two.clips[0].id), at: 2) == 2)
        model.close()
    }

    @Test func editAfterUnmatchedBeginInteractionIsUndoable() throws {
        let (store, base) = makeStore()
        defer { try? FileManager.default.removeItem(at: base) }
        var project = try store.create()
        project.clips = [Clip(media: video("a.mov"), sourceDuration: 2)]
        let model = EditorModel(project: project, store: store, permissions: FakePermissions())
        let id = project.clips[0].id
        model.selection = .clip(id)
        // A drag starts, the selection changes under it, the drag never ends.
        model.beginInteraction()
        model.edit { $0.name = "durante" }
        model.selection = nil
        #expect(!model.isInteracting)
        // The next edit is a normal undo step, and so is the next gesture.
        model.edit { $0.name = "depois" }
        model.undo()
        #expect(model.project.name == "durante")
        model.beginInteraction()
        #expect(model.isInteracting)
        model.edit { $0.name = "outro" }
        model.endInteraction()
        model.undo()
        #expect(model.project.name == "durante")
        model.close()
    }

    @Test func danglingInteractionEndsOnDemandAndIsHarmlessWhenIdle() throws {
        let (store, base) = makeStore()
        defer { try? FileManager.default.removeItem(at: base) }
        let project = try store.create()
        let model = EditorModel(project: project, store: store, permissions: FakePermissions())
        // Idle: nothing happens and no undo step is removed.
        model.edit { $0.name = "a" }
        model.endDanglingInteraction()
        #expect(model.canUndo)
        model.beginInteraction()
        model.edit { $0.name = "b" }
        model.endDanglingInteraction() // e.g. the scene left the foreground
        #expect(!model.isInteracting)
        model.undo()
        #expect(model.project.name == "a")
        model.close()
    }
}

@Suite("Snapping and trim to playhead")
struct SnappingTests {
    private func clipProject() -> (Project, UUID) {
        var project = Project(name: "t")
        let clip = Clip(media: video(duration: 10), sourceStart: 1, sourceDuration: 4)
        project.clips = [clip]
        return (project, clip.id)
    }

    // MARK: Snap

    @Test func snapNearestWithinThreshold() {
        #expect(Timeline.snap(2.05, candidates: [1, 2, 3], threshold: 0.1) == 2)
        #expect(Timeline.snap(2.04, candidates: [2.1, 2.0, 3], threshold: 0.1) == 2.0)
        // Equidistant: the earlier candidate wins, whatever the order.
        #expect(Timeline.snap(2.5, candidates: [3, 2], threshold: 0.6) == 2)
        #expect(Timeline.snap(2, candidates: [2.1, 1.9, 1.95], threshold: 0.2) == 1.95)
    }

    @Test func snapOutsideThresholdIsNil() {
        #expect(Timeline.snap(2.2, candidates: [2, 3], threshold: 0.1) == nil)
    }

    @Test func snapNoCandidates() {
        #expect(Timeline.snap(2, candidates: [], threshold: 1) == nil)
        #expect(Timeline.snapSpan(start: 1, duration: 2, candidates: [], threshold: 1) == nil)
    }

    @Test func snapSpanSnapsEitherEdge() throws {
        // The start is 0.05 from 3; the end (5.05) is far from everything.
        let head = try #require(Timeline.snapSpan(start: 3.05, duration: 2, candidates: [3, 9], threshold: 0.1))
        #expect(head.start == 3 && head.guide == 3)
        // The end (4.98) is 0.02 from 5, the start (2.98) is 0.12 from 3 (too far).
        let tail = try #require(Timeline.snapSpan(start: 2.98, duration: 2, candidates: [3.1, 5], threshold: 0.1))
        #expect(abs(tail.start - 3) < 1e-9 && tail.guide == 5)
    }

    @Test func snapExcludesDraggedItem() {
        var project = Project(name: "t")
        let a = OverlayItem(start: 2, content: .text(TextItem(text: "a", duration: 1)))
        let b = OverlayItem(start: 7, content: .text(TextItem(text: "b", duration: 1)))
        project.overlays = [a, b]
        let candidates = project.snapCandidates(excluding: a.id, playhead: 0)
        #expect(!candidates.contains(2))
        #expect(!candidates.contains(3))
        #expect(candidates.contains(7) && candidates.contains(8))
    }

    @Test func snapCandidatesIncludeMarkersEdgesPlayhead() {
        var project = Project(name: "t")
        project.clips = [Clip(media: video(), sourceDuration: 2), Clip(media: video(), sourceDuration: 3)]
        project.markers = [1.25]
        let overlay = OverlayItem(start: 4, content: .text(TextItem(text: "x", duration: 1.2)))
        project.overlays = [overlay]
        var music = AudioItem(media: video(), role: .music, start: 6, sourceStart: 1, sourceDuration: 3)
        music.beats = [0.5, 1.5, 2.5, 9]
        project.audio = [music]
        let all = project.snapCandidates(excluding: nil, playhead: 3.3)
        for expected in [0, 3.3, 1.25, 2, 5, 4, 5.2, 6, 9, 6.5, 7.5] {
            #expect(all.contains { abs($0 - expected) < 1e-9 }, "missing \(expected)")
        }
        // Beats outside the used part of the source (0.5 and 9) are not candidates.
        #expect(!all.contains { abs($0 - 5.5) < 1e-9 }) // the beat at 0.5 is before the used part of the source
        // Excluding the dragged audio drops its edges and beats.
        let without = project.snapCandidates(excluding: music.id, playhead: 0)
        #expect(!without.contains(6.5) && !without.contains(7.5))
    }

    @Test func snapThresholdScalesWithZoom() {
        let near = Timeline.snapThreshold(pixelsPerSecond: 60)
        let far = Timeline.snapThreshold(pixelsPerSecond: 120)
        #expect(abs(near * 60 - 8) < 1e-9)
        #expect(abs(far * 120 - 8) < 1e-9)
        #expect(abs(near - 2 * far) < 1e-9)
    }

    // MARK: Trim

    @Test func trimKeepAfterConstantSpeed() throws {
        var (project, id) = clipProject()
        project.clips[0].speed = 2 // 4 s of source = 2 s on the timeline
        let after = project
        let ok6967 = project.trim(.clip(id), keep: .after, at: 0.5)
        #expect(ok6967)
        let clip = project.clips[0]
        #expect(abs(clip.duration - 1.5) < 1e-9)
        #expect(abs(clip.sourceStart - 2) < 1e-9) // 1 + 0.5 s * speed 2
        #expect(abs(clip.sourceDuration - 3) < 1e-9)
        #expect(clip.id == id && clip.speed == 2)
        var before = after
        let ok9478 = before.trim(.clip(id), keep: .before, at: 0.5)
        #expect(ok9478)
        #expect(abs(before.clips[0].duration - 0.5) < 1e-9)
        #expect(before.clips[0].sourceStart == 1)
    }

    @Test func trimKeepBeforeSpeedCurve() throws {
        var (project, id) = clipProject()
        project.clips[0].speedCurve = .montage
        let original = project.clips[0]
        let local = original.duration * 0.25
        let cut = original.sourceOffset(atLocal: local)
        var after = project
        let ok6543 = after.trim(.clip(id), keep: .before, at: local)
        #expect(ok6543)
        #expect(after.clips[0].speedCurve == nil)
        #expect(abs(after.clips[0].sourceDuration - cut) < 1e-9)
        #expect(abs(after.clips[0].duration - local) < 1e-9)
        var tail = project
        let ok6101 = tail.trim(.clip(id), keep: .after, at: local)
        #expect(ok6101)
        #expect(abs(tail.clips[0].sourceStart - (original.sourceStart + cut)) < 1e-9)
        #expect(abs(tail.clips[0].sourceDuration - (original.sourceDuration - cut)) < 1e-9)
        #expect(abs(tail.clips[0].duration - (original.duration - local)) < 1e-9)
    }

    @Test func trimMainTrackClosesTheGap() {
        var project = Project(name: "t")
        let a = Clip(media: video(duration: 5), sourceDuration: 3)
        let b = Clip(media: video(duration: 5), sourceDuration: 2)
        project.clips = [a, b]
        let ok6319 = project.trim(.clip(a.id), keep: .after, at: 1)
        #expect(ok6319)
        #expect(Timeline.starts(of: project.clips) == [0, 2])
        #expect(Timeline.mainDuration(of: project.clips) == 4)
    }

    @Test func trimPhoto() {
        var project = Project(name: "t")
        let still = Clip(media: photo(), sourceDuration: 4)
        project.clips = [still]
        let ok5035 = project.trim(.clip(still.id), keep: .after, at: 1)
        #expect(ok5035)
        #expect(project.clips[0].sourceStart == 0)
        #expect(abs(project.clips[0].duration - 3) < 1e-9)
        let ok6328 = project.trim(.clip(still.id), keep: .before, at: 1)
        #expect(ok6328)
        #expect(abs(project.clips[0].duration - 1) < 1e-9)
        #expect(project.clips[0].sourceStart == 0)
    }

    @Test func trimOverlayKeepAfterShiftsKeyframes() throws {
        var project = Project(name: "t")
        var clip = Clip(media: video(duration: 10), sourceDuration: 4)
        clip.keyframes = [
            Keyframe(time: 0.5, transform: Transform(x: 0), opacity: 1),
            Keyframe(time: 1.5, transform: Transform(x: 1), opacity: 0.5),
            Keyframe(time: 3, transform: Transform(x: 2), opacity: 0),
        ]
        project.addOverlay(.clip(clip), at: 2)
        let id = clip.id
        var after = project
        let ok8446 = after.trim(.overlay(id), keep: .after, at: 3)
        #expect(ok8446) // 1 s into the item
        let item = try #require(after.overlays.first)
        #expect(abs(item.start - 3) < 1e-9)
        #expect(abs(item.duration - 3) < 1e-9)
        let frames = try #require(item.clip?.keyframes)
        // A keyframe at 0 holds the look at the cut (halfway between x=0 and x=1 eased: 0.5), then the later two, shifted.
        #expect(frames.count == 3)
        #expect(frames[0].time == 0)
        #expect(abs(frames[0].transform.x - 0.5) < 1e-6)
        #expect(abs(frames[1].time - 0.5) < 1e-9)
        #expect(abs(frames[2].time - 2) < 1e-9)
        // Keeping the head drops the later keyframes.
        var before = project
        let ok1683 = before.trim(.overlay(id), keep: .before, at: 3)
        #expect(ok1683)
        #expect(before.overlays[0].start == 2)
        #expect(abs(before.overlays[0].duration - 1) < 1e-9)
        #expect(before.overlays[0].clip?.keyframes.count == 1)
        // Texts too.
        var text = Project(name: "t")
        let item2 = OverlayItem(start: 1, content: .text(TextItem(text: "t", duration: 3)))
        text.overlays = [item2]
        let ok3946 = text.trim(.overlay(item2.id), keep: .after, at: 2)
        #expect(ok3946)
        #expect(text.overlays[0].start == 2)
        #expect(abs(text.overlays[0].duration - 2) < 1e-9)
    }

    @Test func trimAudio() {
        var project = Project(name: "t")
        var item = AudioItem(media: video(duration: 10), role: .music, start: 2, sourceStart: 1, sourceDuration: 6)
        item.speed = 2 // 3 s on the timeline
        project.audio = [item]
        var after = project
        let ok7032 = after.trim(.audio(item.id), keep: .after, at: 3)
        #expect(ok7032) // 1 s in
        #expect(after.audio[0].start == 3)
        #expect(abs(after.audio[0].sourceStart - 3) < 1e-9)
        #expect(abs(after.audio[0].sourceDuration - 4) < 1e-9)
        #expect(abs(after.audio[0].end - 5) < 1e-9)
        var before = project
        let ok5643 = before.trim(.audio(item.id), keep: .before, at: 3)
        #expect(ok5643)
        #expect(before.audio[0].start == 2)
        #expect(abs(before.audio[0].duration - 1) < 1e-9)
    }

    @Test func trimOutsidePlayheadIsNoOp() {
        var (project, id) = clipProject()
        let original = project
        let ok3568 = project.trim(.clip(id), keep: .after, at: -1)
        #expect(!ok3568)
        let ok6580 = project.trim(.clip(id), keep: .before, at: 9)
        #expect(!ok6580)
        let ok6378 = project.trim(.clip(id), keep: .after, at: 0.02)
        #expect(!ok6378) // within 1/30 s of the start
        let ok9266 = project.trim(.clip(id), keep: .before, at: 3.98)
        #expect(!ok9266) // within 1/30 s of the end
        let ok9745 = project.trim(.transition(id), keep: .after, at: 1)
        #expect(!ok9745)
        #expect(project == original)
    }

    @MainActor
    @Test func trimToPlayheadIsOneUndoStepAndToastsOutside() {
        let (store, base) = makeStore()
        defer { try? FileManager.default.removeItem(at: base) }
        let (project, id) = clipProject()
        let model = EditorModel(project: project, store: store, permissions: FakePermissions())
        model.selection = .clip(id)
        model.trimToPlayhead(keep: .after) // playhead 0: on the edge, no-op
        #expect(model.project == project)
        #expect(model.toast == "Cursor fora do item.")
        #expect(!model.canUndo)
        model.close()
    }
}

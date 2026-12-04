import CoreGraphics
import Foundation
import Testing
@testable import OpenCut

@Suite("Text templates and karaoke")
struct TextTemplateTests {
    private func caption() -> TextItem {
        var item = TextItem(text: "Olá pessoal. Hoje", duration: 3)
        item.words = [TimedWord(text: "Olá", start: 0, end: 0.3), TimedWord(text: "pessoal.", start: 0.5, end: 1),
                      TimedWord(text: "Hoje", start: 1.5, end: 2)]
        item.karaoke = .yellow
        return item
    }

    @Test func highlightGrowsWithTheSpokenWords() {
        let item = caption()
        #expect(Karaoke.highlightedCharacters(item, at: -0.1) == 0)
        #expect(Karaoke.highlightedCharacters(item, at: 0) == 3)
        #expect(Karaoke.highlightedCharacters(item, at: 0.4) == 3)
        #expect(Karaoke.highlightedCharacters(item, at: 0.5) == 12)
        #expect(Karaoke.highlightedCharacters(item, at: 2.9) == 17)
    }

    @Test func highlightIsOffWithoutKaraokeOrAfterTheTextWasEdited() {
        var item = caption()
        item.text = "Outro texto"
        #expect(Karaoke.highlightedCharacters(item, at: 1) == 0)
        item = caption()
        item.karaoke = nil
        #expect(Karaoke.highlightedCharacters(item, at: 1) == 0)
        #expect(Karaoke.highlightedCharacters(TextItem(text: "x"), at: 1) == 0)
    }

    @Test func captionLinesKeepTheirWordsWithRelativeTimes() {
        let heard = [HeardWord(text: "Olá", start: 10, duration: 0.3), HeardWord(text: "você", start: 10.4, duration: 0.4)]
        let lines = Captioner.lines(from: heard)
        #expect(lines.count == 1)
        #expect(lines[0].words == heard)
        let timed = Karaoke.timedWords(lines[0].words, lineStart: lines[0].start, lineEnd: lines[0].end)
        #expect(timed.map(\.text) == ["Olá", "você"])
        #expect(abs(timed[1].start - 0.4) < 1e-9)
        #expect(timed[1].end <= max(0.1, lines[0].end - lines[0].start))
    }

    @Test func oldTextItemsStillDecode() throws {
        let json = #"{"text":"a","style":{"fontName":"X","size":0.05,"color":{"r":1,"g":1,"b":1,"a":1},"strokeWidth":0.1,"shadow":false,"alignment":"center","letterSpacing":0},"isSticker":false,"isCaption":true,"duration":2,"transform":{"x":0,"y":0,"scale":1,"rotation":0},"opacity":1,"animationIn":{"kind":"none","duration":0.5},"animationOut":{"kind":"none","duration":0.5},"keyframes":[]}"#
        let item = try JSONDecoder().decode(TextItem.self, from: Data(json.utf8))
        #expect(item.words == nil)
        #expect(item.karaoke == nil)
    }

    @Test func karaokeFieldsSurviveEncoding() throws {
        let item = caption()
        let data = try JSONEncoder().encode(item)
        let back = try JSONDecoder().decode(TextItem.self, from: data)
        #expect(back == item)
    }

    @Test func templateKeepsTheTextAndReplacesStyleAndAnimations() throws {
        var item = TextItem(text: "Meu texto", style: TextStyle(size: 0.03), duration: 2)
        let template = try #require(TextTemplate.builtIn.first { $0.id == "builtin.impact" })
        template.apply(to: &item)
        #expect(item.text == "Meu texto")
        #expect(item.duration == 2)
        #expect(item.style == template.style)
        #expect(item.animationIn.kind == .zoomIn)
    }

    @Test func builtInTemplatesHaveUniqueIDs() {
        let ids = TextTemplate.builtIn.map(\.id)
        #expect(Set(ids).count == ids.count)
        #expect(TextTemplate.builtIn.allSatisfy { $0.isBuiltIn })
    }

    @Test func savedTemplatesRoundTripAndTolerateGarbage() throws {
        var item = TextItem(text: "x", style: TextStyle(color: .cyan, glowColor: .pink))
        item.animationIn = ItemAnimation(kind: .bounce, duration: 0.8)
        let template = TextTemplate.capturing(item, name: "Meu")
        #expect(!template.isBuiltIn)
        let data = try TextTemplateFile.encode([template])
        let back = TextTemplateFile.decode(data)
        #expect(back == [template])
        #expect(TextTemplateFile.decode(Data("nope".utf8)).isEmpty)
    }

    @Test func highlightChangesTheRenderedPixels() throws {
        var item = TextItem(text: "ab cd", style: TextStyle(color: .white), duration: 2)
        item.karaoke = .red
        let plain = try #require(TextRasterizer.image(for: item, canvasHeight: 400, revealedCharacters: 5))
        let lit = try #require(TextRasterizer.image(for: item, canvasHeight: 400, revealedCharacters: 5, highlightedCharacters: 2))
        #expect(plain.width == lit.width)
        #expect(pixels(plain) != pixels(lit))
    }

    private func pixels(_ image: CGImage) -> Data {
        image.dataProvider?.data as Data? ?? Data()
    }

    @Test func rendererCacheKeysSeparateHighlightStates() throws {
        var item = TextItem(text: "ab cd", style: TextStyle(color: .white), duration: 2)
        item.karaoke = .red
        let caches = RenderCaches()
        let a = caches.text(item, canvasHeight: 300, reveal: 1, highlighted: 0)
        let b = caches.text(item, canvasHeight: 300, reveal: 1, highlighted: 2)
        let again = caches.text(item, canvasHeight: 300, reveal: 1, highlighted: 2)
        #expect(a != nil && b != nil)
        #expect(b == again)
        #expect(a != b)
    }
}

@Suite("Subject tracking")
struct TrackingTests {
    private func box(_ time: Double, _ x: Double, _ y: Double) -> TrackedBox {
        TrackedBox(time: time, rect: CGRect(x: x - 0.05, y: y - 0.05, width: 0.1, height: 0.1))
    }

    @Test func centredSubjectNeedsNoOffset() {
        let keys = Tracking.keyframes(from: [box(0, 0.5, 0.5), box(1, 0.5, 0.5)], zoom: 2)
        #expect(keys.count == 2)
        #expect(keys.allSatisfy { abs($0.transform.x) < 1e-9 && abs($0.transform.y) < 1e-9 && $0.transform.scale == 2 })
    }

    @Test func pictureMovesAgainstTheSubject() {
        let keys = Tracking.keyframes(from: [box(0, 0.6, 0.4), box(1, 0.6, 0.4)], zoom: 2, smoothing: 0)
        // Subject right of and above the centre: move the picture left and down.
        #expect(keys[0].transform.x < 0)
        #expect(keys[0].transform.y > 0)
        #expect(abs(keys[0].transform.x - (-0.2)) < 1e-9)
        #expect(abs(keys[0].transform.y - 0.2) < 1e-9)
    }

    @Test func offsetNeverLeavesAnEmptyEdge() {
        let keys = Tracking.keyframes(from: [box(0, 0.95, 0.95), box(1, 0.95, 0.95)], zoom: 1.5, smoothing: 0)
        #expect(keys.allSatisfy { abs($0.transform.x) <= 0.25 + 1e-9 && abs($0.transform.y) <= 0.25 + 1e-9 })
        // No zoom: nothing to move.
        let flat = Tracking.keyframes(from: [box(0, 0.9, 0.9)], zoom: 1)
        #expect(flat[0].transform.x == 0 && flat[0].transform.y == 0)
    }

    @Test func smoothingSlowsTheFollow() {
        let boxes = [box(0, 0.2, 0.5), box(0.2, 0.8, 0.5)]
        let raw = Tracking.keyframes(from: boxes, zoom: 3, smoothing: 0)
        let smooth = Tracking.keyframes(from: boxes, zoom: 3, smoothing: 0.8)
        #expect(abs(smooth[1].transform.x) < abs(raw[1].transform.x))
    }

    @Test func closeSamplesAreThinnedButTheLastIsKept() {
        let boxes = (0 ... 20).map { box(Double($0) * 0.02, 0.5, 0.5) }
        let keys = Tracking.keyframes(from: boxes, zoom: 2, minimumInterval: 0.1)
        #expect(keys.count < boxes.count)
        #expect(abs(keys.last!.time - 0.4) < 1e-9)
        #expect(zip(keys, keys.dropFirst()).allSatisfy { $1.time > $0.time })
    }

    @Test func emptyInputGivesNoKeyframes() {
        #expect(Tracking.keyframes(from: []).isEmpty)
    }

    @Test func fitAndFillForAWideClipOnAPortraitCanvas() {
        let fit = Tracking.fit(pictureAspect: 16.0 / 9, canvasAspect: 9.0 / 16)
        #expect(fit.width == 1)
        #expect(abs(fit.height - (9.0 / 16) / (16.0 / 9)) < 1e-9)
        let zoom = Tracking.fillZoom(fitWidth: fit.width, fitHeight: fit.height)
        #expect(abs(zoom - (16.0 / 9) / (9.0 / 16)) < 1e-9)
        // After the fill zoom the subject can move across the whole width of the source picture.
        let keys = Tracking.keyframes(from: [box(0, 0.1, 0.5)], fitWidth: fit.width, fitHeight: fit.height, zoom: zoom, smoothing: 0)
        #expect(keys[0].transform.x > 0)
        #expect(Tracking.fit(pictureAspect: 0, canvasAspect: 1).width == 1)
    }
}

@Suite("Project templates")
@MainActor
struct ProjectTemplateTests {
    private func store() throws -> ProjectStore {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tpl-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return ProjectStore(documents: folder)
    }

    @Test func copyHasNewIdentityAndKeepsContent() {
        var project = Project(name: "A")
        project.overlays = [OverlayItem(start: 1, content: .text(TextItem(text: "t")))]
        project.markers = [1, 2]
        let copy = project.copy(named: "B")
        #expect(copy.id != project.id)
        #expect(copy.name == "B")
        #expect(copy.overlays == project.overlays)
        #expect(copy.markers == [1, 2])
    }

    @Test func saveAsTemplateThenStartANewProject() throws {
        let store = try store()
        var project = try store.create()
        project.overlays = [OverlayItem(start: 0, content: .text(TextItem(text: "Título")))]
        try Data("m".utf8).write(to: store.mediaURL(project: project.id, fileName: "a.bin"))
        try store.save(project)
        let summary = try store.saveAsTemplate(project.id)
        #expect(store.templates.map(\.id) == [summary.id])
        #expect(summary.id != project.id)

        let fresh = try store.createFromTemplate(summary.id)
        #expect(fresh.id != project.id && fresh.id != summary.id)
        #expect(fresh.overlays == project.overlays)
        #expect(FileManager.default.fileExists(atPath: store.mediaURL(project: fresh.id, fileName: "a.bin").path))
        #expect(store.summaries.contains { $0.id == fresh.id })

        // Editing the new project leaves the template and the original alone.
        var edited = fresh
        edited.overlays = []
        try store.save(edited)
        let again = try store.createFromTemplate(summary.id)
        #expect(again.overlays == project.overlays)
        let original = try store.load(project.id)
        #expect(original.overlays == project.overlays)

        store.deleteTemplate(summary.id)
        #expect(store.templates.isEmpty)
        store.reloadTemplates()
        #expect(store.templates.isEmpty)
    }

    @Test func templatesSurviveARestart() throws {
        let store = try store()
        let project = try store.create()
        _ = try store.saveAsTemplate(project.id)
        let reopened = ProjectStore(documents: store.documents)
        #expect(reopened.templates.count == 1)
    }

    @Test func textTemplatesArePersisted() throws {
        let store = try store()
        let template = TextTemplate.capturing(TextItem(text: "x", style: TextStyle(color: .red)), name: "Vermelho")
        store.addTextTemplate(template)
        #expect(ProjectStore(documents: store.documents).textTemplates == [template])
        store.deleteTextTemplate(template.id)
        #expect(ProjectStore(documents: store.documents).textTemplates.isEmpty)
    }
}

import Foundation
import Testing
@testable import OpenCut

private func video(duration: Double = 4) -> MediaRef {
    MediaRef(fileName: "a.mov", kind: .video, width: 1920, height: 1080, duration: duration, hasAudio: true)
}

@Suite("Ripple delete, gaps, SRT and easing")
struct PipelineBTests {
    private func sample() -> Project {
        var p = Project(name: "t")
        p.clips = [Clip(media: video(), sourceDuration: 2), Clip(media: video(), sourceDuration: 3), Clip(media: video(), sourceDuration: 2)]
        return p
    }

    @Test func rippleDeleteShiftsLaterItemsAndMarkers() {
        var p = sample()
        let id = p.clips[1].id
        p.addOverlay(.text(TextItem(text: "before")), at: 1)
        p.addOverlay(.text(TextItem(text: "inside")), at: 3)
        p.addOverlay(.text(TextItem(text: "after")), at: 6)
        p.addAudio(video(), role: .music, at: 5.5)
        p.markers = [1, 3, 6]
        p.rippleDeleteClip(id)
        #expect(p.clips.count == 2)
        #expect(p.overlays.map(\.start) == [1, 3, 3])
        #expect(p.audio[0].start == 2.5)
        #expect(p.markers == [1, 3])
    }

    @Test func plainDeleteLeavesOthersAlone() {
        var p = sample()
        p.addOverlay(.text(TextItem(text: "after")), at: 6)
        p.delete(.clip(p.clips[1].id))
        #expect(p.overlays[0].start == 6)
    }

    @Test func rippleDeleteWithTransitionUsesNewStarts() {
        var p = sample()
        p.clips[0].transitionOut = ClipTransition(kind: .dissolve, duration: 1)
        p.addOverlay(.text(TextItem(text: "x")), at: 6)
        p.rippleDeleteClip(p.clips[1].id)
        #expect(Timeline.starts(of: p.clips)[1] == 1)
        #expect(p.overlays[0].start == 3)
    }

    @Test func rippleDeleteLastClip() {
        var p = sample()
        p.rippleDeleteClip(p.clips[2].id)
        #expect(p.clips.count == 2)
    }

    @Test func gapIsTrimmableAndNotMedia() {
        var p = sample()
        let id = p.insertGap(duration: 1.5, at: 0)
        #expect(p.clips[0].id == id)
        #expect(p.clips[0].isGapClip)
        #expect(p.clips[0].duration == 1.5)
        p.trimClip(id, sourceStart: 0, sourceDuration: 4)
        #expect(p.clips[0].duration == 4)
        #expect(Timeline.starts(of: p.clips)[1] == 4)
        #expect(p.splitClip(at: 1) != nil)
    }

    @Test func gapCodableRoundTripAndOldProjects() throws {
        var p = sample()
        p.insertGap(duration: 1, at: 100)
        let data = try JSONEncoder().encode(p)
        let back = try JSONDecoder().decode(Project.self, from: data)
        #expect(back.clips.last?.isGapClip == true)
        #expect(back.clips.first?.isGap == nil)
        var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var clips = try #require(json["clips"] as? [[String: Any]])
        for index in clips.indices { clips[index].removeValue(forKey: "isGap") }
        json["clips"] = clips
        let old = try JSONSerialization.data(withJSONObject: json)
        #expect(try JSONDecoder().decode(Project.self, from: old).clips.count == 4)
    }

    @Test func srtRoundTrip() {
        let cues = [SRT.Cue(start: 0.5, end: 2.25, text: "Olá"), SRT.Cue(start: 3661.5, end: 3663, text: "Dois\nlinhas")]
        let text = SRT.format(cues)
        #expect(text.hasPrefix("1\n00:00:00,500 --> 00:00:02,250\nOlá\n\n2\n01:01:01,500"))
        #expect(SRT.parse(text) == cues)
    }

    @Test func srtParsesMessyInput() {
        let text = "\u{FEFF}1\r\n00:00:01.000 --> 00:00:02,000 X1:0\r\nHi\r\n\r\n00:00:03,000 --> 00:00:04,000\r\nNo index\r\n\r\n3\r\n00:00:05,000 --> 00:00:04,000\r\nbad\r\n"
        let cues = SRT.parse(text)
        #expect(cues.map(\.text) == ["Hi", "No index"])
        #expect(cues[0].start == 1)
    }

    @Test func captionsExportAndImport() {
        var p = Project(name: "c")
        p.clips = [Clip(media: video(duration: 10), sourceDuration: 10)]
        p.addOverlay(.text(TextItem(text: "not a caption")), at: 0)
        #expect(p.captionCues.isEmpty)
        #expect(p.importCaptions([SRT.Cue(start: 1, end: 2, text: "a"), SRT.Cue(start: 3, end: 4, text: "b")]) == 2)
        #expect(p.captionCues.map(\.text) == ["a", "b"])
        #expect(p.overlays.count == 3)
        #expect(p.importCaptions([]) == 0)
    }

    @Test func easingShapesInterpolation() {
        var clip = Clip(media: video(), sourceDuration: 4)
        var a = Keyframe(time: 0, transform: Transform(x: 0), opacity: 1)
        let b = Keyframe(time: 2, transform: Transform(x: 1), opacity: 1)
        clip.keyframes = [a, b]
        let smooth = Motion.keyframed(clip, at: 0.5).transform.x
        a.easing = .linear
        clip.keyframes = [a, b]
        #expect(abs(Motion.keyframed(clip, at: 0.5).transform.x - 0.25) < 1e-9)
        #expect(smooth < 0.25)
        a.easing = .hold
        clip.keyframes = [a, b]
        #expect(Motion.keyframed(clip, at: 1.9).transform.x == 0)
        #expect(Motion.keyframed(clip, at: 2).transform.x == 1)
        a.easing = .easeIn
        clip.keyframes = [a, b]
        #expect(Motion.keyframed(clip, at: 1).transform.x < 0.2)
    }

    @Test func setEasingKeepsThroughUpsertAndDecodesOld() throws {
        var p = sample()
        let id = p.clips[0].id
        p.updateClip(id) { $0.keyframes = Project.upsertKeyframe([], at: 0.5, transform: Transform(), opacity: 1) }
        p.setKeyframeEasing(id, at: 0.5, to: .hold)
        #expect(p.clips[0].keyframes[0].easing == .hold)
        p.clips[0].keyframes = Project.upsertKeyframe(p.clips[0].keyframes, at: 0.5, transform: Transform(x: 1), opacity: 1)
        #expect(p.clips[0].keyframes[0].easing == .hold)
        p.setKeyframeEasing(id, at: 0.5, to: .easeInOut)
        #expect(p.clips[0].keyframes[0].easing == nil)
        let old = #"{"id":"6E1B2E46-0000-0000-0000-000000000001","time":1,"transform":{"x":0,"y":0,"scale":1,"rotation":0},"opacity":1}"#
        let key = try JSONDecoder().decode(Keyframe.self, from: Data(old.utf8))
        #expect(key.effectiveEasing == .easeInOut)
    }
}

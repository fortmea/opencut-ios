import SwiftUI

/// Images and waveforms for timeline blocks, kept while the app runs.
@MainActor
final class TimelineMediaCache {
    static let shared = TimelineMediaCache()
    var frames: [String: [SendableImage]] = [:]
    var waveforms: [String: [Float]] = [:]

    /// Keeps a finished result; a cancelled task's partial or empty result is dropped so the
    /// block is generated again the next time it is shown. Returns whether it was stored.
    @discardableResult
    func storeFrames(_ result: [SendableImage], for key: String, cancelled: Bool) -> Bool {
        guard !cancelled, !result.isEmpty else { return false }
        frames[key] = result
        return true
    }

    @discardableResult
    func storeWaveform(_ result: [Float], for key: String, cancelled: Bool) -> Bool {
        guard !cancelled, !result.isEmpty else { return false }
        waveforms[key] = result
        return true
    }
}

/// The multi-track timeline. The playhead stays in the middle; scrolling moves the time.
struct EditorTimeline: View {
    let model: EditorModel
    let onAddMedia: () -> Void

    @State private var position = ScrollPosition(x: 0)
    @State private var userScrolling = false
    @State private var zoomBase: Double?

    static let mainHeight: CGFloat = 58
    static let laneHeight: CGFloat = 30
    static let audioHeight: CGFloat = 34
    static let rowSpacing: CGFloat = 5
    /// How far a trim handle sticks out of its block.
    static let handleOverhang: CGFloat = 14

    private var pps: Double { model.pixelsPerSecond }

    var body: some View {
        GeometryReader { geometry in
            let half = geometry.size.width / 2
            let contentWidth = max(1, model.duration * pps)
            ScrollView(.horizontal, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 6) {
                    TimeRuler(duration: model.duration, pps: pps, markers: model.project.sortedMarkers)
                        .frame(width: contentWidth, height: 18)
                    ScrollView(.vertical, showsIndicators: false) {
                        tracks(contentWidth: contentWidth)
                            .overlay(alignment: .topLeading) {
                                if let guide = model.snapGuide {
                                    Rectangle()
                                        .fill(Theme.accent)
                                        .frame(width: 1.5)
                                        .offset(x: guide * pps - 0.75)
                                        .allowsHitTesting(false)
                                        .accessibilityIdentifier("snap-guide")
                                }
                            }
                            .padding(.leading, Self.handleOverhang)
                            .padding(.bottom, 10)
                    }
                    // Room after the end for the "+" button of the main track, and before the start for the
                    // leading trim handle of a block at time 0 (it sits outside the block).
                    .frame(width: contentWidth + 70 + Self.handleOverhang, alignment: .leading)
                    .offset(x: -Self.handleOverhang)
                }
                .padding(.leading, half)
                .frame(width: contentWidth + 2 * half, alignment: .leading)
                .background(
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { model.selection = nil }
                )
            }
            .scrollPosition($position)
            .sensoryFeedback(.alignment, trigger: model.snapGuide) { _, new in new != nil }
            .accessibilityIdentifier("timeline")
            .accessibilityValue(String(format: "time=%.3f;zoom=%.2f;clips=%d;overlays=%d;audio=%d;duration=%.3f;markers=%d", model.time, model.pixelsPerSecond,
                                       model.project.clips.count, model.project.overlays.count, model.project.audio.count, model.duration,
                                       model.project.sortedMarkers.count))
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.x
            } action: { _, offset in
                if userScrolling { model.seek(Double(offset) / pps) }
            }
            .onScrollPhaseChange { _, phase in
                let scrolling = phase == .interacting || phase == .decelerating
                if scrolling, !userScrolling { model.preview.pause() }
                userScrolling = scrolling
            }
            .onChange(of: model.preview.currentTime) { _, time in
                if !userScrolling { position.scrollTo(x: time * pps) }
            }
            .onChange(of: model.pixelsPerSecond) { _, value in
                position.scrollTo(x: model.time * value)
            }
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(Color.white)
                    .frame(width: 2)
                    .overlay(alignment: .top) {
                        Circle().fill(Color.white).frame(width: 9, height: 9).offset(y: -2)
                    }
                    .allowsHitTesting(false)
            }
            .simultaneousGesture(
                MagnifyGesture()
                    .onChanged { value in
                        if zoomBase == nil { zoomBase = model.pixelsPerSecond }
                        model.pixelsPerSecond = Motion.clamp((zoomBase ?? 60) * value.magnification, 8, 600)
                    }
                    .onEnded { _ in zoomBase = nil }
            )
            .onAppear { position.scrollTo(x: model.time * pps) }
        }
        .background(Theme.panel)
    }

    // MARK: Rows

    @ViewBuilder
    private func tracks(contentWidth: CGFloat) -> some View {
        let rows = model.project.overlayRows()
        let audioLanes = Timeline.audioLanes(model.project.audio)
        let audioLaneCount = (audioLanes.values.max() ?? -1) + 1

        VStack(alignment: .leading, spacing: Self.rowSpacing) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                let height = row.contains { $0.clip != nil } ? Self.laneHeight + 8 : Self.laneHeight
                laneRow(height: height) {
                    ForEach(row) { item in
                        OverlayBlock(model: model, item: item, pps: pps, height: height)
                    }
                }
            }
            mainTrack(contentWidth: contentWidth)
            ForEach(0 ..< audioLaneCount, id: \.self) { lane in
                laneRow(height: Self.audioHeight) {
                    ForEach(model.project.audio.filter { audioLanes[$0.id] == lane }) { item in
                        AudioBlock(model: model, item: item, pps: pps, height: Self.audioHeight)
                    }
                }
            }
            if audioLaneCount == 0, !model.project.clips.isEmpty {
                Text("Toque em Áudio para adicionar música ou narração")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(height: Self.audioHeight)
            }
        }
    }

    private func laneRow<Content: View>(height: CGFloat, @ViewBuilder content: () -> Content) -> some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            content()
        }
        .frame(height: height)
    }

    private func mainTrack(contentWidth: CGFloat) -> some View {
        let clips = model.project.clips
        let starts = Timeline.starts(of: clips)
        let end = Timeline.mainDuration(of: clips)
        return ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(Array(clips.enumerated()), id: \.element.id) { index, clip in
                ClipBlock(model: model, clip: clip, index: index, start: starts[index], pps: pps, height: Self.mainHeight)
            }
            ForEach(Array(clips.indices.dropLast()), id: \.self) { index in
                TransitionMarker(model: model, clip: clips[index], index: index)
                    .offset(x: starts[index + 1] * pps + Timeline.transitionDuration(after: index, in: clips) * pps / 2 - 22,
                            y: Self.mainHeight / 2 - 22)
            }
            Button(action: onAddMedia) {
                Image(systemName: "plus")
                    .font(.headline)
                    .frame(width: 40, height: Self.mainHeight)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.white))
                    .foregroundStyle(.black)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("add-media")
            .offset(x: end * pps + 10)
        }
        .frame(width: contentWidth + 60, height: Self.mainHeight, alignment: .leading)
    }
}

// MARK: - Ruler

private struct TimeRuler: View {
    let duration: Double
    let pps: Double
    var markers: [Double] = []

    var body: some View {
        Canvas { context, size in
            for marker in markers {
                let x = marker * pps
                var flag = Path()
                flag.move(to: CGPoint(x: x, y: 0))
                flag.addLine(to: CGPoint(x: x + 8, y: 4))
                flag.addLine(to: CGPoint(x: x, y: 8))
                flag.closeSubpath()
                context.fill(flag, with: .color(Theme.accent))
                var pole = Path()
                pole.move(to: CGPoint(x: x, y: 0))
                pole.addLine(to: CGPoint(x: x, y: 18))
                context.stroke(pole, with: .color(Theme.accent), lineWidth: 1.5)
            }
            let steps: [Double] = [0.5, 1, 2, 5, 10, 15, 30, 60, 120]
            let major = steps.first { $0 * pps >= 70 } ?? 120
            let minor = major / 5
            var t = 0.0
            while t <= duration + major {
                let x = t * pps
                guard x <= size.width + 1 else { break }
                let isMajor = abs((t / major).rounded() - t / major) < 0.001
                var path = Path()
                path.move(to: CGPoint(x: x, y: isMajor ? 10 : 14))
                path.addLine(to: CGPoint(x: x, y: 18))
                context.stroke(path, with: .color(.white.opacity(isMajor ? 0.5 : 0.25)), lineWidth: 1)
                if isMajor {
                    context.draw(Text(timecode(t, fraction: false)).font(.system(size: 9).monospacedDigit()).foregroundStyle(.secondary),
                                 at: CGPoint(x: x + 2, y: 4), anchor: .leading)
                }
                t += minor
            }
        }
    }
}

// MARK: - Main clips

private struct ClipBlock: View {
    let model: EditorModel
    let clip: Clip
    let index: Int
    let start: Double
    let pps: Double
    let height: CGFloat
    @State private var moveOffset: CGFloat = 0
    @State private var moving = false

    private var isSelected: Bool { model.isSelected(.clip(clip.id)) }

    var body: some View {
        let width = max(4, clip.duration * pps)
        ZStack(alignment: .topLeading) {
            if clip.isGapClip {
                Theme.mainClip.opacity(0.35)
                    .frame(width: width, height: height)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay { Image(systemName: "rectangle.dashed").foregroundStyle(.white.opacity(0.6)) }
            } else {
                ThumbnailStrip(model: model, media: clip.media, sourceStart: clip.sourceStart, sourceDuration: clip.sourceDuration,
                               width: width, height: height)
                .frame(width: width, height: height)
                .clipShape(RoundedRectangle(cornerRadius: 6))
            }
            badges
                .padding(4)
            keyframeMarks(width: width)
        }
        .frame(width: width, height: height, alignment: .leading)
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .stroke(isSelected ? Color.white : Color.black.opacity(0.6), lineWidth: isSelected ? 2 : 1)
        }
        .overlay {
            if isSelected {
                TrimHandles(width: width, height: height) { edge, delta, phase in
                    trim(edge: edge, delta: delta, phase: phase)
                }
            }
        }
        .scaleEffect(moving ? 1.04 : 1)
        .shadow(color: .black.opacity(moving ? 0.6 : 0), radius: 8)
        .zIndex(moving ? 10 : (isSelected ? 5 : 0))
        .offset(x: start * pps + moveOffset)
        .onTapGesture { model.select(.clip(clip.id)) }
        .gesture(reorder)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("clip-\(index)")
        .accessibilityValue(String(format: "start=%.3f;dur=%.3f;speed=%.2f;sel=%d;src=%.3f;", start, clip.duration, clip.speed, isSelected ? 1 : 0, clip.sourceStart) + clip.accessibilitySummary)
    }

    private var badges: some View {
        HStack(spacing: 4) {
            if clip.speed != 1 {
                badge(String(format: "%.2gx", clip.speed), symbol: "speedometer")
            }
            if clip.muted || clip.volume == 0 {
                badge(nil, symbol: "speaker.slash.fill")
            }
            if clip.filter != nil || !clip.effects.isEmpty {
                badge(nil, symbol: "wand.and.stars")
            }
            if clip.isPhoto {
                badge(nil, symbol: "photo")
            }
        }
    }

    private func badge(_ text: String?, symbol: String) -> some View {
        HStack(spacing: 2) {
            Image(systemName: symbol)
            if let text { Text(text) }
        }
        .font(.system(size: 9, weight: .bold))
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(Capsule().fill(.black.opacity(0.65)))
    }

    private func keyframeMarks(width: CGFloat) -> some View {
        ZStack(alignment: .leading) {
            ForEach(clip.keyframes) { keyframe in
                Image(systemName: "diamond.fill")
                    .font(.system(size: 8))
                    .foregroundStyle(Theme.accent)
                    .offset(x: keyframe.time * pps - 4, y: height - 12)
            }
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .allowsHitTesting(false)
    }

    private var reorder: some Gesture {
        LongPressGesture(minimumDuration: 0.35)
            .sequenced(before: DragGesture(minimumDistance: 0))
            .onChanged { value in
                if case .second(true, let drag) = value {
                    if !moving {
                        moving = true
                        model.selection = .clip(clip.id)
                    }
                    moveOffset = drag?.translation.width ?? 0
                }
            }
            .onEnded { _ in
                let centre = start * pps + moveOffset + clip.duration * pps / 2
                let starts = Timeline.starts(of: model.project.clips)
                var target = index
                for (other, otherStart) in starts.enumerated() where other != index {
                    let otherCentre = (otherStart + model.project.clips[other].duration / 2) * pps
                    if other < index, centre < otherCentre { target = min(target, other) }
                    if other > index, centre > otherCentre { target = max(target, other) }
                }
                moving = false
                moveOffset = 0
                if target != index { model.moveSelected(by: target - index) }
            }
    }

    private func trim(edge: TrimHandles.Edge, delta: CGFloat, phase: TrimHandles.Phase) {
        switch phase {
        case .began:
            model.preview.pause()
            model.beginInteraction()
            TrimHandles.origin = clip
        case .changed:
            let seconds = Double(delta) / pps
            let original = TrimHandles.origin ?? clip
            let id = clip.id
            model.edit { project in
                switch edge {
                case .leading:
                    if original.isPhoto {
                        project.trimClip(id, sourceStart: 0, sourceDuration: original.sourceDuration - seconds * original.speed)
                    } else {
                        project.trimClip(id, sourceStart: original.sourceStart + seconds * original.speed,
                                         sourceDuration: original.sourceDuration - seconds * original.speed)
                    }
                case .trailing:
                    project.trimClip(id, sourceStart: original.sourceStart, sourceDuration: original.sourceDuration + seconds * original.speed)
                }
            }
        case .ended:
            model.endInteraction()
        }
    }
}

/// Drag handles on both ends of a selected block.
struct TrimHandles: View {
    enum Edge { case leading, trailing }
    enum Phase { case began, changed, ended }

    /// The clip as it was when the current trim began (one trim at a time).
    @MainActor static var origin: Clip?

    let width: CGFloat
    let height: CGFloat
    let onTrim: (Edge, CGFloat, Phase) -> Void

    var body: some View {
        HStack(spacing: 0) {
            handle(.leading)
            Spacer(minLength: 0)
            handle(.trailing)
        }
        .frame(width: width + 28, height: height)
    }

    private func handle(_ edge: Edge) -> some View {
        TrimHandle(edge: edge, height: height, onTrim: onTrim)
    }
}

/// One drag handle. Its gesture state belongs to the view, so a drag that is cancelled or whose
/// handle is removed (selection changed) still reports `.ended` and cannot block the next trim.
private struct TrimHandle: View {
    let edge: TrimHandles.Edge
    let height: CGFloat
    let onTrim: (TrimHandles.Edge, CGFloat, TrimHandles.Phase) -> Void

    @State private var began = false
    @GestureState private var dragging = false

    var body: some View {
        // The accessibility frame (and hit area) is at least 44 x 44 pt; the visual stays 14 wide.
        Color.clear
            .frame(width: 44, height: max(height, 44))
            .overlay {
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.white)
                    .frame(width: 14, height: height)
                    .overlay(Capsule().fill(Color.black.opacity(0.5)).frame(width: 3, height: height * 0.4))
            }
            .contentShape(Rectangle())
            .accessibilityElement()
            .accessibilityLabel(edge == .leading ? "Ajustar início" : "Ajustar fim")
            .accessibilityIdentifier(edge == .leading ? "trim-leading" : "trim-trailing")
            .highPriorityGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .global)
                    .updating($dragging) { _, state, _ in state = true }
                    .onChanged { value in
                        if !began {
                            began = true
                            onTrim(edge, 0, .began)
                        }
                        onTrim(edge, value.translation.width, .changed)
                    }
                    .onEnded { _ in finish() }
            )
            // `dragging` resets by itself when the gesture is cancelled, where `onEnded` is skipped.
            .onChange(of: dragging) { _, now in if !now { finish() } }
            .onDisappear { finish() }
            .frame(width: 14, height: height) // layout size only; the element above overflows it
    }

    private func finish() {
        guard began else { return }
        began = false
        TrimHandles.origin = nil
        onTrim(edge, 0, .ended)
    }
}

private struct TransitionMarker: View {
    let model: EditorModel
    let clip: Clip
    let index: Int

    var body: some View {
        let isSelected = model.selection == .transition(clip.id)
        Button {
            model.selection = .transition(clip.id)
            model.panel = .transition
        } label: {
            Image(systemName: clip.transitionOut == nil ? "rectangle.split.2x1" : "rectangle.split.2x1.fill")
                .font(.system(size: 11, weight: .bold))
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: 6).fill(isSelected ? Theme.accent : Color.white))
                .foregroundStyle(isSelected ? .white : .black)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Transição")
        .accessibilityIdentifier("transition-\(index)")
    }
}

// MARK: - Overlays and audio

private struct OverlayBlock: View {
    let model: EditorModel
    let item: OverlayItem
    let pps: Double
    let height: CGFloat
    @State private var moveOffset: CGFloat = 0
    @State private var liftOffset: CGFloat = 0
    @State private var moving = false
    /// Snap candidates and the (snapped) start of the move in progress; captured when it begins.
    @State private var candidates: [Double] = []
    @State private var moveStart: Double?

    private var isSelected: Bool { model.isSelected(.overlay(item.id)) }

    private var color: Color {
        if let text = item.text {
            return text.isCaption ? Theme.caption : (text.isSticker ? Theme.sticker : Theme.text)
        }
        return Theme.overlayClip
    }

    var body: some View {
        let width = max(4, item.duration * pps)
        ZStack(alignment: .leading) {
            if let clip = item.clip {
                ThumbnailStrip(model: model, media: clip.media, sourceStart: clip.sourceStart, sourceDuration: clip.sourceDuration,
                               width: width, height: height)
            } else {
                RoundedRectangle(cornerRadius: 5).fill(color)
            }
            HStack(spacing: 4) {
                Image(systemName: item.text == nil ? "square.on.square" : (item.text?.isSticker == true ? "face.smiling" : "textformat"))
                Text(label).lineLimit(1)
            }
            .font(.system(size: 10, weight: .semibold))
            .padding(.horizontal, 6)
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .overlay {
            RoundedRectangle(cornerRadius: 5).stroke(isSelected ? Color.white : .clear, lineWidth: 2)
        }
        .overlay {
            if isSelected {
                TrimHandles(width: width, height: height) { edge, delta, phase in trim(edge, delta, phase) }
            }
        }
        .scaleEffect(moving ? 1.05 : 1)
        .zIndex(moving || isSelected ? 5 : 0)
        .offset(x: item.start * pps + moveOffset, y: liftOffset)
        .onTapGesture { model.select(.overlay(item.id)) }
        .gesture(move)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("overlay-\(model.project.overlayIndex(item.id) ?? -1)")
        .accessibilityValue(String(format: "start=%.3f;dur=%.3f;layer=%d;sel=%d;kind=%@", item.start, item.duration,
                                   model.project.overlayLayers()[item.id] ?? 0, isSelected ? 1 : 0, item.text == nil ? "clip" : "text") + ";" + (item.clip?.accessibilitySummary ?? item.text?.accessibilitySummary ?? ""))
    }

    private var label: String {
        if let text = item.text { return text.text.replacingOccurrences(of: "\n", with: " ") }
        return item.clip?.media.displayName ?? ""
    }

    private var move: some Gesture {
        LongPressGesture(minimumDuration: 0.3)
            .sequenced(before: DragGesture(minimumDistance: 0))
            .onChanged { value in
                if case .second(true, let drag) = value {
                    if !moving {
                        moving = true
                        model.selection = .overlay(item.id)
                        candidates = model.snapCandidates(excluding: item.id)
                    }
                    // Always from the raw translation, so the snapped value never feeds back into the drag.
                    let raw = max(0, item.start + Double(drag?.translation.width ?? 0) / pps)
                    let start = model.snappedStart(raw, duration: item.duration, to: candidates)
                    moveStart = start
                    moveOffset = CGFloat((start - item.start) * pps)
                    liftOffset = drag?.translation.height ?? 0
                }
            }
            .onEnded { _ in
                let newStart = max(0, moveStart ?? item.start)
                moveStart = nil
                model.snapGuide = nil
                // Dragging up or down by a row moves the item to the layer above or below.
                let pitch = Double(height + EditorTimeline.rowSpacing)
                let rows = Int((-Double(liftOffset) / pitch).rounded())
                moving = false
                moveOffset = 0
                liftOffset = 0
                let id = item.id
                model.edit { project in
                    project.updateOverlay(id) { $0.start = newStart }
                    if rows != 0 { project.moveOverlayLayer(id, by: rows) }
                }
            }
    }

    private func trim(_ edge: TrimHandles.Edge, _ delta: CGFloat, _ phase: TrimHandles.Phase) {
        switch phase {
        case .began:
            model.preview.pause()
            model.beginInteraction()
            OverlayOrigin.item = item
            OverlayOrigin.candidates = model.snapCandidates(excluding: item.id)
        case .changed:
            guard let original = OverlayOrigin.item else { return }
            // The dragged edge is pulled to a candidate; computed from the raw translation each time.
            let edgeTime = edge == .leading ? original.start : original.end
            let seconds = model.snapped(edgeTime + Double(delta) / pps, to: OverlayOrigin.candidates) - edgeTime
            let id = item.id
            model.edit { project in
                project.updateOverlay(id) { overlay in
                    switch (edge, original.content) {
                    case (.leading, .text(var text)):
                        let shift = min(max(seconds, -original.start), text.duration - Timeline.minimumDuration)
                        text.duration -= shift
                        overlay.start = original.start + shift
                        overlay.content = .text(text)
                    case (.trailing, .text(var text)):
                        text.duration = max(Timeline.minimumDuration, text.duration + seconds)
                        overlay.content = .text(text)
                    case (.leading, .clip(let clip)):
                        let shift = max(seconds, -original.start)
                        let trimmed = clip.isPhoto
                            ? Project.trimmed(clip, sourceStart: 0, sourceDuration: clip.sourceDuration - shift * clip.speed)
                            : Project.trimmed(clip, sourceStart: clip.sourceStart + shift * clip.speed,
                                              sourceDuration: clip.sourceDuration - shift * clip.speed)
                        overlay.start = original.start + (clip.duration - trimmed.duration)
                        overlay.content = .clip(trimmed)
                    case (.trailing, .clip(let clip)):
                        overlay.content = .clip(Project.trimmed(clip, sourceStart: clip.sourceStart,
                                                                sourceDuration: clip.sourceDuration + seconds * clip.speed))
                    }
                }
            }
        case .ended:
            OverlayOrigin.item = nil
            model.snapGuide = nil
            model.endInteraction()
        }
    }
}

@MainActor
private enum OverlayOrigin {
    static var item: OverlayItem?
    static var candidates: [Double] = []
}

@MainActor
private enum AudioOrigin {
    static var item: AudioItem?
    static var candidates: [Double] = []
}

private struct AudioBlock: View {
    let model: EditorModel
    let item: AudioItem
    let pps: Double
    let height: CGFloat
    @State private var moveOffset: CGFloat = 0
    @State private var moving = false
    @State private var candidates: [Double] = []
    @State private var moveStart: Double?
    @State private var peaks: [Float] = []

    private var isSelected: Bool { model.isSelected(.audio(item.id)) }

    var body: some View {
        let width = max(4, item.duration * pps)
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 5).fill(item.role == .voiceover ? Theme.voice : Theme.audio)
            Waveform(peaks: peaks, sourceStart: item.sourceStart, sourceDuration: item.sourceDuration, perSecond: 20)
                .padding(.vertical, 4)
            ForEach(Array(item.timelineBeats.enumerated()), id: \.offset) { _, beat in
                Rectangle()
                    .fill(Color.white.opacity(0.8))
                    .frame(width: 1.5, height: height * 0.45)
                    .offset(x: (beat - item.start) * pps, y: height * 0.275)
            }
            HStack(spacing: 4) {
                Image(systemName: item.role == .voiceover ? "mic.fill" : (item.role == .extracted ? "waveform" : "music.note"))
                (item.media.displayName.isEmpty ? Text("Áudio") : Text(verbatim: item.media.displayName)).lineLimit(1)
            }
            .font(.system(size: 10, weight: .semibold))
            .padding(.horizontal, 6)
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .overlay { RoundedRectangle(cornerRadius: 5).stroke(isSelected ? Color.white : .clear, lineWidth: 2) }
        .overlay {
            if isSelected {
                TrimHandles(width: width, height: height) { edge, delta, phase in trim(edge, delta, phase) }
            }
        }
        .scaleEffect(moving ? 1.05 : 1)
        .zIndex(moving || isSelected ? 5 : 0)
        .offset(x: item.start * pps + moveOffset)
        .onTapGesture { model.select(.audio(item.id)) }
        .gesture(move)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("audio-\(model.project.audioIndex(item.id) ?? -1)")
        .accessibilityValue(String(format: "start=%.3f;dur=%.3f;sel=%d;beats=%d;vol=%.2f", item.start, item.duration, isSelected ? 1 : 0,
                                   item.beats?.count ?? 0, item.volume) + String(format: ";speed=%.2f;fadeIn=%.1f", item.speed, item.fadeIn))
        .task(id: item.media.fileName) {
            let key = item.media.fileName
            if let cached = TimelineMediaCache.shared.waveforms[key] {
                peaks = cached
                return
            }
            let values = await MediaTools.waveform(of: model.mediaURL(item.media))
            TimelineMediaCache.shared.storeWaveform(values, for: key, cancelled: Task.isCancelled)
            peaks = values
        }
    }

    private var move: some Gesture {
        LongPressGesture(minimumDuration: 0.3)
            .sequenced(before: DragGesture(minimumDistance: 0))
            .onChanged { value in
                if case .second(true, let drag) = value {
                    if !moving {
                        moving = true
                        model.selection = .audio(item.id)
                        candidates = model.snapCandidates(excluding: item.id)
                    }
                    let raw = max(0, item.start + Double(drag?.translation.width ?? 0) / pps)
                    let start = model.snappedStart(raw, duration: item.duration, to: candidates)
                    moveStart = start
                    moveOffset = CGFloat((start - item.start) * pps)
                }
            }
            .onEnded { _ in
                let newStart = max(0, moveStart ?? item.start)
                moveStart = nil
                model.snapGuide = nil
                moving = false
                moveOffset = 0
                let id = item.id
                model.edit { $0.updateAudio(id) { $0.start = newStart } }
            }
    }

    private func trim(_ edge: TrimHandles.Edge, _ delta: CGFloat, _ phase: TrimHandles.Phase) {
        switch phase {
        case .began:
            model.preview.pause()
            model.beginInteraction()
            AudioOrigin.item = item
            AudioOrigin.candidates = model.snapCandidates(excluding: item.id)
        case .changed:
            guard let original = AudioOrigin.item else { return }
            let edgeTime = edge == .leading ? original.start : original.end
            let seconds = model.snapped(edgeTime + Double(delta) / pps, to: AudioOrigin.candidates) - edgeTime
            let id = item.id
            model.edit { project in
                switch edge {
                case .leading:
                    let shift = max(seconds, -original.start)
                    project.trimAudio(id, start: original.start + shift, sourceStart: original.sourceStart + shift * original.speed,
                                      sourceDuration: original.sourceDuration - shift * original.speed)
                case .trailing:
                    project.trimAudio(id, start: original.start, sourceStart: original.sourceStart,
                                      sourceDuration: original.sourceDuration + seconds * original.speed)
                }
            }
        case .ended:
            AudioOrigin.item = nil
            model.snapGuide = nil
            model.endInteraction()
        }
    }
}

// MARK: - Pictures in blocks

private struct ThumbnailStrip: View {
    let model: EditorModel
    let media: MediaRef
    let sourceStart: Double
    let sourceDuration: Double
    let width: CGFloat
    let height: CGFloat
    @State private var images: [SendableImage] = []

    private var count: Int {
        let tile = max(20, height * CGFloat(max(0.5, min(2, media.aspect))))
        return max(1, min(40, Int((width / tile).rounded(.up))))
    }

    private var key: String {
        "\(media.fileName)|\(Int(sourceStart * 10))|\(Int(sourceDuration * 10))|\(media.kind == .photo ? 1 : count)"
    }

    var body: some View {
        HStack(spacing: 0) {
            if images.isEmpty {
                Theme.mainClip
            } else {
                ForEach(0 ..< count, id: \.self) { index in
                    Image(decorative: images[min(images.count - 1, index * images.count / count)].image, scale: 1)
                        .resizable()
                        .scaledToFill()
                        .frame(width: width / CGFloat(count), height: height)
                        .clipped()
                }
            }
        }
        .frame(width: width, height: height)
        .task(id: key) {
            if let cached = TimelineMediaCache.shared.frames[key] {
                images = cached
                return
            }
            let url = model.mediaURL(media)
            let result: [SendableImage]
            if media.kind == .photo {
                result = MediaTools.thumbnail(ofPhoto: url, maxPixels: 200).map { [$0] } ?? []
            } else {
                result = await MediaTools.frames(of: url, from: sourceStart, duration: sourceDuration, count: count, height: height * 2)
            }
            TimelineMediaCache.shared.storeFrames(result, for: key, cancelled: Task.isCancelled)
            images = result
        }
    }
}

private struct Waveform: View {
    let peaks: [Float]
    let sourceStart: Double
    let sourceDuration: Double
    let perSecond: Int

    var body: some View {
        Canvas { context, size in
            guard !peaks.isEmpty, size.width > 0 else { return }
            let first = Int(sourceStart * Double(perSecond))
            let count = max(1, Int(sourceDuration * Double(perSecond)))
            let bars = max(1, Int(size.width / 3))
            var path = Path()
            for bar in 0 ..< bars {
                let index = first + bar * count / bars
                guard index >= 0, index < peaks.count else { continue }
                let value = CGFloat(peaks[index])
                let x = CGFloat(bar) * 3 + 1
                let h = max(1, value * size.height)
                path.addRect(CGRect(x: x, y: (size.height - h) / 2, width: 2, height: h))
            }
            context.fill(path, with: .color(.white.opacity(0.45)))
        }
    }
}

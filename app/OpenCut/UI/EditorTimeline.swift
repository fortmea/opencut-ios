import SwiftUI

/// State shared by the blocks and the timeline while one block is being dragged: how far the
/// auto-scroll has moved the content, and what to show (time badge, drop row, insertion marker).
@MainActor @Observable
final class TimelineDragSession {
    var active = false
    /// Points the timeline scrolled since the drag began (the block follows the finger by it).
    var scrollExtra: Double = 0
    var badge: String?
    /// Row highlighted as the drop target: -1 = new layer above, `rowCount` = new layer below.
    var dropRow: Int?
    /// Time of the insertion marker while reordering main clips.
    var insertion: Double?
    // What the last drag showed (reported to the UI tests, which cannot look while a gesture runs).
    var seenScroll: Double = 0
    var seenDropRow: Int?
    var seenBadge = false
    var seenMarker = false

    /// A pinch is zooming the timeline. A hold-to-drag on a block must not start under it.
    @ObservationIgnored var pinching = false
    /// Selection before the current hold selected its block; a pinch that follows puts it back.
    @ObservationIgnored var holdOrigin: Selection?
    /// A pinch took over a hold that had already started: the block's drag must end without an edit.
    @ObservationIgnored var holdCancelled = false

    @ObservationIgnored var fingerX: Double = 0
    @ObservationIgnored var viewport: CGRect = .zero
    @ObservationIgnored var offset: Double = 0

    func begin(offset: Double, previousSelection: Selection?) {
        holdOrigin = previousSelection
        holdCancelled = false
        active = true
        scrollExtra = 0
        self.offset = offset
        fingerX = viewport.midX
        seenScroll = 0
        seenDropRow = nil
        seenBadge = false
        seenMarker = false
    }

    func update(fingerX x: Double) { fingerX = x }

    func show(badge text: String?) {
        badge = text
        if text != nil { seenBadge = true }
    }

    func show(dropRow row: Int?) {
        dropRow = row
        if let row { seenDropRow = row }
    }

    func show(insertion time: Double?) {
        insertion = time
        if time != nil { seenMarker = true }
    }

    /// Two fingers are zooming. If a hold on a block had already begun (two fingers resting on a block for
    /// the long-press time), the hold is cancelled and the selection it made is undone.
    func pinchBegan(model: EditorModel) {
        pinching = true
        guard active else { return }
        holdCancelled = true
        model.selection = holdOrigin
    }

    /// True once (and resets) when a pinch cancelled the hold that is now ending.
    func takeCancelled() -> Bool {
        defer { holdCancelled = false }
        return holdCancelled
    }

    func end() {
        active = false
        scrollExtra = 0
        badge = nil
        dropRow = nil
        insertion = nil
    }
}

/// The multi-track timeline. The playhead stays in the middle; scrolling moves the time. The main
/// track is pinned between a layers zone above and an audio zone below; each zone scrolls by itself
/// when there are more rows than room.
struct EditorTimeline: View {
    let model: EditorModel
    let onAddMedia: () -> Void

    @State private var position = ScrollPosition(x: 0)
    @State private var userScrolling = false
    @State private var zoomBase: Double?
    @State private var session = TimelineDragSession()
    @AppStorage("timelineHeight") private var storedHeight = TimelineLayout.defaultHeight
    @State private var heightBase: Double?

    static let mainHeight: CGFloat = 58
    static let laneHeight: CGFloat = 30
    static let audioHeight: CGFloat = 34
    static let rowSpacing: CGFloat = 5
    /// How far a trim handle sticks out of its block.
    static let handleOverhang: CGFloat = 14
    /// Room left of time 0 inside the vertically scrolling zones, so a leading trim handle (44 pt wide, centred
    /// 7 pt outside its block) is not clipped.
    static let zoneSlack: CGFloat = 30
    /// Room reserved around the zones: ruler (18) + gap (6) + bottom padding (10).
    private static let chrome: CGFloat = 34

    private var pps: Double { model.pixelsPerSecond }
    private var height: Double { TimelineLayout.clampedHeight(storedHeight) }

    var body: some View {
        GeometryReader { geometry in
            let half = geometry.size.width / 2
            let contentWidth = max(1, model.duration * pps)
            ScrollView(.horizontal, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 6) {
                    TimeRuler(duration: model.duration, pps: pps, markers: model.project.sortedMarkers, labels: model.project.markerLabels ?? [])
                        .frame(width: contentWidth, height: 18)
                    zones(contentWidth: contentWidth, availableHeight: geometry.size.height - Self.chrome)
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
            .machineState(String(format: "time=%.3f;zoom=%.2f;clips=%d;overlays=%d;audio=%d;duration=%.3f;markers=%d", model.time, model.pixelsPerSecond,
                                       model.project.clips.count, model.project.overlays.count, model.project.audio.count, model.duration,
                                       model.project.sortedMarkers.count)
                + String(format: ";height=%.0f;dragscroll=%.0f;dropseen=%d;badgeseen=%d;markerseen=%d", height, session.seenScroll,
                         session.seenDropRow ?? -99, session.seenBadge ? 1 : 0, session.seenMarker ? 1 : 0))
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
                if !userScrolling, !session.active { position.scrollTo(x: time * pps) }
            }
            .onChange(of: model.pixelsPerSecond) { _, value in
                position.scrollTo(x: model.time * value)
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { session.viewport = $0 }
            .task(id: session.active) {
                guard session.active else { return }
                await autoScroll(contentWidth: contentWidth)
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
            .overlay(alignment: .topLeading) {
                if let badge = session.badge {
                    Text(badge)
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Theme.accent))
                        .foregroundStyle(.white)
                        .padding(6)
                        .allowsHitTesting(false)
                        .accessibilityIdentifier("drag-badge")
                }
            }
            .overlay(alignment: .topTrailing) { resizeGrip }
            .simultaneousGesture(
                MagnifyGesture()
                    .onChanged { value in
                        if zoomBase == nil {
                            zoomBase = model.pixelsPerSecond
                            session.pinchBegan(model: model)
                        }
                        model.pixelsPerSecond = Motion.clamp((zoomBase ?? 60) * value.magnification, 8, 600)
                    }
                    .onEnded { _ in
                        zoomBase = nil
                        session.pinching = false
                    }
            )
            .onAppear { position.scrollTo(x: model.time * pps) }
        }
        .background(Theme.panel)
        .frame(height: height)
    }

    /// Scrolls the timeline while a dragged block is held near its left or right edge.
    private func autoScroll(contentWidth: Double) async {
        var last = ContinuousClock.now
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(16))
            let now = ContinuousClock.now
            let parts = (now - last).components
            let dt = Double(parts.seconds) + Double(parts.attoseconds) / 1e18
            last = now
            let speed = TimelineLayout.autoScrollSpeed(fingerX: session.fingerX - session.viewport.minX, width: session.viewport.width)
            guard speed != 0 else { continue }
            let next = TimelineLayout.scrolledOffset(session.offset, speed: speed, dt: dt, limit: contentWidth)
            let moved = next - session.offset
            guard moved != 0 else { continue }
            session.offset = next
            session.scrollExtra += moved
            session.seenScroll = max(session.seenScroll, abs(session.scrollExtra))
            position.scrollTo(x: next)
            model.seek(next / pps)
        }
    }

    /// A small grip in the top corner: drag up to give the timeline more height, down for less.
    private var resizeGrip: some View {
        Capsule()
            .fill(Color.white.opacity(0.55))
            .frame(width: 30, height: 4)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 2, coordinateSpace: .global)
                    .onChanged { value in
                        if heightBase == nil { heightBase = height }
                        storedHeight = TimelineLayout.clampedHeight((heightBase ?? height) - Double(value.translation.height))
                    }
                    .onEnded { _ in heightBase = nil }
            )
            .accessibilityElement()
            .accessibilityLabel("Altura da linha do tempo")
            .accessibilityIdentifier("timeline-grip")
    }

    // MARK: Zones

    private func rowHeight(_ row: [OverlayItem]) -> CGFloat {
        row.contains { $0.clip != nil } ? Self.laneHeight + 8 : Self.laneHeight
    }

    private func stacked(_ heights: [CGFloat]) -> CGFloat {
        heights.reduce(0, +) + Self.rowSpacing * CGFloat(max(0, heights.count - 1))
    }

    @ViewBuilder
    private func zones(contentWidth: CGFloat, availableHeight: CGFloat) -> some View {
        let rows = model.project.overlayRows()
        let rowHeights = rows.map(rowHeight)
        let audioLanes = Timeline.audioLanes(model.project.audio)
        let audioLaneCount = (audioLanes.values.max() ?? -1) + 1
        let showsHint = audioLaneCount == 0 && !model.project.clips.isEmpty
        let audioNeeded = audioLaneCount > 0 ? stacked(Array(repeating: Self.audioHeight, count: audioLaneCount)) : (showsHint ? Self.audioHeight : 0)
        let overlayNeeded = stacked(rowHeights)
        let gaps = (rows.isEmpty ? 0 : Self.rowSpacing) + (audioNeeded > 0 ? Self.rowSpacing : 0)
        let zone = TimelineLayout.zoneHeights(available: Double(availableHeight - Self.mainHeight - gaps),
                                              overlayNeeded: Double(overlayNeeded), audioNeeded: Double(audioNeeded))

        VStack(alignment: .leading, spacing: Self.rowSpacing) {
            if !rows.isEmpty {
                zoneScroll(height: CGFloat(zone.overlay), anchor: .bottom, target: overlayTarget(rows)) {
                    VStack(alignment: .leading, spacing: Self.rowSpacing) {
                        ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                            laneRow(height: rowHeights[index]) {
                                ForEach(row) { item in
                                    OverlayBlock(model: model, session: session, item: item, pps: pps, height: rowHeights[index],
                                                 rowIndex: index, rowHeights: rowHeights.map(Double.init), aloneInRow: row.count == 1)
                                }
                            }
                            .background(session.dropRow == index ? Theme.accent.opacity(0.22) : Color.clear)
                            .overlay(alignment: .top) { dropLine(visible: index == 0 && session.dropRow == -1) }
                            .overlay(alignment: .bottom) { dropLine(visible: index == rows.count - 1 && session.dropRow == rows.count) }
                            .id("orow-\(index)")
                        }
                    }
                }
                .zIndex(session.active ? 1 : 0)
            }
            mainTrack(contentWidth: contentWidth)
            if audioNeeded > 0 {
                zoneScroll(height: CGFloat(zone.audio), anchor: .top, target: audioTarget(audioLanes)) {
                    VStack(alignment: .leading, spacing: Self.rowSpacing) {
                        ForEach(0 ..< audioLaneCount, id: \.self) { lane in
                            laneRow(height: Self.audioHeight) {
                                ForEach(model.project.audio.filter { audioLanes[$0.id] == lane }) { item in
                                    AudioBlock(model: model, session: session, item: item, pps: pps, height: Self.audioHeight)
                                }
                            }
                            .id("alane-\(lane)")
                        }
                        if showsHint {
                            Text("Toque em Áudio para adicionar música ou narração")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .frame(height: Self.audioHeight)
                        }
                    }
                }
            }
        }
    }

    /// Row (as a scroll id) holding the selected overlay, so it can be brought into view.
    private func overlayTarget(_ rows: [[OverlayItem]]) -> String? {
        guard case .overlay(let id) = model.selection, let index = rows.firstIndex(where: { $0.contains { $0.id == id } }) else { return nil }
        return "orow-\(index)"
    }

    private func audioTarget(_ lanes: [UUID: Int]) -> String? {
        guard case .audio(let id) = model.selection, let lane = lanes[id] else { return nil }
        return "alane-\(lane)"
    }

    private func zoneScroll<Content: View>(height: CGFloat, anchor: UnitPoint, target: String?, @ViewBuilder content: () -> Content) -> some View {
        let inner = content()
        return ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                // A vertical scroll view clips what sticks out of it. The leading trim handle of a block at
                // time 0 sticks out to the left, so the zone gets room there: content moves right by
                // `zoneSlack` and the scroll view grows left by the same amount (net layout unchanged).
                inner.padding(.leading, Self.zoneSlack)
            }
            .defaultScrollAnchor(anchor.y == 1 ? .bottom : .top)
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: height)
            .padding(.leading, -Self.zoneSlack)
            .onChange(of: target) { _, id in
                guard let id else { return }
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(id) }
            }
        }
    }

    private func dropLine(visible: Bool) -> some View {
        Rectangle()
            .fill(Theme.accent)
            .frame(height: 3)
            .opacity(visible ? 1 : 0)
            .allowsHitTesting(false)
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
                ClipBlock(model: model, session: session, clip: clip, index: index, start: starts[index], pps: pps, height: Self.mainHeight)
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
            if let insertion = session.insertion {
                Rectangle()
                    .fill(Theme.accent)
                    .frame(width: 4, height: Self.mainHeight + 8)
                    .offset(x: insertion * pps - 2, y: -4)
                    .allowsHitTesting(false)
                    .zIndex(20)
                    .accessibilityIdentifier("reorder-marker")
            }
        }
        .frame(width: contentWidth + 60, height: Self.mainHeight, alignment: .leading)
    }
}

// MARK: - Ruler

private struct TimeRuler: View {
    let duration: Double
    let pps: Double
    var markers: [Double] = []
    /// Texts of labelled markers (sound markers), drawn next to their flag.
    var labels: [MarkerLabel] = []

    var body: some View {
        Canvas { context, size in
            for label in labels where markers.contains(where: { abs($0 - label.time) < Project.markerTolerance }) {
                context.draw(Text(label.text).font(.system(size: 8, weight: .semibold)).foregroundStyle(Theme.accent),
                             at: CGPoint(x: label.time * pps + 10, y: 4), anchor: .leading)
            }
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
    let session: TimelineDragSession
    let clip: Clip
    let index: Int
    let start: Double
    let pps: Double
    let height: CGFloat
    @State private var moveOffset: CGFloat = 0
    @State private var moving = false
    @State private var lastDX: CGFloat = 0

    private var isSelected: Bool { model.isSelected(.clip(clip.id)) }

    var body: some View {
        let width = max(4, clip.duration * pps)
        ZStack(alignment: .topLeading) {
            if clip.isGapClip {
                Theme.mainClip.opacity(0.35)
                    .frame(width: width, height: height)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay { Image(systemName: "rectangle.dashed").foregroundStyle(.white.opacity(0.6)) }
            } else if let group = clip.compound {
                // The group's own clips, side by side in proportion to their length.
                let total = max(0.01, group.clips.reduce(0) { $0 + $1.duration })
                HStack(spacing: 0) {
                    ForEach(group.clips) { inner in
                        if inner.isGapClip {
                            Theme.mainClip.opacity(0.35).frame(width: width * inner.duration / total, height: height)
                        } else {
                            ThumbnailStrip(model: model, media: inner.media, sourceStart: inner.sourceStart, sourceDuration: inner.sourceDuration,
                                           width: width * inner.duration / total, height: height)
                        }
                    }
                }
                .frame(width: width, height: height)
                .clipShape(RoundedRectangle(cornerRadius: 6))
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
        .onChange(of: session.scrollExtra) { _, _ in if moving { follow() } }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("clip-\(index)")
        .machineState(String(format: "start=%.3f;dur=%.3f;speed=%.2f;sel=%d;src=%.3f;", start, clip.duration, clip.speed, isSelected ? 1 : 0, clip.sourceStart) + clip.accessibilitySummary)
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
            if clip.isCompound {
                badge(nil, symbol: "rectangle.3.group.fill")
            } else if clip.isPhoto {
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
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
            .onChanged { value in
                if case .second(true, let drag) = value {
                    if !moving, !session.pinching {
                        moving = true
                        let before = model.selection
                        model.selection = .clip(clip.id)
                        session.begin(offset: model.time * model.pixelsPerSecond, previousSelection: before)
                    }
                    guard moving, !session.holdCancelled else { return }
                    lastDX = drag?.translation.width ?? 0
                    if let drag { session.update(fingerX: Double(drag.location.x)) }
                    follow()
                }
            }
            .onEnded { _ in
                if session.takeCancelled() {
                    moving = false
                    moveOffset = 0
                    lastDX = 0
                    session.end()
                    return
                }
                let target = currentTarget()
                moving = false
                moveOffset = 0
                lastDX = 0
                session.end()
                if target != index { model.moveSelected(by: target - index) }
            }
    }

    private func currentTarget() -> Int {
        let clips = model.project.clips
        let starts = Timeline.starts(of: clips)
        let centre = (start * pps + moveOffset + clip.duration * pps / 2) / pps
        return TimelineLayout.reorderTarget(index: index, centre: centre, starts: starts, durations: clips.map(\.duration))
    }

    /// Puts the block under the finger (the drag plus whatever the auto-scroll moved) and updates the marker.
    private func follow() {
        moveOffset = lastDX + CGFloat(session.scrollExtra)
        let clips = model.project.clips
        let target = currentTarget()
        session.show(insertion: TimelineLayout.insertionTime(index: index, target: target, starts: Timeline.starts(of: clips), durations: clips.map(\.duration)))
        session.show(badge: String(localized: "Posição \(target + 1) de \(clips.count)"))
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
    let session: TimelineDragSession
    let item: OverlayItem
    let pps: Double
    let height: CGFloat
    /// Position of this block's row among the displayed rows (front row first), their heights and
    /// whether this is the only block in it: the geometry the layer drag works from.
    let rowIndex: Int
    let rowHeights: [Double]
    let aloneInRow: Bool
    @State private var lastDX: CGFloat = 0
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
        .onChange(of: session.scrollExtra) { _, _ in if moving { follow() } }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("overlay-\(model.project.overlayIndex(item.id) ?? -1)")
        .machineState(String(format: "start=%.3f;dur=%.3f;layer=%d;sel=%d;kind=%@", item.start, item.duration,
                                   model.project.overlayLayers()[item.id] ?? 0, isSelected ? 1 : 0, item.text == nil ? "clip" : "text") + ";" + (item.clip?.accessibilitySummary ?? item.text?.accessibilitySummary ?? ""))
    }

    private var label: String {
        if let text = item.text { return text.text.replacingOccurrences(of: "\n", with: " ") }
        return item.clip?.media.displayName ?? ""
    }

    private var move: some Gesture {
        LongPressGesture(minimumDuration: 0.3)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
            .onChanged { value in
                if case .second(true, let drag) = value {
                    if !moving, !session.pinching {
                        moving = true
                        let before = model.selection
                        model.selection = .overlay(item.id)
                        candidates = model.snapCandidates(excluding: item.id)
                        session.begin(offset: model.time * model.pixelsPerSecond, previousSelection: before)
                    }
                    guard moving, !session.holdCancelled else { return }
                    lastDX = drag?.translation.width ?? 0
                    liftOffset = drag?.translation.height ?? 0
                    if let drag { session.update(fingerX: Double(drag.location.x)) }
                    follow()
                }
            }
            .onEnded { _ in
                if session.takeCancelled() {
                    moving = false
                    moveOffset = 0
                    liftOffset = 0
                    lastDX = 0
                    moveStart = nil
                    model.snapGuide = nil
                    session.end()
                    return
                }
                let newStart = max(0, moveStart ?? item.start)
                let drop = currentDrop()
                moveStart = nil
                model.snapGuide = nil
                moving = false
                moveOffset = 0
                liftOffset = 0
                lastDX = 0
                session.end()
                let id = item.id
                model.edit { project in
                    project.updateOverlay(id) { $0.start = newStart }
                    if drop.rows != 0 { project.moveOverlayLayer(id, by: drop.rows) }
                }
                switch drop.limit {
                case .alreadyTop: model.toast = "Já está na camada mais alta."
                case .alreadyBottom: model.toast = "Já está na camada mais baixa."
                case nil: break
                }
            }
    }

    /// The row the block is over, from the cumulative row geometry (rows have different heights).
    private func currentDrop() -> TimelineLayout.LayerDrop {
        let centre = TimelineLayout.rowCentre(rowIndex, heights: rowHeights, spacing: Double(EditorTimeline.rowSpacing)) + Double(liftOffset)
        let target = TimelineLayout.rowIndex(atY: centre, heights: rowHeights, spacing: Double(EditorTimeline.rowSpacing))
        return TimelineLayout.layerDrop(ownRow: rowIndex, target: target, rowCount: rowHeights.count, aloneInRow: aloneInRow)
    }

    /// Puts the block under the finger and refreshes the time badge and drop highlight.
    private func follow() {
        // Always from the raw translation, so the snapped value never feeds back into the drag.
        let raw = max(0, item.start + (Double(lastDX) + session.scrollExtra) / pps)
        let start = model.snappedStart(raw, duration: item.duration, to: candidates)
        moveStart = start
        moveOffset = CGFloat((start - item.start) * pps)
        let drop = currentDrop()
        session.show(dropRow: drop.target == rowIndex ? nil : drop.target)
        session.show(badge: timecode(start))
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
    let session: TimelineDragSession
    let item: AudioItem
    let pps: Double
    let height: CGFloat
    @State private var moveOffset: CGFloat = 0
    @State private var moving = false
    @State private var lastDX: CGFloat = 0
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
            FadeShape(fadeIn: item.fadeIn * pps, fadeOut: item.fadeOut * pps)
                .fill(Color.black.opacity(0.35))
                .allowsHitTesting(false)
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
        .overlay {
            if isSelected, width >= FadeHandle.minimumBlockWidth {
                fadeHandles(width: width)
            }
        }
        .scaleEffect(moving ? 1.05 : 1)
        .zIndex(moving || isSelected ? 5 : 0)
        .offset(x: item.start * pps + moveOffset)
        .onTapGesture { model.select(.audio(item.id)) }
        .gesture(move)
        .onChange(of: session.scrollExtra) { _, _ in if moving { follow() } }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("audio-\(model.project.audioIndex(item.id) ?? -1)")
        .machineState(String(format: "start=%.3f;dur=%.3f;sel=%d;beats=%d;vol=%.2f", item.start, item.duration, isSelected ? 1 : 0,
                                   item.beats?.count ?? 0, item.volume) + String(format: ";speed=%.2f;fadeIn=%.1f;fadeOut=%.1f", item.speed, item.fadeIn, item.fadeOut))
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
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
            .onChanged { value in
                if case .second(true, let drag) = value {
                    if !moving, !session.pinching {
                        moving = true
                        let before = model.selection
                        model.selection = .audio(item.id)
                        candidates = model.snapCandidates(excluding: item.id)
                        session.begin(offset: model.time * model.pixelsPerSecond, previousSelection: before)
                    }
                    guard moving, !session.holdCancelled else { return }
                    lastDX = drag?.translation.width ?? 0
                    if let drag { session.update(fingerX: Double(drag.location.x)) }
                    follow()
                }
            }
            .onEnded { _ in
                if session.takeCancelled() {
                    moving = false
                    moveOffset = 0
                    lastDX = 0
                    moveStart = nil
                    model.snapGuide = nil
                    session.end()
                    return
                }
                let newStart = max(0, moveStart ?? item.start)
                moveStart = nil
                model.snapGuide = nil
                moving = false
                moveOffset = 0
                lastDX = 0
                session.end()
                let id = item.id
                model.edit { $0.updateAudio(id) { $0.start = newStart } }
            }
    }

    private func follow() {
        let raw = max(0, item.start + (Double(lastDX) + session.scrollExtra) / pps)
        let start = model.snappedStart(raw, duration: item.duration, to: candidates)
        moveStart = start
        moveOffset = CGFloat((start - item.start) * pps)
        session.show(badge: timecode(start))
    }

    // MARK: Fades

    private func fadeHandles(width: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            FadeHandle(edge: .leading, height: height, label: "Aparecer gradualmente", identifier: "fade-in-handle",
                       x: TimelineLayout.fadeHandleOffset(fade: item.fadeIn, pps: pps, blockWidth: width)) { phase, delta in fade(.leading, phase, delta) }
            FadeHandle(edge: .trailing, height: height, label: "Sumir gradualmente", identifier: "fade-out-handle",
                       x: width - TimelineLayout.fadeHandleOffset(fade: item.fadeOut, pps: pps, blockWidth: width)) { phase, delta in fade(.trailing, phase, delta) }
        }
        .frame(width: width, height: height, alignment: .topLeading)
    }

    /// Dragging a fade handle changes `fadeIn` / `fadeOut` through the same edit path as the panel
    /// sliders: one undo step per drag.
    private func fade(_ edge: TrimHandles.Edge, _ phase: TrimHandles.Phase, _ delta: CGFloat) {
        switch phase {
        case .began:
            model.preview.pause()
            model.beginInteraction()
            AudioOrigin.item = item
        case .changed:
            guard let original = AudioOrigin.item else { return }
            let seconds = Double(delta) / pps
            let id = item.id
            model.edit { project in
                project.updateAudio(id) { audio in
                    switch edge {
                    case .leading:
                        audio.fadeIn = TimelineLayout.clampedFade(original.fadeIn + seconds, other: audio.fadeOut, duration: audio.duration)
                    case .trailing:
                        audio.fadeOut = TimelineLayout.clampedFade(original.fadeOut - seconds, other: audio.fadeIn, duration: audio.duration)
                    }
                }
            }
        case .ended:
            AudioOrigin.item = nil
            model.endInteraction()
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

/// The darkened wedges that show an audio fade in and fade out (widths in points).
private struct FadeShape: Shape {
    var fadeIn: Double
    var fadeOut: Double

    func path(in rect: CGRect) -> Path {
        var path = Path()
        if fadeIn > 0 {
            let width = min(CGFloat(fadeIn), rect.width)
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.minX + width, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.closeSubpath()
        }
        if fadeOut > 0 {
            let width = min(CGFloat(fadeOut), rect.width)
            path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX - width, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.closeSubpath()
        }
        return path
    }
}

/// A round handle on the top edge of a selected audio block. It sits at the end of the drawn fade wedge;
/// a short fade keeps it `fadeHandleMinimumOffset` in from the block edge (past the trim handle's touch
/// area, which has 15 pt inside the block), so a touch near the edge always trims and never fades.
private struct FadeHandle: View {
    /// Both handles and their travel need this much room.
    static let minimumBlockWidth: Double = 140

    let edge: TrimHandles.Edge
    let height: CGFloat
    let label: LocalizedStringKey
    let identifier: String
    let x: Double
    let onDrag: (TrimHandles.Phase, CGFloat) -> Void

    @State private var began = false
    @GestureState private var dragging = false

    var body: some View {
        Circle()
            .fill(Color.white)
            .overlay(Circle().stroke(Theme.accent, lineWidth: 2))
            .frame(width: 12, height: 12)
            .padding(.top, 7)
            .frame(width: 30, height: max(height, 44), alignment: .top)
            .contentShape(Rectangle())
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityIdentifier(identifier)
            .highPriorityGesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .updating($dragging) { _, state, _ in state = true }
                    .onChanged { value in
                        if !began {
                            began = true
                            onDrag(.began, 0)
                        }
                        onDrag(.changed, value.translation.width)
                    }
                    .onEnded { _ in finish() }
            )
            .onChange(of: dragging) { _, now in if !now { finish() } }
            .onDisappear { finish() }
            .offset(x: x - 15, y: (height - max(height, 44)) / 2)
    }

    private func finish() {
        guard began else { return }
        began = false
        onDrag(.ended, 0)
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

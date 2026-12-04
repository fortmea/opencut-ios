import Foundation

/// Where a visual item is, how opaque it is and how much of it is revealed at a moment.
struct MotionState: Sendable, Equatable {
    var transform: Transform
    var opacity: Double
    /// Fraction of a text that is visible (typewriter animation); 1 for everything else.
    var reveal: Double = 1
}

/// Keyframe interpolation and in/out animations. Pure functions, shared by preview and export.
enum Motion {
    // MARK: Easing

    static func easeInOut(_ t: Double) -> Double {
        let t = clamp(t)
        return t * t * (3 - 2 * t)
    }

    static func easeOut(_ t: Double) -> Double {
        let t = clamp(t)
        return 1 - pow(1 - t, 3)
    }

    static func easeOutBack(_ t: Double) -> Double {
        let t = clamp(t)
        let c1 = 1.70158
        let c3 = c1 + 1
        return 1 + c3 * pow(t - 1, 3) + c1 * pow(t - 1, 2)
    }

    static func easeOutBounce(_ t: Double) -> Double {
        var t = clamp(t)
        let n1 = 7.5625
        let d1 = 2.75
        if t < 1 / d1 {
            return n1 * t * t
        } else if t < 2 / d1 {
            t -= 1.5 / d1
            return n1 * t * t + 0.75
        } else if t < 2.5 / d1 {
            t -= 2.25 / d1
            return n1 * t * t + 0.9375
        } else {
            t -= 2.625 / d1
            return n1 * t * t + 0.984375
        }
    }

    /// Eased progress of a keyframe segment.
    static func ease(_ easing: KeyframeEasing, _ t: Double) -> Double {
        let t = clamp(t)
        switch easing {
        case .easeInOut: return easeInOut(t)
        case .linear: return t
        case .easeIn: return t * t * t
        case .easeOut: return easeOut(t)
        case .hold: return t >= 1 ? 1 : 0
        }
    }

    static func clamp(_ value: Double, _ lower: Double = 0, _ upper: Double = 1) -> Double {
        min(max(value, lower), upper)
    }

    static func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double {
        a + (b - a) * t
    }

    static func lerp(_ a: Transform, _ b: Transform, _ t: Double) -> Transform {
        Transform(
            x: lerp(a.x, b.x, t),
            y: lerp(a.y, b.y, t),
            scale: lerp(a.scale, b.scale, t),
            rotation: lerp(a.rotation, b.rotation, t)
        )
    }

    // MARK: Keyframes

    /// Transform and opacity at `local` seconds after the item's start, from its keyframes
    /// (eased between neighbours) or its base values when it has none.
    static func keyframed(_ item: some VisualItem, at local: Double) -> MotionState {
        let frames = item.keyframes.sorted { $0.time < $1.time }
        guard let first = frames.first, let last = frames.last else {
            return MotionState(transform: item.transform, opacity: item.opacity)
        }
        if local <= first.time { return MotionState(transform: first.transform, opacity: first.opacity) }
        if local >= last.time { return MotionState(transform: last.transform, opacity: last.opacity) }
        for index in 0 ..< frames.count - 1 {
            let a = frames[index]
            let b = frames[index + 1]
            if local >= a.time, local <= b.time {
                let span = b.time - a.time
                let t = span > 0 ? ease(a.effectiveEasing, (local - a.time) / span) : 1
                return MotionState(transform: lerp(a.transform, b.transform, t), opacity: lerp(a.opacity, b.opacity, t))
            }
        }
        return MotionState(transform: last.transform, opacity: last.opacity)
    }

    // MARK: Animations

    /// Lengths of the in and out animations, shortened so that together they fit the item.
    static func animationSpans(_ item: some VisualItem) -> (in: Double, out: Double) {
        let wantIn = item.animationIn.kind == .none ? 0 : max(0, item.animationIn.duration)
        let wantOut = item.animationOut.kind == .none ? 0 : max(0, item.animationOut.duration)
        let total = wantIn + wantOut
        guard total > item.duration, total > 0 else { return (wantIn, wantOut) }
        let factor = item.duration / total
        return (wantIn * factor, wantOut * factor)
    }

    /// Full state of an item at `local` seconds after its start: keyframes, then animations.
    static func state(of item: some VisualItem, at local: Double) -> MotionState {
        var state = keyframed(item, at: local)
        let spans = animationSpans(item)
        if spans.in > 0, local < spans.in {
            apply(item.animationIn.kind, progress: local / spans.in, to: &state)
        }
        if spans.out > 0, local > item.duration - spans.out {
            apply(item.animationOut.kind, progress: (item.duration - local) / spans.out, to: &state)
        }
        return state
    }

    /// Applies an animation at `progress` (0 = fully hidden, 1 = fully shown).
    static func apply(_ kind: AnimationKind, progress: Double, to state: inout MotionState) {
        let q = clamp(progress)
        let e = easeOut(q)
        switch kind {
        case .none:
            break
        case .fade:
            state.opacity *= q
        case .zoomIn:
            state.transform.scale *= lerp(0.3, 1, e)
            state.opacity *= q
        case .zoomOut:
            state.transform.scale *= lerp(1.6, 1, e)
            state.opacity *= q
        case .slideLeft:
            state.transform.x += (1 - e)
        case .slideRight:
            state.transform.x -= (1 - e)
        case .slideUp:
            state.transform.y += (1 - e)
        case .slideDown:
            state.transform.y -= (1 - e)
        case .spin:
            state.transform.rotation += (1 - e) * 360
            state.transform.scale *= max(0.01, e)
        case .pop:
            state.transform.scale *= max(0.01, easeOutBack(q))
        case .bounce:
            state.transform.y -= (1 - easeOutBounce(q)) * 0.6
        case .typewriter:
            state.reveal = min(state.reveal, q)
        }
    }
}

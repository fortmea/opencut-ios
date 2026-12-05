import AVFoundation
import CoreImage

/// Draws one frame of the timeline. Every position and size is relative to the canvas, so the
/// same plan draws the same picture at any render size.
struct FrameRenderer {
    let size: CGSize
    let caches: RenderCaches
    /// Imported look files by `ImportedLUT.id`.
    var luts: [String: URL] = [:]

    var canvasRect: CGRect { CGRect(origin: .zero, size: size) }
    /// Scale of pixel-based filter parameters (tuned at 1080 pixels of height).
    var pixelScale: CGFloat { max(0.25, size.height / 1080) }

    func render(plan: RenderPlan, time: Double, frame: (CMPersistentTrackID) -> CVPixelBuffer?) -> CIImage {
        var image = mainFrame(plan: plan, time: time, frame: frame)
        for item in plan.overlays where item.isActive(at: time) {
            image = overlay(item, time: time, over: image, frame: frame)
        }
        return image.cropped(to: canvasRect)
    }

    // MARK: Main track

    private func mainFrame(plan: RenderPlan, time: Double, frame: (CMPersistentTrackID) -> CVPixelBuffer?) -> CIImage {
        let active = plan.main.filter { $0.isActive(at: time) }
        if active.count >= 2, let incoming = active.last, let transition = incoming.transitionIn, transition.duration > 0 {
            let outgoing = active[active.count - 2]
            let from = fullFrame(outgoing, plan: plan, time: time, frame: frame)
            let to = fullFrame(incoming, plan: plan, time: time, frame: frame)
            let progress = Motion.clamp((time - incoming.start) / transition.duration)
            return Transitions.render(transition.kind, from: from, to: to, progress: progress, in: canvasRect)
        }
        if let item = active.last ?? plan.main.last(where: { abs($0.end - time) < 0.05 }) {
            return fullFrame(item, plan: plan, time: time, frame: frame)
        }
        return solid(.black)
    }

    /// A main clip over the canvas background.
    private func fullFrame(_ item: PlanVisual, plan: RenderPlan, time: Double, frame: (CMPersistentTrackID) -> CVPixelBuffer?) -> CIImage {
        guard case .clip(let clip) = item.content else { return solid(.black) }
        let local = time - item.start
        guard let picture = processedPicture(item, clip: clip, local: local, frame: frame) else {
            return background(plan.background, picture: nil)
        }
        let back = background(plan.background, picture: picture)
        let state = Motion.state(of: clip, at: local)
        return place(picture, state: state, fit: true).composited(over: back)
    }

    private func background(_ background: CanvasBackground, picture: CIImage?) -> CIImage {
        switch background {
        case .color(let color):
            return solid(color)
        case .blur(let amount):
            guard let picture, picture.extent.width > 0, picture.extent.height > 0 else { return solid(.black) }
            let fill = max(size.width / picture.extent.width, size.height / picture.extent.height)
            let scaled = picture.transformed(by: CGAffineTransform(scaleX: fill, y: fill))
            let centred = scaled.transformed(by: CGAffineTransform(
                translationX: (size.width - scaled.extent.width) / 2 - scaled.extent.minX,
                y: (size.height - scaled.extent.height) / 2 - scaled.extent.minY
            ))
            let sigma = (8 + amount * 60) * pixelScale
            return centred.clampedToExtent()
                .applyingGaussianBlur(sigma: sigma)
                .applyingFilter("CIColorControls", parameters: ["inputBrightness": -0.05])
                .cropped(to: canvasRect)
        }
    }

    // MARK: Overlays

    private func overlay(_ item: PlanVisual, time: Double, over base: CIImage, frame: (CMPersistentTrackID) -> CVPixelBuffer?) -> CIImage {
        let local = time - item.start
        switch item.content {
        case .clip(let clip):
            guard let picture = processedPicture(item, clip: clip, local: local, frame: frame) else { return base }
            let placed = place(picture, state: Motion.state(of: clip, at: local), fit: true)
            return composite(placed, over: base, blend: clip.blend)
        case .text(let text):
            let state = Motion.state(of: text, at: local)
            guard state.opacity > 0.001,
                  let rendered = caches.text(text, canvasHeight: size.height, reveal: state.reveal,
                                          highlighted: Karaoke.highlightedCharacters(text, at: local))
            else { return base }
            return place(rendered, state: state, fit: false).composited(over: base)
        }
    }

    private func composite(_ top: CIImage, over bottom: CIImage, blend: ItemBlend) -> CIImage {
        guard let name = blend.filterName else { return top.composited(over: bottom) }
        return top.applyingFilter(name, parameters: [kCIInputBackgroundImageKey: bottom])
    }

    // MARK: Pictures

    /// The clip's pixels at this moment: oriented, cropped, turned, keyed and filtered, with its
    /// extent at the origin.
    private func processedPicture(_ item: PlanVisual, clip: Clip, local: Double, frame: (CMPersistentTrackID) -> CVPixelBuffer?) -> CIImage? {
        var image: CIImage
        switch item.source {
        case .track(let trackID, let orientation):
            guard let buffer = frame(trackID) else { return nil }
            image = CIImage(cvPixelBuffer: buffer)
            if let orientation = CGImagePropertyOrientation(rawValue: orientation), orientation != .up {
                image = atOrigin(image.oriented(orientation))
            }
            if let faceBlur = clip.faceBlur, faceBlur.faces.contains(where: \.isOn) {
                image = FaceBlurRenderer.apply(faceBlur, to: image, sourceTime: clip.sourceStart + clip.sourceOffset(atLocal: local))
            }
            if let stabilization = clip.stabilization {
                image = Stabilizer.apply(stabilization, to: image, sourceTime: clip.sourceStart + clip.sourceOffset(atLocal: local))
            }
        case .image(let url):
            guard let photo = caches.photo(url) else { return nil }
            image = atOrigin(photo)
        case .text:
            return nil
        case .nested(let inner):
            // The group's own clips, transitions and background, drawn like a flat main track. Times are
            // absolute, so `time` is the item's start plus the local time.
            image = atOrigin(mainFrame(plan: inner, time: item.start + local, frame: frame).cropped(to: canvasRect))
        }

        if !clip.crop.isFull {
            let extent = image.extent
            let rect = CGRect(
                x: extent.width * clip.crop.x,
                y: extent.height * (1 - clip.crop.y - clip.crop.height),
                width: extent.width * clip.crop.width,
                height: extent.height * clip.crop.height
            ).integral.intersection(extent)
            if rect.width >= 2, rect.height >= 2 {
                image = atOrigin(image.cropped(to: rect))
            }
        }
        switch ((clip.rotationSteps % 4) + 4) % 4 {
        case 1: image = atOrigin(image.oriented(.right))
        case 2: image = atOrigin(image.oriented(.down))
        case 3: image = atOrigin(image.oriented(.left))
        default: break
        }
        if clip.flipH { image = atOrigin(image.oriented(.upMirrored)) }
        if clip.flipV { image = atOrigin(image.oriented(.downMirrored)) }

        if let key = clip.chromaKey {
            image = ChromaKeyer.apply(key, to: image, cube: caches.chromaCube(key))
        }
        if clip.cutsOutObjects {
            // A photo is the same picture all along; a video or group changes with time.
            let still = clip.isPhoto && !clip.isCompound
            let key = ObjectSegmenter.Key(clip: clip, sourceTime: still ? 0 : clip.sourceStart + clip.sourceOffset(atLocal: local),
                                          size: image.extent.size)
            image = caches.objectSegmenter.cutOut(image, picks: Cutout.shownPicks(of: clip), key: key)
        } else if clip.removeBackground {
            image = caches.segmenter.cutOut(image)
        }
        if let mask = clip.mask {
            image = Masker.apply(mask, to: image)
        }
        if let filter = clip.filter {
            if let name = ImportedLUT.fileName(of: filter.id) {
                image = applyLUT(file: name, intensity: filter.intensity, to: image)
            } else {
                image = FilterLibrary.apply(filter, to: image)
            }
        }
        if !clip.adjust.isNeutral {
            image = FilterLibrary.apply(clip.adjust, to: image)
        }
        for effect in clip.effects {
            image = FilterLibrary.apply(effect, to: image, time: local)
        }
        return image
    }

    /// An imported `.cube` look at an intensity; the picture unchanged when the file is missing.
    private func applyLUT(file: String, intensity: Double, to image: CIImage) -> CIImage {
        guard let url = luts[file], let cube = caches.lut(url) else { return image }
        let filtered = image.applyingFilter("CIColorCubeWithColorSpace", parameters: [
            "inputCubeDimension": cube.size,
            "inputCubeData": cube.data,
            "inputColorSpace": CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
        ]).cropped(to: image.extent)
        let amount = Motion.clamp(intensity)
        guard amount < 0.999 else { return filtered }
        return image.applyingFilter("CIDissolveTransition", parameters: ["inputTargetImage": filtered, "inputTime": amount])
    }

    /// Places a picture on the canvas: centred, fitted (or at its own pixel size), then moved,
    /// scaled and turned by `state`, with its opacity.
    private func place(_ image: CIImage, state: MotionState, fit: Bool) -> CIImage {
        let width = image.extent.width
        let height = image.extent.height
        guard width > 0, height > 0 else { return image }
        let base = fit ? min(size.width / width, size.height / height) : 1
        let scale = base * max(0.001, state.transform.scale)
        let transform = CGAffineTransform(translationX: -image.extent.midX, y: -image.extent.midY)
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            .concatenating(CGAffineTransform(rotationAngle: -state.transform.rotation * .pi / 180))
            .concatenating(CGAffineTransform(
                translationX: size.width / 2 + state.transform.x * size.width,
                y: size.height / 2 - state.transform.y * size.height
            ))
        var placed = image.transformed(by: transform, highQualityDownsample: true)
        if state.opacity < 0.999 {
            placed = placed.applyingFilter("CIColorMatrix", parameters: [
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: max(0, state.opacity)),
            ])
        }
        return placed
    }

    private func atOrigin(_ image: CIImage) -> CIImage {
        let origin = image.extent.origin
        guard origin != .zero else { return image }
        return image.transformed(by: CGAffineTransform(translationX: -origin.x, y: -origin.y))
    }

    private func solid(_ color: RGBA) -> CIImage {
        CIImage(color: CIColor(red: color.r, green: color.g, blue: color.b, alpha: color.a)).cropped(to: canvasRect)
    }
}

extension ItemBlend {
    /// The Core Image filter for this blend, or nil for a plain "source over".
    var filterName: String? {
        switch self {
        case .normal: nil
        case .multiply: "CIMultiplyBlendMode"
        case .screen: "CIScreenBlendMode"
        case .overlay: "CIOverlayBlendMode"
        case .darken: "CIDarkenBlendMode"
        case .lighten: "CILightenBlendMode"
        case .colorDodge: "CIColorDodgeBlendMode"
        case .colorBurn: "CIColorBurnBlendMode"
        case .softLight: "CISoftLightBlendMode"
        case .hardLight: "CIHardLightBlendMode"
        case .difference: "CIDifferenceBlendMode"
        case .add: "CIAdditionCompositing"
        }
    }
}

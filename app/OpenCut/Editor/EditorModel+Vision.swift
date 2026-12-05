import CoreGraphics
import Foundation

/// Object cutout (042), auto reframe (043) and face blur (044). The analyses run on the device in
/// `visionTask`, show progress in the busy overlay and can be cancelled; each result is one undo step.
extension EditorModel {
    // MARK: Object cutout

    /// "Pessoas" or "Objeto"; also turns the cutout on.
    func setCutoutSubject(_ subject: CutoutSubject) {
        updateSelectedClip { clip in
            clip.removeBackground = true
            if subject == .people {
                clip.cutoutSubject = nil
                clip.cutoutPicks = nil
            } else {
                clip.cutoutSubject = subject
            }
        }
    }

    /// Closes the panel and waits for taps on the preview that pick the objects to keep.
    func startPickingCutout() {
        guard selectedClip != nil else { return }
        guard selectedLocalTime != nil else {
            toast = String(localized: "Leve o cursor até o clipe.")
            return
        }
        preview.pause()
        updateSelectedClip { clip in
            clip.removeBackground = true
            clip.cutoutSubject = .object
        }
        panel = nil
        cutoutPicking = true
    }

    func finishPickingCutout() {
        cutoutPicking = false
    }

    /// A tap that picks (or, next to an earlier pick, unpicks) an object; `point` is on the canvas, 0...1,
    /// top-left origin. Taps beside the picture are ignored so the user can tap again.
    func pickCutout(atCanvas point: CGPoint) {
        guard cutoutPicking, let clip = selectedClip, let state = selectedMotion else {
            cutoutPicking = false
            return
        }
        let fit = PictureMapping.fit(of: clip, canvasAspect: project.canvasAspect)
        guard let spot = Tracking.subjectPoint(tap: point, state: state, canvasAspect: project.canvasAspect,
                                               fitWidth: fit.width, fitHeight: fit.height, crop: clip.crop,
                                               rotationSteps: clip.rotationSteps, flipH: clip.flipH, flipV: clip.flipV)
        else {
            toast = String(localized: "Toque sobre a imagem do clipe.")
            return
        }
        updateSelectedClip { clip in
            let picks = Cutout.toggling(CutoutPoint(spot), in: clip.cutoutPicks ?? [])
            clip.cutoutPicks = picks.isEmpty ? nil : picks
        }
    }

    /// Keeps every object again.
    func clearCutoutPicks() {
        updateSelectedClip { $0.cutoutPicks = nil }
    }

    // MARK: Auto reframe

    /// Zooms the selected main video clip to fill the canvas and writes keyframes that follow its subject
    /// (faces first, else the most eye-catching area). Only when the clip's shape differs from the canvas.
    func autoReframeSelected() {
        guard visionTask == nil else { return }
        guard selectedClipIsMain, let clip = selectedClip, clip.media.kind == .video, !clip.isCompound else {
            toast = String(localized: "Selecione um clipe de vídeo da trilha principal.")
            return
        }
        let fit = PictureMapping.fit(of: clip, canvasAspect: project.canvasAspect)
        guard Reframe.needsReframe(fitWidth: fit.width, fitHeight: fit.height) else {
            toast = String(localized: "O clipe já tem o formato do quadro.")
            return
        }
        preview.pause()
        visionTask = Task { await runReframe(clip: clip) }
    }

    private func runReframe(clip: Clip) async {
        setBusy(String(localized: "Reenquadrando no dispositivo…"), progress: 0, cancellable: true)
        defer {
            setBusy(nil)
            visionTask = nil
        }
        do {
            let results = try await VisionSampler.sample(
                url: mediaURL(clip.media),
                times: PictureMapping.sampleTimes(start: clip.sourceStart, duration: clip.sourceDuration, rate: Reframe.rate),
                progress: { value in Task { @MainActor [weak self] in self?.setBusyProgress(value) } },
                analyse: { image in try VisionDetectors.reframe(in: image) })
            let samples = results.map { ReframeSample(time: $0.time, faces: $0.value.faces, salient: $0.value.salient) }
            applyReframe(samples, to: clip.id)
        } catch is CancellationError {
            toast = String(localized: "Cancelado.")
        } catch {
            toast = error.localizedDescription
        }
    }

    /// Turns the analysis of a main clip into its keyframes (one undo step). Separate from the analysis so
    /// it can be tested without Vision.
    func applyReframe(_ samples: [ReframeSample], to clipID: UUID) {
        guard let clip = project.clip(clipID) else { return }
        let slices = clip.speedSlices
        let keyframes = Reframe.keyframes(samples: samples, clip: clip, canvasAspect: project.canvasAspect,
                                          localTime: { Tracking.localTime(ofSourceOffset: $0 - clip.sourceStart, slices: slices) })
        guard !keyframes.isEmpty else {
            toast = String(localized: "Nenhum rosto ou objeto encontrado.")
            return
        }
        edit { project in project.updateClip(clipID) { $0.keyframes = keyframes } }
        toast = String(localized: "Reenquadrado: \(keyframes.count) keyframes criados.")
    }

    // MARK: Face blur

    /// Finds and follows the faces of the selected video clip, then hides them.
    func detectFaces() {
        guard visionTask == nil else { return }
        guard let clip = selectedClip, clip.media.kind == .video, !clip.isCompound else {
            toast = String(localized: "Selecione um clipe de vídeo.")
            return
        }
        preview.pause()
        visionTask = Task { await runFaceDetection(clip: clip) }
    }

    private func runFaceDetection(clip: Clip) async {
        setBusy(String(localized: "Procurando rostos no dispositivo…"), progress: 0, cancellable: true)
        defer {
            setBusy(nil)
            visionTask = nil
        }
        do {
            let results = try await VisionSampler.sample(
                url: mediaURL(clip.media),
                times: PictureMapping.sampleTimes(start: clip.sourceStart, duration: clip.sourceDuration, rate: Reframe.rate),
                progress: { value in Task { @MainActor [weak self] in self?.setBusyProgress(value) } },
                analyse: { image in try VisionDetectors.faces(in: image) })
            let frames = results.map { sample in (time: sample.time, rects: sample.value.map { rect in FaceRect(rect) }) }
            applyFaces(FaceTracking.associate(frames), to: clip.id)
        } catch is CancellationError {
            toast = String(localized: "Cancelado.")
        } catch {
            toast = error.localizedDescription
        }
    }

    /// Stores the faces found in a clip (one undo step), keeping its style and strength.
    func applyFaces(_ tracks: [FaceTrack], to clipID: UUID) {
        guard !tracks.isEmpty else {
            toast = String(localized: "Nenhum rosto encontrado.")
            return
        }
        edit { project in
            project.updateClip(clipID) { clip in
                var blur = clip.faceBlur ?? FaceBlur()
                blur.faces = tracks
                clip.faceBlur = blur
            }
        }
        toast = String(localized: "\(tracks.count) rosto(s) encontrado(s).")
    }

    func removeFaceBlur() {
        updateSelectedClip { $0.faceBlur = nil }
    }

    func setFace(_ id: UUID, on: Bool) {
        updateSelectedClip { clip in
            guard let index = clip.faceBlur?.faces.firstIndex(where: { $0.id == id }) else { return }
            clip.faceBlur?.faces[index].isOn = on
        }
    }

    /// Moves the playhead to where a face first shows (on the selected clip).
    func seekToFace(_ id: UUID) {
        guard let selection, let clip = selectedClip,
              let face = clip.faceBlur?.faces.first(where: { $0.id == id }), let sourceTime = face.firstTime
        else { return }
        let start: Double
        switch selection {
        case .clip(let clipID): start = project.start(ofClip: clipID) ?? 0
        case .overlay: start = selectedOverlay?.start ?? 0
        default: return
        }
        let local = Tracking.localTime(ofSourceOffset: sourceTime - clip.sourceStart, slices: clip.speedSlices)
        preview.pause()
        seek(start + min(local, clip.duration))
    }
}

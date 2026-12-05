import Foundation

/// Smooth slow motion (053): renders the selected video clip with frames made by the installed RIFE model
/// pack into a new file and puts it in place of the clip's media, slowed down, in one undo step.
extension EditorModel {
    /// The installed frame interpolation pack, if any.
    var interpolationModel: InstalledModel? {
        ModelPackStore.shared.installed(kind: .frameInterpolation)
    }

    /// Starts the render for the selected main or overlay video clip (`factor` 2, 4 or 8).
    func smoothSlowMotion(factor: Int) {
        guard slowMotionTask == nil, busy == nil else { return }
        let installed = interpolationModel
        if let problem = SlowMotionProblem.check(clip: selectedClip, factor: factor, hasModel: installed != nil) {
            toast = problem.message
            return
        }
        guard let clip = selectedClip, let installed else { return }
        preview.pause()
        slowMotionTask = Task { await runSlowMotion(clip: clip, factor: factor, model: installed) }
    }

    private func runSlowMotion(clip: Clip, factor: Int, model: InstalledModel) async {
        setBusy(String(localized: "Criando câmera lenta suave…"), progress: 0, cancellable: true)
        defer {
            setBusy(nil)
            slowMotionTask = nil
        }
        do {
            let ref = try await SlowMotionRenderer.render(
                mediaURL(clip.media), start: clip.sourceStart, duration: clip.sourceDuration, factor: factor,
                model: model, into: store.mediaFolder(for: project.id),
                progress: { value in Task { @MainActor [weak self] in self?.setBusyProgress(value) } })
            applySlowMotion(ref, factor: factor, to: clip.id)
        } catch is CancellationError {
            toast = String(localized: "Cancelado.")
        } catch {
            toast = error.localizedDescription
        }
    }

    /// Puts a rendered file in place of the clip's media (one undo step). Separate from the render so it can
    /// be tested without a model.
    func applySlowMotion(_ media: MediaRef, factor: Int, to clipID: UUID) {
        guard project.clip(clipID) != nil else { return }
        edit { $0.applySlowMotion(clipID, media: media, factor: factor) }
        toast = String(localized: "Câmera lenta suave: \(InterpolationPlan.speedLabel(factor: factor)).")
    }
}

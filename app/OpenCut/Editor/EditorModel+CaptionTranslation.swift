import Foundation

extension EditorModel {
    /// Puts translated caption texts in place of the originals: one undo step (Desfazer brings the
    /// original captions back).
    func applyCaptionTranslation(_ texts: [UUID: String]) {
        var count = 0
        edit { count = $0.replaceCaptionTexts(texts) }
        toast = count > 0 ? String(localized: "\(count) legendas traduzidas.") : String(localized: "Nenhuma legenda foi traduzida.")
    }

    /// Writes the captions, translated where `texts` has a translation, to a temporary `.srt`
    /// file named after the project and the language. The project does not change.
    func exportTranslatedSRT(_ texts: [UUID: String], language: String) -> URL? {
        let cues = project.translatedCaptionCues(texts)
        guard !cues.isEmpty else {
            toast = String(localized: "Não há legendas para exportar.")
            return nil
        }
        let base = project.name.isEmpty ? "legendas" : project.name.replacingOccurrences(of: "/", with: "-")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let url = folder.appendingPathComponent("\(base).\(language).srt")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try SRT.format(cues).write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            toast = error.localizedDescription
            return nil
        }
    }
}

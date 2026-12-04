import Foundation
import Observation

/// What the projects screen shows about a project without loading it.
struct ProjectSummary: Identifiable, Hashable, Sendable {
    let id: UUID
    var name: String
    var modified: Date
    var duration: Double
    var aspect: Double
    /// First visual media, for the thumbnail.
    var cover: MediaRef?
}

/// Projects on disk: `Documents/Projects/<id>/project.json` plus `Media/`. Exports go to
/// `Documents/Exports`, visible in the Files app.
@MainActor
@Observable
final class ProjectStore {
    private(set) var summaries: [ProjectSummary] = []
    /// Copied item and the project it came from, shared by every open editor.
    var clipboard: (content: ClipboardContent, source: UUID)?
    private(set) var loadError: String?
    /// Projects saved as templates, newest first.
    private(set) var templates: [ProjectSummary] = []
    /// Text styles the user saved (the built-in ones are `TextTemplate.builtIn`).
    private(set) var textTemplates: [TextTemplate] = []

    let documents: URL
    var projectsFolder: URL { documents.appendingPathComponent("Projects", isDirectory: true) }
    var exportsFolder: URL { documents.appendingPathComponent("Exports", isDirectory: true) }
    var templatesFolder: URL { documents.appendingPathComponent("Templates", isDirectory: true) }
    private var textTemplatesFile: URL { documents.appendingPathComponent("TextTemplates.json") }

    init(documents: URL? = nil) {
        self.documents = documents
            ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        reload()
        reloadTemplates()
    }

    func folder(for id: UUID) -> URL {
        projectsFolder.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    func mediaFolder(for id: UUID) -> URL {
        folder(for: id).appendingPathComponent("Media", isDirectory: true)
    }

    func mediaURL(project id: UUID, fileName: String) -> URL {
        mediaFolder(for: id).appendingPathComponent(fileName)
    }

    private func fileURL(for id: UUID) -> URL {
        folder(for: id).appendingPathComponent("project.json")
    }

    /// The previous good `project.json`, kept by `save` and used when the main file is damaged.
    private func backupURL(for id: UUID) -> URL {
        folder(for: id).appendingPathComponent("project.json.bak")
    }

    // MARK: Coding

    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    static func encode(_ project: Project) throws -> Data {
        try encoder.encode(project)
    }

    static func decode(_ data: Data) throws -> Project {
        try decoder.decode(Project.self, from: data)
    }

    /// Decodes a project file, refusing files made by a newer version (their content may not
    /// survive being read and written by this one).
    static func decodeChecked(_ data: Data) throws -> Project {
        if isNewer(data) { throw PackageError.newerVersion }
        return try decode(data)
    }

    static func isNewer(_ data: Data) -> Bool {
        ((try? decoder.decode(VersionProbe.self, from: data))?.version ?? 0) > Project.currentVersion
    }

    /// Reads the project in `folder`: `project.json`, or `project.json.bak` when the main file is
    /// missing, truncated or does not decode. A file from a newer version is never replaced by the backup.
    static func readProject(in folder: URL) throws -> (project: Project, fromBackup: Bool) {
        let main = folder.appendingPathComponent("project.json")
        let backup = folder.appendingPathComponent("project.json.bak")
        let firstError: Error
        do {
            return (try decodeChecked(Data(contentsOf: main)), false)
        } catch PackageError.newerVersion {
            throw PackageError.newerVersion
        } catch {
            firstError = error
        }
        guard let data = try? Data(contentsOf: backup), let project = try? decodeChecked(data) else { throw firstError }
        return (project, true)
    }

    // MARK: Listing

    func reload() {
        let manager = FileManager.default
        try? manager.createDirectory(at: projectsFolder, withIntermediateDirectories: true)
        let folders = (try? manager.contentsOfDirectory(at: projectsFolder, includingPropertiesForKeys: nil)) ?? []
        var result: [ProjectSummary] = []
        var failures = 0
        for folder in folders {
            let url = folder.appendingPathComponent("project.json")
            let backup = folder.appendingPathComponent("project.json.bak")
            guard manager.fileExists(atPath: url.path) || manager.fileExists(atPath: backup.path) else { continue }
            guard let (project, _) = try? Self.readProject(in: folder) else {
                failures += 1
                continue
            }
            result.append(Self.summary(of: project))
        }
        summaries = result.sorted { $0.modified > $1.modified }
        loadError = failures > 0 ? String(localized: "\(failures) projeto(s) não puderam ser lidos.") : nil
    }

    static func summary(of project: Project) -> ProjectSummary {
        let cover = project.clips.first?.media ?? project.overlays.compactMap(\.clip).first?.media
        return ProjectSummary(id: project.id, name: project.name, modified: project.modified,
                              duration: Timeline.duration(of: project), aspect: project.canvasAspect, cover: cover)
    }

    // MARK: Changes

    /// Loads a project, restoring `project.json` from the backup when the main file is damaged.
    func load(_ id: UUID) throws -> Project {
        let (project, fromBackup) = try Self.readProject(in: folder(for: id))
        if fromBackup { try? Self.encode(project).write(to: fileURL(for: id), options: .atomic) }
        return project
    }

    func save(_ project: Project) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: folder(for: project.id), withIntermediateDirectories: true)
        let url = fileURL(for: project.id)
        if let existing = try? Data(contentsOf: url) {
            // Never overwrite a file this version cannot read faithfully; keep the last good one as backup.
            if Self.isNewer(existing) { throw PackageError.newerVersion }
            if (try? Self.decode(existing)) != nil {
                let backup = backupURL(for: project.id)
                try? manager.removeItem(at: backup)
                try? manager.copyItem(at: url, to: backup)
            }
        }
        try Self.encode(project).write(to: url, options: .atomic)
        let summary = Self.summary(of: project)
        if let index = summaries.firstIndex(where: { $0.id == project.id }) {
            summaries[index] = summary
        } else {
            summaries.insert(summary, at: 0)
        }
        summaries.sort { $0.modified > $1.modified }
    }

    func create() throws -> Project {
        let count = summaries.count + 1
        let project = Project(name: String(localized: "Projeto \(count)"))
        try FileManager.default.createDirectory(at: mediaFolder(for: project.id), withIntermediateDirectories: true)
        try save(project)
        return project
    }

    func delete(_ id: UUID) {
        try? FileManager.default.removeItem(at: folder(for: id))
        summaries.removeAll { $0.id == id }
    }

    func rename(_ id: UUID, to name: String) {
        guard var project = try? load(id) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        project.name = trimmed
        project.modified = Date()
        try? save(project)
    }

    @discardableResult
    func duplicate(_ id: UUID) throws -> Project {
        var project = try load(id)
        let source = folder(for: id)
        project.id = UUID()
        project.name += String(localized: " (cópia)")
        project.created = Date()
        project.modified = Date()
        try FileManager.default.copyItem(at: source, to: folder(for: project.id))
        try save(project)
        return project
    }

    // MARK: Project templates

    /// Copies a project (with its media) into the templates folder, under its own name.
    @discardableResult
    func saveAsTemplate(_ id: UUID) throws -> ProjectSummary {
        let project = try load(id)
        let manager = FileManager.default
        let target = templatesFolder.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: templatesFolder, withIntermediateDirectories: true)
        try manager.copyItem(at: folder(for: id), to: target)
        try? manager.removeItem(at: target.appendingPathComponent("project.json.bak"))
        var template = project.copy(named: project.name)
        template.id = UUID(uuidString: target.lastPathComponent) ?? template.id
        try Self.encode(template).write(to: target.appendingPathComponent("project.json"), options: .atomic)
        reloadTemplates()
        return Self.summary(of: template)
    }

    /// Starts a new project from a template: a copy with a new identity, so the template never changes.
    @discardableResult
    func createFromTemplate(_ id: UUID) throws -> Project {
        let manager = FileManager.default
        let source = templatesFolder.appendingPathComponent(id.uuidString, isDirectory: true)
        let (template, _) = try Self.readProject(in: source)
        let project = template.copy(named: template.name)
        try manager.copyItem(at: source, to: folder(for: project.id))
        try? manager.removeItem(at: folder(for: project.id).appendingPathComponent("project.json.bak"))
        try save(project)
        return project
    }

    func deleteTemplate(_ id: UUID) {
        try? FileManager.default.removeItem(at: templatesFolder.appendingPathComponent(id.uuidString, isDirectory: true))
        templates.removeAll { $0.id == id }
    }

    func reloadTemplates() {
        let folders = (try? FileManager.default.contentsOfDirectory(at: templatesFolder, includingPropertiesForKeys: nil)) ?? []
        templates = folders.compactMap { try? Self.readProject(in: $0).project }
            .map(Self.summary(of:))
            .sorted { $0.modified > $1.modified }
        textTemplates = (try? Data(contentsOf: textTemplatesFile)).map(TextTemplateFile.decode) ?? []
    }

    func addTextTemplate(_ template: TextTemplate) {
        textTemplates.append(template)
        saveTextTemplates()
    }

    func deleteTextTemplate(_ id: String) {
        textTemplates.removeAll { $0.id == id }
        saveTextTemplates()
    }

    private func saveTextTemplates() {
        try? TextTemplateFile.encode(textTemplates).write(to: textTemplatesFile, options: .atomic)
    }

    // MARK: Packages

    /// The file type of an exported project: a folder with `project.json` and `Media/`.
    static let packageExtension = "opencutproj"

    /// Copies the project into a package in the temporary folder, ready to share.
    func exportPackage(_ id: UUID) throws -> URL {
        let project = try load(id)
        let manager = FileManager.default
        let safeName = project.name.components(separatedBy: CharacterSet(charactersIn: "/:\\")).joined(separator: "-")
        let folder = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let target = folder.appendingPathComponent("\(safeName).\(Self.packageExtension)", isDirectory: true)
        try manager.createDirectory(at: target, withIntermediateDirectories: true)
        try Self.encode(project).write(to: target.appendingPathComponent("project.json"))
        let media = target.appendingPathComponent("Media", isDirectory: true)
        try manager.createDirectory(at: media, withIntermediateDirectories: true)
        var used = Set(project.clips.map(\.media.fileName))
        used.formUnion(project.overlays.compactMap(\.clip?.media.fileName))
        used.formUnion(project.audio.map(\.media.fileName))
        for name in used {
            let source = mediaURL(project: id, fileName: name)
            guard manager.fileExists(atPath: source.path) else { continue }
            try manager.copyItem(at: source, to: media.appendingPathComponent(name))
        }
        return target
    }

    /// Adds an exported package as a new project (new identity, so it never overwrites one).
    @discardableResult
    func importPackage(_ url: URL) throws -> Project {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let manager = FileManager.default
        guard let data = try? Data(contentsOf: url.appendingPathComponent("project.json")) else {
            throw PackageError.notAProject
        }
        var project: Project
        do { project = try Self.decode(data) } catch { throw PackageError.notAProject }
        guard project.version <= Project.currentVersion else { throw PackageError.newerVersion }
        project.id = UUID()
        project.created = Date()
        project.modified = Date()
        let target = folder(for: project.id)
        try manager.createDirectory(at: target, withIntermediateDirectories: true)
        do {
            let media = url.appendingPathComponent("Media", isDirectory: true)
            if manager.fileExists(atPath: media.path) {
                try manager.copyItem(at: media, to: mediaFolder(for: project.id))
            } else {
                try manager.createDirectory(at: mediaFolder(for: project.id), withIntermediateDirectories: true)
            }
            try save(project)
        } catch {
            try? manager.removeItem(at: target)
            throw error
        }
        return project
    }

    /// Media files no longer used by the project, removed to free space. Files the clipboard still
    /// needs (copied or cut from this project) and the `Proxies` folder are kept; proxies of removed
    /// files are deleted with them.
    func removeUnusedMedia(of project: Project) {
        var used = Set(project.clips.map(\.media.fileName))
        used.formUnion(project.overlays.compactMap(\.clip?.media.fileName))
        used.formUnion(project.audio.map(\.media.fileName))
        if let entry = clipboard, entry.source == project.id {
            used.formUnion(entry.content.mediaFiles)
        }
        let manager = FileManager.default
        let folder = mediaFolder(for: project.id)
        let proxies = MediaProxy.folder(in: folder.appendingPathComponent("x"))
        let files = (try? manager.contentsOfDirectory(atPath: folder.path)) ?? []
        for file in files where !used.contains(file) && file != proxies.lastPathComponent {
            let url = folder.appendingPathComponent(file)
            try? manager.removeItem(at: url)
            try? manager.removeItem(at: MediaProxy.proxyURL(for: url))
        }
        // Proxies whose original is gone (an earlier session removed it).
        let names = Set((try? manager.contentsOfDirectory(atPath: folder.path)) ?? [])
        let originals = Set(names.map { ($0 as NSString).deletingPathExtension })
        for proxy in (try? manager.contentsOfDirectory(atPath: proxies.path)) ?? [] {
            if !originals.contains((proxy as NSString).deletingPathExtension) {
                try? manager.removeItem(at: proxies.appendingPathComponent(proxy))
            }
        }
    }
}

private struct VersionProbe: Decodable { var version: Int? }

enum PackageError: LocalizedError {
    case notAProject, newerVersion

    var errorDescription: String? {
        switch self {
        case .notAProject: "Este item não é um projeto do OpenCut."
        case .newerVersion: "Este projeto foi criado por uma versão mais nova do OpenCut."
        }
    }
}

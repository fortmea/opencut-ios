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

    let documents: URL
    var projectsFolder: URL { documents.appendingPathComponent("Projects", isDirectory: true) }
    var exportsFolder: URL { documents.appendingPathComponent("Exports", isDirectory: true) }

    init(documents: URL? = nil) {
        self.documents = documents
            ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        reload()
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

    // MARK: Listing

    func reload() {
        let manager = FileManager.default
        try? manager.createDirectory(at: projectsFolder, withIntermediateDirectories: true)
        let folders = (try? manager.contentsOfDirectory(at: projectsFolder, includingPropertiesForKeys: nil)) ?? []
        var result: [ProjectSummary] = []
        var failures = 0
        for folder in folders {
            let url = folder.appendingPathComponent("project.json")
            guard let data = try? Data(contentsOf: url) else { continue }
            guard let project = try? Self.decode(data) else {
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

    func load(_ id: UUID) throws -> Project {
        try Self.decode(Data(contentsOf: fileURL(for: id)))
    }

    func save(_ project: Project) throws {
        try FileManager.default.createDirectory(at: folder(for: project.id), withIntermediateDirectories: true)
        try Self.encode(project).write(to: fileURL(for: project.id), options: .atomic)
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

    /// Media files no longer used by the project, removed to free space.
    func removeUnusedMedia(of project: Project) {
        var used = Set(project.clips.map(\.media.fileName))
        used.formUnion(project.overlays.compactMap(\.clip?.media.fileName))
        used.formUnion(project.audio.map(\.media.fileName))
        let folder = mediaFolder(for: project.id)
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for file in files where !used.contains(file) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(file))
        }
    }
}

enum PackageError: LocalizedError {
    case notAProject, newerVersion

    var errorDescription: String? {
        switch self {
        case .notAProject: "Este item não é um projeto do OpenCut."
        case .newerVersion: "Este projeto foi criado por uma versão mais nova do OpenCut."
        }
    }
}

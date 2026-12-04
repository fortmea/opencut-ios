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
    /// The imported looks (name and file) the copied content uses, so a paste into another project can register them.
    var clipboardLUTs: [ImportedLUT] = []
    private(set) var loadError: String?
    /// Folders in `Projects` that could not be read, so they can be recovered or deleted.
    private(set) var unreadable: [UnreadableProject] = []
    /// Projects saved as templates, newest first.
    private(set) var templates: [ProjectSummary] = []
    /// Text styles the user saved (the built-in ones are `TextTemplate.builtIn`).
    private(set) var textTemplates: [TextTemplate] = []

    let documents: URL
    /// Where package exports are made (the temporary folder; tests use their own).
    var temporaryRoot: URL = FileManager.default.temporaryDirectory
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

    /// Decodes a project file; one written by an older schema is migrated to the current one.
    static func decode(_ data: Data) throws -> Project {
        var project = try decoder.decode(Project.self, from: data)
        ProjectMigration.migrate(&project)
        return project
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
        var broken: [UnreadableProject] = []
        for folder in folders {
            var isDirectory: ObjCBool = false
            guard manager.fileExists(atPath: folder.path, isDirectory: &isDirectory), isDirectory.boolValue else { continue }
            let hasMedia = manager.fileExists(atPath: folder.appendingPathComponent("Media").path)
            let hasFile = manager.fileExists(atPath: folder.appendingPathComponent("project.json").path)
                || manager.fileExists(atPath: folder.appendingPathComponent("project.json.bak").path)
            guard hasFile || hasMedia else { continue }
            do {
                result.append(Self.summary(of: try Self.readProject(in: folder).project))
            } catch {
                let reason: UnreadableProject.Reason
                if case PackageError.newerVersion = error { reason = .newer } else { reason = hasFile ? .damaged : .missingFile }
                broken.append(UnreadableProject(folderName: folder.lastPathComponent, reason: reason, hasMedia: hasMedia))
            }
        }
        summaries = result.sorted { $0.modified > $1.modified }
        unreadable = broken.sorted { $0.folderName < $1.folderName }
        updateLoadError()
    }

    private func updateLoadError() {
        loadError = unreadable.isEmpty ? nil : String(localized: "\(unreadable.count) projeto(s) não puderam ser lidos.")
    }

    static func summary(of project: Project) -> ProjectSummary {
        let cover = project.clips.lazy.flatMap(\.mediaRefs).first ?? project.overlays.compactMap(\.clip).first?.media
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

    /// Deletes the project's folder; the list changes only when the folder is really gone.
    func delete(_ id: UUID) throws {
        try removeFolder(folder(for: id))
        summaries.removeAll { $0.id == id }
    }

    private func removeFolder(_ url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try FileManager.default.removeItem(at: url)
    }

    func rename(_ id: UUID, to name: String) throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var project = try load(id)
        project.name = trimmed
        project.modified = Date()
        try save(project)
    }

    /// Copies the project under a new identity. Only the media the project uses is copied (not the
    /// proxies, which are made again, nor files nothing refers to); a failure leaves no half copy.
    @discardableResult
    func duplicate(_ id: UUID) throws -> Project {
        var project = try load(id)
        let manager = FileManager.default
        let usedFiles = Self.usedMedia(of: project)
        project.id = UUID()
        project.name += String(localized: " (cópia)")
        project.created = Date()
        project.modified = Date()
        let target = folder(for: project.id)
        do {
            try manager.createDirectory(at: mediaFolder(for: project.id), withIntermediateDirectories: true)
            for name in usedFiles {
                let source = mediaURL(project: id, fileName: name)
                guard manager.fileExists(atPath: source.path) else { continue }
                try manager.copyItem(at: source, to: mediaURL(project: project.id, fileName: name))
            }
            try save(project)
        } catch {
            try? manager.removeItem(at: target)
            summaries.removeAll { $0.id == project.id }
            throw error
        }
        return project
    }

    static func usedMedia(of project: Project) -> Set<String> {
        var used = Set(project.clips.flatMap(\.mediaRefs).map(\.fileName))
        used.formUnion(project.overlays.compactMap(\.clip?.media.fileName))
        used.formUnion(project.audio.map(\.media.fileName))
        used.remove("")  // gap clips have no file
        used.formUnion((project.luts ?? []).map(\.id))
        return used
    }

    // MARK: Unreadable projects

    func deleteUnreadable(_ item: UnreadableProject) throws {
        try removeFolder(projectsFolder.appendingPathComponent(item.folderName, isDirectory: true))
        unreadable.removeAll { $0.id == item.id }
        updateLoadError()
    }

    /// Rebuilds a project from the media files left in an unreadable folder: videos and photos become
    /// clips on the main track, in name order. The damaged file is kept aside as `project.json.damaged`.
    @discardableResult
    func recover(_ item: UnreadableProject) async throws -> Project {
        guard item.canRecover, let id = UUID(uuidString: item.folderName) else { throw PackageError.notAProject }
        let media = mediaFolder(for: id)
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: media.path)) ?? [])
            .filter { !$0.hasPrefix(".") }
            .sorted()
        var project = Project(name: String(localized: "Projeto recuperado"))
        project.id = id
        for name in names {
            let url = media.appendingPathComponent(name)
            guard let kind = MediaImporter.kind(of: url), kind != .audio,
                  let ref = try? await MediaImporter.probe(url, kind: kind) else { continue }
            project.clips.append(EditorModel.clip(for: ref))
        }
        guard !project.clips.isEmpty else { throw PackageError.nothingToRecover }
        let manager = FileManager.default
        let json = fileURL(for: id)
        if manager.fileExists(atPath: json.path) {
            let aside = folder(for: id).appendingPathComponent("project.json.damaged")
            try? manager.removeItem(at: aside)
            try? manager.moveItem(at: json, to: aside)
        }
        try? manager.removeItem(at: backupURL(for: id))
        try save(project)
        unreadable.removeAll { $0.id == item.id }
        updateLoadError()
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
    nonisolated static let packageExtension = "opencutproj"

    /// Copies the project into a package in the temporary folder, ready to share.
    func exportPackage(_ id: UUID) throws -> URL {
        try exportPackageReport(id).url
    }

    /// Like `exportPackage`, and says which media files the project uses but could not be found
    /// (the package is made without them). A failed export leaves nothing in the temporary folder.
    func exportPackageReport(_ id: UUID) throws -> PackageExport {
        let project = try load(id)
        let manager = FileManager.default
        let safeName = project.name.components(separatedBy: CharacterSet(charactersIn: "/:\\")).joined(separator: "-")
        let folder = temporaryRoot.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let target = folder.appendingPathComponent("\(safeName).\(Self.packageExtension)", isDirectory: true)
        var missing: [String] = []
        do {
            try manager.createDirectory(at: target, withIntermediateDirectories: true)
            try Self.encode(project).write(to: target.appendingPathComponent("project.json"))
            let media = target.appendingPathComponent("Media", isDirectory: true)
            try manager.createDirectory(at: media, withIntermediateDirectories: true)
            for name in Self.usedMedia(of: project).sorted() {
                let source = mediaURL(project: id, fileName: name)
                guard manager.fileExists(atPath: source.path) else {
                    missing.append(name)
                    continue
                }
                try manager.copyItem(at: source, to: media.appendingPathComponent(name))
            }
        } catch {
            try? manager.removeItem(at: folder)
            throw error
        }
        return PackageExport(url: target, missing: missing)
    }

    /// Removes what package exports and other work left in the temporary folder: package folders,
    /// caption sound and voice-over takes. Called after the share sheet closes and at launch.
    nonisolated static func cleanTemporaryFiles(in root: URL = FileManager.default.temporaryDirectory) {
        let manager = FileManager.default
        for entry in (try? manager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [] {
            let name = entry.lastPathComponent
            if name.hasPrefix("captions-") || name.hasPrefix("voice-") {
                try? manager.removeItem(at: entry)
                continue
            }
            // A package export is `<uuid>/<name>.opencutproj`.
            guard UUID(uuidString: name) != nil else { continue }
            let children = (try? manager.contentsOfDirectory(atPath: entry.path)) ?? []
            if children.contains(where: { $0.hasSuffix(".\(packageExtension)") }) {
                try? manager.removeItem(at: entry)
            }
        }
    }

    /// Deletes the temporary folder that holds an exported package (`url` is the package itself).
    nonisolated static func discardExport(_ url: URL) {
        let parent = url.deletingLastPathComponent()
        guard UUID(uuidString: parent.lastPathComponent) != nil else { return }
        try? FileManager.default.removeItem(at: parent)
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
        do { project = try Self.decodeChecked(data) } catch PackageError.newerVersion { throw PackageError.newerVersion } catch { throw PackageError.notAProject }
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
        var used = Set(project.clips.flatMap(\.mediaRefs).map(\.fileName))
        used.formUnion(project.overlays.compactMap(\.clip?.media.fileName))
        used.formUnion(project.audio.map(\.media.fileName))
        used.formUnion((project.luts ?? []).map(\.id))
        if let entry = clipboard, entry.source == project.id {
            used.formUnion(entry.content.mediaFiles)
            used.formUnion(entry.content.lutIDs)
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
    case notAProject, newerVersion, nothingToRecover

    var errorDescription: String? {
        switch self {
        case .notAProject: "Este item não é um projeto do OpenCut."
        case .newerVersion: "Este projeto foi criado por uma versão mais nova do OpenCut."
        case .nothingToRecover: "Não há mídia para recuperar neste projeto."
        }
    }
}

/// A project folder that cannot be opened. The projects screen lists it so it can be recovered or deleted.
struct UnreadableProject: Identifiable, Hashable, Sendable {
    enum Reason: Sendable { case damaged, missingFile, newer }

    let folderName: String
    let reason: Reason
    /// Whether the folder still has a `Media` folder.
    let hasMedia: Bool

    var id: String { folderName }

    /// Recovery rebuilds the project from its media; a file from a newer version is left alone (it
    /// is fine, just not readable here) and a folder that is not named after a project id has no identity.
    var canRecover: Bool { reason != .newer && hasMedia && UUID(uuidString: folderName) != nil }
}

/// The result of exporting a project package.
struct PackageExport: Sendable {
    let url: URL
    /// Media files the project uses that were not found, left out of the package.
    let missing: [String]
}

import Foundation
import Observation
import SitePack

/// Installed site packs (spec §8 step 1). Each lives in its own folder in Application Support:
///
///     Packs/<site id>-<sha8>/pack/…        the pack's files, as imported
///     Packs/<site id>-<sha8>/checks.json   ticks from the render preview
///     Packs/<site id>-<sha8>/areas.json    parks, water and busy areas from the base map
///
/// A blocked pack is installed too, so its validation report can be read, but it can't be active.
@Observable
final class PackStore {
    struct Installed: Identifiable {
        /// The folder name.
        let id: String
        let folder: URL
        let siteID: String
        let name: String
        let sha256: String
        let report: ValidationReport
        let pack: SitePack?
        var checks: ImageChecks
        var areas: AreaSet?

        var isUsable: Bool { pack != nil }
        var packURL: URL { folder.appending(path: "pack") }
        var imageSpecs: [JunctionImageSpec] { pack.map(JunctionImagePlan.specs(for:)) ?? [] }
        /// The overview's bubbles, one per stage of the walk they appear in.
        var stageBubbleSpecs: [JunctionImageSpec] { pack.map(JunctionImagePlan.stageBubbles(for:)) ?? [] }
    }

    struct ImportError: LocalizedError {
        var errorDescription: String?
    }

    private(set) var installed: [Installed] = []
    private(set) var activeID: String?
    let root: URL

    private static let activeKey = "wayfarer.activePack"

    init(root: URL = URL.applicationSupportDirectory.appending(path: "Packs")) {
        self.root = root
        activeID = UserDefaults.standard.string(forKey: Self.activeKey)
        reload()
    }

    var active: Installed? { installed.first { $0.id == activeID && $0.isUsable } }

    func reload() {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        installed = names.sorted().compactMap { load(folder: root.appending(path: $0)) }
        if active == nil, let first = installed.first(where: \.isUsable), activeID == nil { activate(first.id) }
    }

    func activate(_ id: String) {
        guard installed.contains(where: { $0.id == id && $0.isUsable }) else { return }
        activeID = id
        UserDefaults.standard.set(id, forKey: Self.activeKey)
    }

    func remove(_ id: String) {
        guard let item = installed.first(where: { $0.id == id }) else { return }
        try? FileManager.default.removeItem(at: item.folder)
        if activeID == id {
            activeID = nil
            UserDefaults.standard.removeObject(forKey: Self.activeKey)
        }
        reload()
    }

    // MARK: Install

    /// Installs a pack from a folder or a zip the researcher picked (a security-scoped URL).
    @discardableResult
    func install(from url: URL) throws -> Installed {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let isFolder = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
        let files: [String: Data]
        if isFolder {
            files = try SitePackLoader.readFiles(in: url)
        } else {
            do {
                files = try ZipReader.files(in: Data(contentsOf: url))
            } catch let error as ZipReader.ZipError {
                throw ImportError(errorDescription: "\(url.lastPathComponent) can't be opened: \(error.reason)")
            }
        }
        return try install(files: files, fallbackName: url.deletingPathExtension().lastPathComponent)
    }

    /// Installs a pack bundled with the app: `oslo-dev`, or a broken one such as `broken/no-main`.
    @discardableResult
    func installBundled(_ name: String) throws -> Installed {
        guard let url = Bundle.main.url(forResource: "SitePacks/\(name)", withExtension: nil) else {
            throw ImportError(errorDescription: "No bundled pack named \(name)")
        }
        return try install(files: SitePackLoader.readFiles(in: url), fallbackName: name.replacingOccurrences(of: "/", with: "-"))
    }

    @discardableResult
    func install(files: [String: Data], fallbackName: String) throws -> Installed {
        guard !files.isEmpty else { throw ImportError(errorDescription: "The pack is empty") }
        let (pack, _) = SitePackLoader.load(files: files)
        let sha = SitePackLoader.sha256(files)
        let siteID = pack?.config.id ?? (try? JSONDecoder().decode(SiteConfig.self, from: files["site.json"] ?? Data()))?.id ?? fallbackName
        let id = "\(siteID)-\(sha.prefix(8))"
        let folder = root.appending(path: id)
        let packFolder = folder.appending(path: "pack")
        // Same pack again: keep its ticks and areas, rewrite the files.
        try? FileManager.default.removeItem(at: packFolder)
        for (path, data) in files {
            let url = packFolder.appending(path: path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        }
        reload()
        guard let item = installed.first(where: { $0.id == id }) else {
            throw ImportError(errorDescription: "The pack could not be read back")
        }
        if item.isUsable && active == nil { activate(id) }
        return item
    }

    // MARK: Per-pack files

    func saveChecks(_ checks: ImageChecks, for id: String) {
        guard let i = installed.firstIndex(where: { $0.id == id }) else { return }
        installed[i].checks = checks
        try? JSONEncoder().encode(checks).write(to: installed[i].folder.appending(path: "checks.json"), options: .atomic)
    }

    func saveAreas(_ areas: AreaSet, for id: String) {
        guard let i = installed.firstIndex(where: { $0.id == id }) else { return }
        installed[i].areas = areas
        try? JSONEncoder().encode(areas).write(to: installed[i].folder.appending(path: "areas.json"), options: .atomic)
    }

    private func load(folder: URL) -> Installed? {
        guard let (pack, report) = try? SitePackLoader.load(folder: folder.appending(path: "pack")),
              let files = try? SitePackLoader.readFiles(in: folder.appending(path: "pack")) else { return nil }
        let sha = pack?.sha256 ?? SitePackLoader.sha256(files)
        // A blocked pack has no SitePack, but its site.json usually still names it.
        let config = pack?.config ?? (try? JSONDecoder().decode(SiteConfig.self, from: files["site.json"] ?? Data()))
        let checks = (try? JSONDecoder().decode(ImageChecks.self, from: Data(contentsOf: folder.appending(path: "checks.json"))))
            .flatMap { $0.packSHA256 == sha ? $0 : nil } ?? ImageChecks(packSHA256: sha)
        let areas = (try? JSONDecoder().decode(AreaSet.self, from: Data(contentsOf: folder.appending(path: "areas.json"))))
            .flatMap { $0.packSHA256 == sha ? $0 : nil }
        return Installed(id: folder.lastPathComponent, folder: folder, siteID: config?.id ?? folder.lastPathComponent,
                         name: config?.name ?? folder.lastPathComponent, sha256: sha, report: report, pack: pack,
                         checks: checks, areas: areas)
    }
}

import Foundation
import Observation
import SitePack
import UIKit

/// Renders every junction's images at import and keeps them in the App Group, keyed by the pack's
/// SHA-256, so the widget can read the lock-screen image too (spec §6.3):
///
///     Images/<packSHA>/<leg>-<DP>-{bubble,strip,lock}.png
///     Images/<packSHA>/manifest.json   which images have real imagery
@Observable
final class JunctionImageStore {
    struct Entry: Codable, Equatable {
        var imagery: Bool
        var override: Bool
        var note: String?
    }

    /// Pixel sizes. The bubble uses the pack's `snapshot.size_px`; the strip is the full width
    /// of a phone screen; the lock image is half the bubble until spike #2 sets the largest size
    /// a Live Activity shows.
    static func size(_ variant: ImageVariant, settings: SiteSettings) -> CGSize {
        let s = CGFloat(settings.snapshot.size_px)
        switch variant {
        case .bubble: return CGSize(width: s, height: s)
        case .strip: return CGSize(width: s * 2, height: s * 0.8)
        case .lock: return CGSize(width: s / 2, height: s / 2)
        }
    }

    private(set) var progress: Double?
    private(set) var current: String?
    private(set) var lastError: String?
    /// Bumped after a render, so views reload their images.
    private(set) var generation = 0

    var renderer: any JunctionRenderer = MapKitSnapshotRenderer()

    static var root: URL {
        AppGroup.imagesURL ?? URL.applicationSupportDirectory.appending(path: "Images")
    }

    func folder(for sha: String) -> URL { Self.root.appending(path: sha) }

    func url(for spec: JunctionImageSpec, variant: ImageVariant, sha: String) -> URL {
        folder(for: sha).appending(path: spec.fileName(variant))
    }

    func image(for spec: JunctionImageSpec, variant: ImageVariant, sha: String) -> UIImage? {
        UIImage(contentsOfFile: url(for: spec, variant: variant, sha: sha).path)
    }

    @ObservationIgnored private let cache = NSCache<NSString, UIImage>()

    /// An image by junction key (`A-out-DP3`), cached: participant views redraw often.
    func image(key: String, variant: ImageVariant, sha: String) -> UIImage? {
        let name = "\(key)-\(variant.rawValue).png"
        let id = "\(sha)/\(name)\(generation)" as NSString
        if let hit = cache.object(forKey: id) { return hit }
        guard let image = UIImage(contentsOfFile: folder(for: sha).appending(path: name).path) else { return nil }
        cache.setObject(image, forKey: id)
        return image
    }

    func manifest(sha: String) -> [String: Entry] {
        (try? JSONDecoder().decode([String: Entry].self, from: Data(contentsOf: folder(for: sha).appending(path: "manifest.json")))) ?? [:]
    }

    /// Junctions with every image: their three variants and their overview bubble in every stage.
    func renderedCount(for item: PackStore.Installed) -> Int {
        let stages = Dictionary(grouping: item.stageBubbleSpecs, by: \.junction)
        func exists(_ spec: JunctionImageSpec) -> Bool {
            spec.variants.allSatisfy { FileManager.default.fileExists(atPath: url(for: spec, variant: $0, sha: item.sha256).path) }
        }
        return item.imageSpecs.filter { exists($0) && (stages[$0.junction] ?? []).allSatisfy(exists) }.count
    }

    func status(for item: PackStore.Installed) -> String {
        if progress != nil, current?.hasPrefix(item.sha256) == true { return "Rendering…" }
        let total = item.imageSpecs.count, done = renderedCount(for: item)
        guard done > 0 else { return "Not rendered" }
        // Junctions with any image short of imagery.
        let plain = Set(manifest(sha: item.sha256).filter { !$0.value.imagery }.keys.map { $0.split(separator: "@")[0] }).count
        return plain > 0 ? "\(done) of \(total), \(plain) without imagery" : "\(done) of \(total)"
    }

    var isRendering: Bool { progress != nil }

    /// Renders every junction of a pack. Each one is a square snapshot (bubble and lock) and a
    /// wide one (strip), unless the pack overrides it; then the overview's bubbles, one square
    /// snapshot per stage, looking the overview camera's way.
    func render(_ item: PackStore.Installed) async {
        guard let pack = item.pack, !isRendering else { return }
        let specs = JunctionImagePlan.specs(for: pack) + JunctionImagePlan.stageBubbles(for: pack)
        let folder = folder(for: item.sha256)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var manifest: [String: Entry] = [:]
        progress = 0
        lastError = nil
        for (i, spec) in specs.enumerated() {
            current = "\(item.sha256)/\(spec.key)"
            do {
                manifest[spec.key] = try await render(spec, item: item, settings: pack.settings)
            } catch {
                lastError = "\(spec.key): \(error.localizedDescription)"
            }
            progress = Double(i + 1) / Double(specs.count)
        }
        try? JSONEncoder().encode(manifest).write(to: folder.appending(path: "manifest.json"), options: .atomic)
        progress = nil
        current = nil
        generation += 1
    }

    private func render(_ spec: JunctionImageSpec, item: PackStore.Installed, settings: SiteSettings) async throws -> Entry {
        // A hand-made override replaces snapshot and overlay.
        if let override = UIImage(contentsOfFile: item.packURL.appending(path: spec.overridePath).path) {
            for variant in spec.variants {
                var image = OverlayPainter.fill(override, size: Self.size(variant, settings: settings))
                if variant == .bubble { image = OverlayPainter.circle(image) }
                try write(image, spec: spec, variant: variant, sha: item.sha256)
            }
            return Entry(imagery: true, override: true)
        }
        let square = try await base(spec, size: Self.size(.bubble, settings: settings))
        guard spec.variants.contains(.strip) else {
            try write(OverlayPainter.circle(OverlayPainter.paint(square, spec: spec, variant: .bubble)), spec: spec, variant: .bubble, sha: item.sha256)
            return Entry(imagery: square.imagery, override: false, note: square.note)
        }
        let wide = try await base(spec, size: Self.size(.strip, settings: settings))
        try write(OverlayPainter.circle(OverlayPainter.paint(square, spec: spec, variant: .bubble)), spec: spec, variant: .bubble, sha: item.sha256)
        try write(OverlayPainter.paint(wide, spec: spec, variant: .strip), spec: spec, variant: .strip, sha: item.sha256)
        let lockScale = Self.size(.lock, settings: settings).width / square.image.size.width
        try write(OverlayPainter.paint(square, spec: spec, variant: .lock, scale: lockScale), spec: spec, variant: .lock, sha: item.sha256)
        return Entry(imagery: square.imagery && wide.imagery, override: false, note: square.note ?? wide.note)
    }

    /// Tries the renderer. With no imagery, the junction is drawn on the site's base map, so it
    /// still shows its streets; if even that fails, on the plain backdrop, so the overlay can be checked.
    private func base(_ spec: JunctionImageSpec, size: CGSize) async throws -> RenderedBase {
        var reason: String
        do {
            return try await renderer.base(for: spec, size: size)
        } catch {
            reason = error.localizedDescription
        }
        if !(renderer is MapboxBackdropRenderer) {
            do {
                return try await MapboxBackdropRenderer(reason: reason).base(for: spec, size: size)
            } catch {
                reason += "; \(error.localizedDescription)"
            }
        }
        return try await PlainBackdropRenderer(reason: reason).base(for: spec, size: size)
    }

    private func write(_ image: UIImage, spec: JunctionImageSpec, variant: ImageVariant, sha: String) throws {
        guard let data = image.pngData() else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: url(for: spec, variant: variant, sha: sha), options: .atomic)
    }
}

import Foundation
import Observation
import SitePack
import UIKit

/// Renders every junction's images at import and keeps them in the App Group, keyed by the pack's
/// SHA-256, so the widget can read the lock-screen image too (spec §6.3):
///
///     Images/<packSHA>/<leg>-<DP>-{bubble,strip,lock}.png
///     Images/<packSHA>/manifest.json   where each junction's pictures came from
///
/// Pictures come down the same `SnapshotChain` as the overview's windows: Flyover, then Mapbox
/// Satellite, then the base map, then the plain backdrop.
@Observable
final class JunctionImageStore {
    struct Entry: Codable, Equatable {
        /// The worse of the junction's two snapshots (square and wide); nil for an override, and
        /// in manifests written before the shared chain, whose images are rendered again.
        var source: SnapshotSource?
        var override: Bool
        var note: String?

        var imagery: Bool { override || source?.isImagery == true }
        /// Rendered by the current chain, or replaced by hand.
        var isCurrent: Bool { override || source != nil }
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

    @ObservationIgnored let snapshots: SnapshotChain

    init(snapshots: SnapshotChain) {
        self.snapshots = snapshots
    }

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

    /// Junctions with every image, rendered by the current chain.
    func renderedCount(for item: PackStore.Installed) -> Int {
        let manifest = manifest(sha: item.sha256)
        return item.imageSpecs.filter { spec in
            manifest[spec.key]?.isCurrent == true
                && spec.variants.allSatisfy { FileManager.default.fileExists(atPath: url(for: spec, variant: $0, sha: item.sha256).path) }
        }.count
    }

    /// How many junctions are rendered, and from what where it isn't Flyover.
    func status(for item: PackStore.Installed) -> String {
        if progress != nil, current?.hasPrefix(item.sha256) == true { return "Rendering…" }
        let total = item.imageSpecs.count, done = renderedCount(for: item)
        guard done > 0 else { return "Not rendered" }
        let entries = manifest(sha: item.sha256).values.filter { $0.isCurrent && !$0.override }
        let fallbacks = SnapshotSource.allCases.dropFirst().compactMap { source -> String? in
            let n = entries.filter { $0.source == source }.count
            guard n > 0 else { return nil }
            switch source {
            case .flyover: return nil
            case .satellite: return "\(n) from Mapbox Satellite"
            case .baseMap: return "\(n) on the base map"
            case .plain: return "\(n) without imagery"
            }
        }
        return (["\(done) of \(total)"] + fallbacks).joined(separator: ", ")
    }

    var isRendering: Bool { progress != nil }

    /// Renders every junction of a pack. Each one is a square snapshot (bubble and lock) and a
    /// wide one (strip), unless the pack overrides it. The overview's imagery is taken while
    /// walking, one picture per stage (`StageImagery`).
    func render(_ item: PackStore.Installed) async {
        guard let pack = item.pack, !isRendering else { return }
        let specs = JunctionImagePlan.specs(for: pack)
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
            return Entry(source: nil, override: true)
        }
        let square = try await base(spec, size: Self.size(.bubble, settings: settings))
        guard spec.variants.contains(.strip) else {
            try write(OverlayPainter.circle(OverlayPainter.paint(square, spec: spec, variant: .bubble)), spec: spec, variant: .bubble, sha: item.sha256)
            return Entry(source: square.source, override: false, note: square.note)
        }
        let wide = try await base(spec, size: Self.size(.strip, settings: settings))
        try write(OverlayPainter.circle(OverlayPainter.paint(square, spec: spec, variant: .bubble)), spec: spec, variant: .bubble, sha: item.sha256)
        try write(OverlayPainter.paint(wide, spec: spec, variant: .strip), spec: spec, variant: .strip, sha: item.sha256)
        let lockScale = Self.size(.lock, settings: settings).width / square.image.size.width
        try write(OverlayPainter.paint(square, spec: spec, variant: .lock, scale: lockScale), spec: spec, variant: .lock, sha: item.sha256)
        return Entry(source: max(square.source, wide.source), override: false, note: square.note ?? wide.note)
    }

    /// The junction from its camera, down the whole chain: without imagery it is drawn on the
    /// site's base map, so it still shows its streets, and failing that on the plain backdrop, so
    /// the overlay can be checked.
    func base(_ spec: JunctionImageSpec, size: CGSize) async throws -> GroundSnapshot {
        try await snapshots.take(SnapshotCamera(junction: spec, size: size), through: .plain)
    }

    private func write(_ image: UIImage, spec: JunctionImageSpec, variant: ImageVariant, sha: String) throws {
        guard let data = image.pngData() else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: url(for: spec, variant: variant, sha: sha), options: .atomic)
    }
}

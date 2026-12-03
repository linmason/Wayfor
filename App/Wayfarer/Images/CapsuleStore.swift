import CryptoKit
import Foundation
import GeoKit
import Observation
import os
import ParticipantPlan
import SitePack
import UIKit

/// The overview's capsule pictures (Mason, 3 Dec). They're rendered when needed rather than at
/// import, since which turns fuse depends on where the overview puts them. At each reframe the
/// overview asks for the capsules it shows now and those it expects after the next turn; this
/// renders them in that order, one at a time, drops requests nobody wants any more, and keeps each
/// capsule's picture in memory and on disk. A picture made from a slightly different camera is
/// reused while it still covers the capsule sharply (`CapsulePlan.Render.reusable(for:)`), so one
/// fetched ahead serves when its stage comes. Rendering goes through the junction images' chain:
/// Flyover, then the base map, then the plain backdrop.
@Observable
final class CapsuleStore {
    /// A rendered capsule and how it maps the ground at its centre (pixels), so the overview can
    /// bend it onto the map exactly, whichever renderer made it.
    struct Picture {
        let image: UIImage
        /// What it was made for; `made.centre` is the ground at `centre`.
        let made: CapsulePlan.Render
        let centre: CGPoint
        let east: CGVector
        let north: CGVector
    }

    /// Bumped when a picture is ready, so the overview redraws.
    private(set) var generation = 0

    @ObservationIgnored private let images: JunctionImageStore
    @ObservationIgnored private let memory = NSCache<NSString, Box>()
    @ObservationIgnored private var queue: [Job] = []
    @ObservationIgnored private var running = false
    @ObservationIgnored private let log = Logger(subsystem: "com.linmason.wayfor", category: "capsules")

    /// Pixels per point in a capsule picture.
    static let pixelScale: Double = 2
    /// Bumped when capsules are drawn differently, so older pictures on disk aren't reused.
    static let version = 2

    private struct Job {
        let render: CapsulePlan.Render
        let leg: RouteLeg
        let settings: SiteSettings
        let sha: String
    }

    private final class Box {
        let picture: Picture
        init(_ picture: Picture) { self.picture = picture }
    }

    init(images: JunctionImageStore) {
        self.images = images
        memory.countLimit = 24
    }

    /// The picture for a capsule, from memory or disk; nil until one that serves it is rendered.
    func picture(_ render: CapsulePlan.Render, sha: String) -> Picture? {
        let id = "\(sha)/\(render.key)" as NSString
        let found: Picture
        if let hit = memory.object(forKey: id) {
            found = hit.picture
        } else {
            guard let loaded = load(render, sha: sha) else { return nil }
            memory.setObject(Box(loaded), forKey: id)
            found = loaded
        }
        return found.made.reusable(for: render) ? found : nil
    }

    /// The capsules wanted now, then those wanted soon. Anything else still waiting is dropped.
    func want(now: [CapsulePlan.Render], soon: [CapsulePlan.Render], leg: RouteLeg, settings: SiteSettings, sha: String) {
        var seen = Set<String>()
        queue = (now + soon)
            .filter { seen.insert($0.key).inserted && picture($0, sha: sha) == nil }
            .map { Job(render: $0, leg: leg, settings: settings, sha: sha) }
        run()
    }

    private func run() {
        guard !running, !queue.isEmpty else { return }
        running = true
        let job = queue.removeFirst()
        Task { @MainActor in
            defer {
                running = false
                run()
            }
            guard picture(job.render, sha: job.sha) == nil else { return }
            do {
                let made = try await render(job)
                memory.setObject(Box(made), forKey: "\(job.sha)/\(job.render.key)" as NSString)
                save(made, job.render, sha: job.sha)
                generation += 1
            } catch {
                log.error("capsule \(job.render.key, privacy: .public): \(String(describing: error), privacy: .public)")
            }
        }
    }

    private struct NoSpec: Error {}

    private func render(_ job: Job) async throws -> Picture {
        let scale = Self.pixelScale
        guard var spec = CapsulePlan.imageSpec(job.render, leg: job.leg, settings: job.settings, pixelScale: scale) else { throw NoSpec() }
        let size = CGSize(width: job.render.width * scale, height: job.render.height * scale)
        let wanted = job.render.scale * scale
        var made = try await measure(images.base(spec, size: size), spec: spec)
        // Flyover's camera isn't Mapbox's: if the picture came out at another scale, it may not
        // cover the capsule, so take it once more from the distance that gives the right one.
        let off = made.scale / wanted
        if off < 0.9 || off > 1.1 {
            spec.distance_m *= off
            made = try await measure(images.base(spec, size: size), spec: spec)
        }
        let c = made.centre
        return Picture(image: OverlayPainter.paint(made.base, spec: spec, variant: .strip), made: job.render, centre: c,
                       east: made.east, north: made.north)
    }

    /// Where the capsule's centre landed in a base picture, and how far a metre east and north go there.
    private func measure(_ base: RenderedBase, spec: JunctionImageSpec) -> (base: RenderedBase, centre: CGPoint, east: CGVector, north: CGVector, scale: Double) {
        let c = base.project(spec.center)
        let e = base.project(Geo.destination(from: spec.center, bearing: 90, distance: 5))
        let n = base.project(Geo.destination(from: spec.center, bearing: 0, distance: 5))
        let east = CGVector(dx: (e.x - c.x) / 5, dy: (e.y - c.y) / 5), north = CGVector(dx: (n.x - c.x) / 5, dy: (n.y - c.y) / 5)
        return (base, c, east, north, sqrt(abs(east.dx * north.dy - north.dx * east.dy)))
    }

    // MARK: Disk

    private struct Geometry: Codable {
        var made: CapsulePlan.Render
        var cx, cy, ex, ey, nx, ny: Double
    }

    private func url(_ render: CapsulePlan.Render, sha: String, ext: String) -> URL {
        let name = SHA256.hash(data: Data(render.key.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        return URL.cachesDirectory.appending(path: "Capsules/v\(Self.version)/\(sha.prefix(16))/\(name).\(ext)")
    }

    private func save(_ picture: Picture, _ render: CapsulePlan.Render, sha: String) {
        let png = url(render, sha: sha, ext: "png")
        try? FileManager.default.createDirectory(at: png.deletingLastPathComponent(), withIntermediateDirectories: true)
        let geometry = Geometry(made: picture.made, cx: picture.centre.x, cy: picture.centre.y, ex: picture.east.dx, ey: picture.east.dy,
                                nx: picture.north.dx, ny: picture.north.dy)
        guard let data = picture.image.pngData(), let json = try? JSONEncoder().encode(geometry) else { return }
        try? data.write(to: png, options: .atomic)
        try? json.write(to: url(render, sha: sha, ext: "json"), options: .atomic)
    }

    private func load(_ render: CapsulePlan.Render, sha: String) -> Picture? {
        guard let image = UIImage(contentsOfFile: url(render, sha: sha, ext: "png").path),
              let data = try? Data(contentsOf: url(render, sha: sha, ext: "json")),
              let g = try? JSONDecoder().decode(Geometry.self, from: data) else { return nil }
        return Picture(image: image, made: g.made, centre: CGPoint(x: g.cx, y: g.cy), east: CGVector(dx: g.ex, dy: g.ey), north: CGVector(dx: g.nx, dy: g.ny))
    }
}

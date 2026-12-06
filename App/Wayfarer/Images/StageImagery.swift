@preconcurrency import MapboxMaps
import CryptoKit
import Foundation
import GeoKit
import Observation
import os
import ParticipantPlan
import SwiftUI
import UIKit

/// The overview's imagery: one picture per stage of the walk (V1.3, Mason 4 Dec). The overview's
/// windows and capsules show it at 1×. It is taken from the overview's own camera for the stage,
/// so what a window shows carries on from the map around it, with nothing to line up. A stage's
/// camera is known before the walker gets there (`OverviewPlan.framing`), so the overview asks for
/// the next stage's picture while the walker is still on this one. Pictures come down the same
/// `SnapshotChain` as the junction images, as far as Mapbox Satellite: Flyover, or Satellite where
/// Flyover can't be had. With neither, the windows show the live base map.
///
/// Each picture keeps four ground points and where they landed in it. The overview maps the
/// picture onto the screen through them (`Homography`), exactly for the ground, whichever camera
/// took it, and while the map eases from one stage to the next.
///
/// Compass mode keeps its own instance for its turn pictures (`RingShots`), in its own folder.
@Observable
final class StageImagery {
    /// A stage's camera, as the overview will show it.
    struct Shot: Equatable {
        /// The same for the same stage on the same screen, across launches.
        let key: String
        let camera: Camera
        /// The ground at the centre of the view, and the map's points per metre there.
        let centre: LatLon
        let scale: Double
        /// Four ground points spread over the view.
        let anchors: [LatLon]
        /// Pixels per point in the picture.
        var pixelScale: CGFloat = UIScreen.main.scale

        /// The chain's camera: Mapbox's exactly; Flyover looks at the view's centre, at its scale.
        var snapshot: SnapshotCamera {
            SnapshotCamera(size: camera.size, pixelScale: pixelScale, mapbox: camera.options,
                           centre: centre, heading: camera.bearing, pitch: camera.pitch, scale: scale)
        }
    }

    /// The Mapbox camera, in plain values.
    struct Camera: Equatable, Codable {
        var centre: LatLon
        var zoom: Double
        var bearing: Double
        var pitch: Double
        var top, left, bottom, right: Double
        var width, height: Double

        var options: CameraOptions {
            CameraOptions(center: centre.coordinate, padding: UIEdgeInsets(top: top, left: left, bottom: bottom, right: right),
                          zoom: zoom, bearing: bearing, pitch: pitch)
        }
        var size: CGSize { CGSize(width: width, height: height) }
    }

    /// A stage's picture.
    struct Picture {
        let image: UIImage
        let anchors: [LatLon]
        /// Where each anchor landed in `image`, in its points.
        let points: [CGPoint]
        let source: SnapshotSource

        /// Picture points to the overview's, through where the map puts the anchors now.
        func homography(_ project: (LatLon) -> CGPoint?) -> Homography? {
            let on = anchors.compactMap(project)
            guard on.count == 4 else { return nil }
            return Homography(from: points.map { (Double($0.x), Double($0.y)) }, to: on.map { (Double($0.x), Double($0.y)) })
        }
    }

    @ObservationIgnored let snapshots: SnapshotChain
    /// Bumped when a picture is ready, so the overview redraws.
    private(set) var generation = 0

    @ObservationIgnored private let memory = NSCache<NSString, Box>()
    @ObservationIgnored private var queue: [Shot] = []
    @ObservationIgnored private var running = false
    /// When each stage last failed: it is tried again at a later reframe, once the network may be back.
    @ObservationIgnored private var failed: [String: Date] = [:]
    @ObservationIgnored private let log = Logger(subsystem: "com.linmason.wayfor", category: "stage-imagery")

    /// Bumped when pictures are taken differently, so older ones on disk aren't reused (2: blank
    /// Flyover pictures were kept).
    static let version = 2
    /// The last source the overview takes: below it, its windows show the live base map.
    static let lastSource = SnapshotSource.satellite
    /// How long after a failure a stage waits before it is tried again.
    static let retryAfter: TimeInterval = 30

    private final class Box {
        let picture: Picture
        init(_ picture: Picture) { self.picture = picture }
    }

    /// The folder under `Caches` the pictures are kept in.
    @ObservationIgnored private let folder: String

    /// `keep`: how many pictures to hold in memory. An overview picture is a full screen at the
    /// screen's scale: the default keeps the current, next and previous stage.
    init(snapshots: SnapshotChain, folder: String = "Stages", keep: Int = 4) {
        self.snapshots = snapshots
        self.folder = folder
        memory.countLimit = keep
    }

    /// A stage's key: everything its camera is fitted from, so equal stages share a picture.
    /// `first` is the chain's first source, so a test launch that skips Flyover doesn't reuse
    /// a Flyover picture, or the other way round.
    static func key(framing: [LatLon], bearing: Double, pitch: Double, size: CGSize, padding: UIEdgeInsets, first: SnapshotSource) -> String {
        let points = framing.map { String(format: "%.7f,%.7f", $0.lat, $0.lon) }.joined(separator: ";")
        return hash("\(version)|\(first.rawValue)|\(points)|\(String(format: "%.3f|%.2f", bearing, pitch))|"
            + "\(Int(size.width))x\(Int(size.height))|\(Int(padding.top)),\(Int(padding.left)),\(Int(padding.bottom)),\(Int(padding.right))")
    }

    /// A short, stable key for a description of a camera.
    static func hash(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    /// The stage's picture, from memory or disk; nil until it is taken.
    func picture(_ key: String) -> Picture? {
        if let hit = memory.object(forKey: key as NSString) { return hit.picture }
        guard let loaded = load(key) else { return nil }
        memory.setObject(Box(loaded), forKey: key as NSString)
        return loaded
    }

    /// The stage shown now, then those coming. Anything else still waiting is dropped.
    func want(now: Shot?, soon: [Shot]) {
        guard !snapshots.sources(through: Self.lastSource).isEmpty else { return }
        var seen = Set<String>()
        let recent = failed.filter { -$0.value.timeIntervalSinceNow < Self.retryAfter }
        queue = ([now].compactMap { $0 } + soon).filter { seen.insert($0.key).inserted && recent[$0.key] == nil && picture($0.key) == nil }
        run()
    }

    private func run() {
        guard !running, !queue.isEmpty else { return }
        running = true
        let shot = queue.removeFirst()
        Task { @MainActor in
            defer {
                running = false
                run()
            }
            guard picture(shot.key) == nil else { return }
            do {
                let made = try await take(shot)
                memory.setObject(Box(made), forKey: shot.key as NSString)
                save(made, key: shot.key)
                generation += 1
                log.debug("stage \(shot.key, privacy: .public): \(made.source.rawValue, privacy: .public)")
            } catch {
                // Meanwhile the windows show the base map.
                failed[shot.key] = Date()
                log.error("stage \(shot.key, privacy: .public): \(String(describing: error), privacy: .public)")
            }
        }
    }

    // MARK: Taking pictures

    private func take(_ shot: Shot) async throws -> Picture {
        let made = try await snapshots.take(shot.snapshot, through: Self.lastSource)
        return Picture(image: made.image, anchors: shot.anchors, points: shot.anchors.map(made.project), source: made.source)
    }

    // MARK: Disk

    private struct Stored: Codable {
        var anchors: [LatLon]
        var points: [[Double]]
        var source: String
        /// Pixels per point; the screen's scale for pictures stored before it was kept.
        var scale: Double?
    }

    private func url(_ key: String, ext: String) -> URL {
        URL.cachesDirectory.appending(path: "\(folder)/v\(Self.version)/\(key).\(ext)")
    }

    private func save(_ picture: Picture, key: String) {
        let jpeg = url(key, ext: "jpg")
        try? FileManager.default.createDirectory(at: jpeg.deletingLastPathComponent(), withIntermediateDirectories: true)
        let stored = Stored(anchors: picture.anchors, points: picture.points.map { [$0.x, $0.y] }, source: picture.source.rawValue,
                            scale: Double(picture.image.scale))
        guard let data = picture.image.jpegData(compressionQuality: 0.88), let json = try? JSONEncoder().encode(stored) else { return }
        try? data.write(to: jpeg, options: .atomic)
        try? json.write(to: url(key, ext: "json"), options: .atomic)
    }

    private func load(_ key: String) -> Picture? {
        guard let json = try? Data(contentsOf: url(key, ext: "json")),
              let stored = try? JSONDecoder().decode(Stored.self, from: json), stored.points.count == 4,
              let source = SnapshotSource(rawValue: stored.source),
              let data = try? Data(contentsOf: url(key, ext: "jpg")),
              let image = UIImage(data: data, scale: stored.scale.map { CGFloat($0) } ?? UIScreen.main.scale) else { return nil }
        return Picture(image: image, anchors: stored.anchors, points: stored.points.map { CGPoint(x: $0[0], y: $0[1]) }, source: source)
    }
}

extension Homography {
    /// The same mapping for SwiftUI's `projectionEffect`, which takes points as row vectors.
    var projection: ProjectionTransform {
        var t = ProjectionTransform()
        t.m11 = m[0]; t.m21 = m[1]; t.m31 = m[2]
        t.m12 = m[3]; t.m22 = m[4]; t.m32 = m[5]
        t.m13 = m[6]; t.m23 = m[7]; t.m33 = m[8]
        return t
    }
}

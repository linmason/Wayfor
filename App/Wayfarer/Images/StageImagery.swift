@preconcurrency import MapboxMaps
import CryptoKit
import Foundation
import GeoKit
import MapKit
import Observation
import os
import ParticipantPlan
import SwiftUI
import UIKit

/// The overview's imagery: one picture per stage of the walk (V1.3, Mason 4 Dec). The overview's
/// windows and capsules show it at 1×. It is taken from the overview's own camera for the stage,
/// so what a window shows carries on from the map around it, with nothing to line up. A stage's
/// camera is known before the walker gets there (`OverviewPlan.framing`), so the overview asks for
/// the next stage's picture while the walker is still on this one. Pictures come from Flyover, or
/// from Mapbox Satellite where Flyover can't be had. With neither, the windows show the base map.
///
/// Each picture keeps four ground points and where they landed in it. The overview maps the
/// picture onto the screen through them (`Homography`), exactly for the ground, whichever camera
/// took it, and while the map eases from one stage to the next.
@Observable
final class StageImagery {
    /// Where pictures come from. `-WFRenderer mapbox` skips Flyover (it doesn't load on the
    /// development Mac); `-WFRenderer plain` takes none, so tests run fast.
    enum Mode: String {
        case flyover, satellite, none
    }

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
        let source: Mode

        /// Picture points to the overview's, through where the map puts the anchors now.
        func homography(_ project: (LatLon) -> CGPoint?) -> Homography? {
            let on = anchors.compactMap(project)
            guard on.count == 4 else { return nil }
            return Homography(from: points.map { (Double($0.x), Double($0.y)) }, to: on.map { (Double($0.x), Double($0.y)) })
        }
    }

    var mode: Mode = .flyover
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
    /// Least `detail` a picture needs to count as imagery. A snapshot whose tiles never came
    /// measures under 1 (MapKit on the development Mac returns a plain green gradient instead of
    /// failing); Mapbox Satellite over Oslo measures 35–45.
    static let minimumDetail = 3.0
    /// How long Flyover may take before Mapbox Satellite stands in.
    static let flyoverTimeout: TimeInterval = 20
    /// How long after a failure a stage waits before it is tried again.
    static let retryAfter: TimeInterval = 30

    private final class Box {
        let picture: Picture
        init(_ picture: Picture) { self.picture = picture }
    }

    init() {
        // A picture is a full screen at the screen's scale: keep the current, next and previous stage.
        memory.countLimit = 4
    }

    /// A stage's key: everything its camera is fitted from, so equal stages share a picture.
    static func key(framing: [LatLon], bearing: Double, pitch: Double, size: CGSize, padding: UIEdgeInsets, mode: Mode) -> String {
        let points = framing.map { String(format: "%.7f,%.7f", $0.lat, $0.lon) }.joined(separator: ";")
        let text = "\(version)|\(mode.rawValue)|\(points)|\(String(format: "%.3f|%.2f", bearing, pitch))|"
            + "\(Int(size.width))x\(Int(size.height))|\(Int(padding.top)),\(Int(padding.left)),\(Int(padding.bottom)),\(Int(padding.right))"
        return SHA256.hash(data: Data(text.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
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
        guard mode != .none else { return }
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
        var reason = ""
        if mode == .flyover {
            do {
                return try await flyover(shot)
            } catch {
                reason = "\(error.localizedDescription); "
            }
        }
        do {
            return try await satellite(shot)
        } catch {
            throw Failure.none(reason + error.localizedDescription)
        }
    }

    enum Failure: LocalizedError {
        case timedOut, noProjection, blank, none(String)
        var errorDescription: String? {
            switch self {
            case .timedOut: "The snapshot didn't come back in time"
            case .noProjection: "The snapshot came back without its projection"
            case .blank: "The snapshot came back without imagery"
            case .none(let reasons): "No imagery: \(reasons)"
            }
        }
    }

    /// How much detail a picture has: on a 60 × 120 grey copy, the brightness spread (standard
    /// deviation, 0–255) within each 10 × 10 block, and the median over the blocks, so a logo or a
    /// stretch of water doesn't decide it.
    nonisolated static func detail(_ image: CGImage) -> Double {
        let w = 60, h = 120, block = 10
        var grey = [UInt8](repeating: 0, count: w * h)
        let drawn = grey.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return 0 }
        var spreads: [Double] = []
        for by in stride(from: 0, to: h, by: block) {
            for bx in stride(from: 0, to: w, by: block) {
                var sum = 0.0, squares = 0.0
                for y in by ..< by + block {
                    for x in bx ..< bx + block {
                        let v = Double(grey[y * w + x])
                        sum += v
                        squares += v * v
                    }
                }
                let n = Double(block * block), mean = sum / n
                spreads.append(sqrt(max(squares / n - mean * mean, 0)))
            }
        }
        return spreads.sorted()[spreads.count / 2]
    }

    /// Throws if the picture is blank: its tiles never came, though the snapshot didn't fail.
    private func requireImagery(_ image: UIImage) throws {
        guard let cg = image.cgImage, Self.detail(cg) >= Self.minimumDetail else { throw Failure.blank }
    }

    /// Mapbox Satellite from the overview's own camera: the same picture the map would show.
    private func satellite(_ shot: Shot) async throws -> Picture {
        let snapshotter = Snapshotter(options: MapSnapshotOptions(size: shot.camera.size, pixelRatio: UIScreen.main.scale))
        snapshotter.styleURI = .satellite
        snapshotter.setCamera(to: shot.camera.options)
        let base = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<(UIImage, (CLLocationCoordinate2D) -> CGPoint), Error>) in
            let run = StageSnapshotRun(snapshotter: snapshotter, continuation: continuation)
            DispatchQueue.main.asyncAfter(deadline: .now() + 30) {
                MainActor.assumeIsolated { run.finish(.failure(Failure.timedOut)) }
            }
            snapshotter.start(overlayHandler: { overlay in
                MainActor.assumeIsolated { run.project = overlay.pointForCoordinate }
            }, completion: { result in
                MainActor.assumeIsolated {
                    switch result {
                    case .success(let image):
                        guard let project = run.project else { return run.finish(.failure(Failure.noProjection)) }
                        run.finish(.success((image, project)))
                    case .failure(let error):
                        run.finish(.failure(error))
                    }
                }
            })
        }
        try requireImagery(base.0)
        return Picture(image: base.0, anchors: shot.anchors, points: shot.anchors.map { base.1($0.coordinate) }, source: .satellite)
    }

    /// Flyover, looking at the view's centre the overview's way at its tilt. MapKit's camera isn't
    /// Mapbox's, so the picture is measured, and taken once more from the distance that gives the
    /// overview's scale if it came out more than a tenth off.
    private func flyover(_ shot: Shot) async throws -> Picture {
        // Mapbox's camera stands 1.5 view heights from the centre: a first guess for MapKit's.
        var distance = 1.5 * shot.camera.height / shot.scale
        var made = try await flyoverSnapshot(shot, distance: distance)
        let off = scale(made.project, at: shot.centre) / shot.scale
        if off.isFinite, off > 0, off < 0.9 || off > 1.1 {
            distance *= off
            made = try await flyoverSnapshot(shot, distance: distance)
        }
        let project = made.project
        return Picture(image: made.image, anchors: shot.anchors, points: shot.anchors.map(project), source: .flyover)
    }

    private func flyoverSnapshot(_ shot: Shot, distance: Double) async throws -> (image: UIImage, project: (LatLon) -> CGPoint) {
        let options = MKMapSnapshotter.Options()
        options.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .realistic)
        options.camera = MKMapCamera(lookingAtCenter: shot.centre.coordinate, fromDistance: distance,
                                     pitch: shot.camera.pitch, heading: shot.camera.bearing)
        options.size = shot.camera.size
        options.traitCollection = UITraitCollection(displayScale: UIScreen.main.scale)
        let snapshotter = MKMapSnapshotter(options: options)
        let snapshot = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<MKMapSnapshotter.Snapshot, Error>) in
            let once = Once(continuation)
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.flyoverTimeout) {
                MainActor.assumeIsolated {
                    snapshotter.cancel()
                    once.finish(.failure(Failure.timedOut))
                }
            }
            snapshotter.start { snapshot, error in
                MainActor.assumeIsolated {
                    if let snapshot { once.finish(.success(snapshot)) } else { once.finish(.failure(error ?? Failure.noProjection)) }
                }
            }
        }
        try requireImagery(snapshot.image)
        return (snapshot.image, { snapshot.point(for: $0.coordinate) })
    }

    /// Points per metre at a ground point in a picture, by area (so tilt counts once), as the
    /// overview measures its own.
    private func scale(_ project: (LatLon) -> CGPoint, at c: LatLon) -> Double {
        let p = project(c), e = project(Geo.destination(from: c, bearing: 90, distance: 5)), n = project(Geo.destination(from: c, bearing: 0, distance: 5))
        let det = ((e.x - p.x) * (n.y - p.y) - (n.x - p.x) * (e.y - p.y)) / 25
        return sqrt(abs(det))
    }

    // MARK: Disk

    private struct Stored: Codable {
        var anchors: [LatLon]
        var points: [[Double]]
        var source: String
    }

    private func url(_ key: String, ext: String) -> URL {
        URL.cachesDirectory.appending(path: "Stages/v\(Self.version)/\(key).\(ext)")
    }

    private func save(_ picture: Picture, key: String) {
        let jpeg = url(key, ext: "jpg")
        try? FileManager.default.createDirectory(at: jpeg.deletingLastPathComponent(), withIntermediateDirectories: true)
        let stored = Stored(anchors: picture.anchors, points: picture.points.map { [$0.x, $0.y] }, source: picture.source.rawValue)
        guard let data = picture.image.jpegData(compressionQuality: 0.88), let json = try? JSONEncoder().encode(stored) else { return }
        try? data.write(to: jpeg, options: .atomic)
        try? json.write(to: url(key, ext: "json"), options: .atomic)
    }

    private func load(_ key: String) -> Picture? {
        guard let data = try? Data(contentsOf: url(key, ext: "jpg")), let image = UIImage(data: data, scale: UIScreen.main.scale),
              let json = try? Data(contentsOf: url(key, ext: "json")),
              let stored = try? JSONDecoder().decode(Stored.self, from: json), stored.points.count == 4,
              let source = Mode(rawValue: stored.source) else { return nil }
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

/// Keeps a Mapbox snapshotter alive until it answers, and answers once.
private final class StageSnapshotRun {
    private var snapshotter: Snapshotter?
    private var continuation: CheckedContinuation<(UIImage, (CLLocationCoordinate2D) -> CGPoint), Error>?
    var project: ((CLLocationCoordinate2D) -> CGPoint)?

    init(snapshotter: Snapshotter, continuation: CheckedContinuation<(UIImage, (CLLocationCoordinate2D) -> CGPoint), Error>) {
        self.snapshotter = snapshotter
        self.continuation = continuation
    }

    func finish(_ result: sending Result<(UIImage, (CLLocationCoordinate2D) -> CGPoint), Error>) {
        guard let continuation else { return }
        self.continuation = nil
        snapshotter = nil
        continuation.resume(with: result)
    }
}

/// Resumes a continuation once: the answer or the timeout, whichever comes first.
private final class Once<T> {
    private var continuation: CheckedContinuation<T, Error>?
    init(_ continuation: CheckedContinuation<T, Error>) { self.continuation = continuation }
    func finish(_ result: sending Result<T, Error>) {
        guard let continuation else { return }
        self.continuation = nil
        continuation.resume(with: result)
    }
}

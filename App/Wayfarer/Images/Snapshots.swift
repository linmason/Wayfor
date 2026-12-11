@preconcurrency import MapboxMaps
import GeoKit
import MapKit
import SitePack
import UIKit

/// Where a picture of the ground comes from, best first. Every picture the walker sees (the
/// overview's windows, the bubbles, the next-turn strips, compass mode's preview sheet and the
/// lock-screen image) is taken down this one list, so they all fall back the same way (Mason, 4 Dec).
nonisolated enum SnapshotSource: String, Codable, CaseIterable, Comparable, Sendable {
    /// Apple Flyover: satellite with realistic elevation (spec §6.3).
    case flyover
    /// Mapbox Satellite: flat, but real imagery, where Flyover can't be had.
    case satellite
    /// The site's own base map: streets, parks and water, but no imagery.
    case baseMap = "basemap"
    /// A grey backdrop marked "No imagery", so the overlay can still be checked.
    case plain

    /// Pictures of the ground itself, good enough for the field.
    var isImagery: Bool { self <= .satellite }

    var label: String {
        switch self {
        case .flyover: "Flyover"
        case .satellite: "Mapbox Satellite"
        case .baseMap: "Base map, no imagery"
        case .plain: "No imagery"
        }
    }

    static func < (a: Self, b: Self) -> Bool {
        allCases.firstIndex(of: a)! < allCases.firstIndex(of: b)!
    }
}

/// A picture of the ground and where each place lands in it.
struct GroundSnapshot {
    var image: UIImage
    /// Ground → point in `image` (its points, not pixels).
    var project: (LatLon) -> CGPoint
    var source: SnapshotSource
    /// Why the sources before `source` gave nothing; nil when the first one did.
    var note: String?

    var imagery: Bool { source.isImagery }
}

/// What a snapshot looks at, for every source.
struct SnapshotCamera {
    /// The picture's size in points, and its pixels per point.
    var size: CGSize
    var pixelScale: CGFloat
    /// Mapbox's camera, for Satellite and the base map.
    var mapbox: CameraOptions
    /// Flyover's and the plain backdrop's: the ground `centre`, looked at along `heading`, tilted
    /// `pitch`, and the points per metre wanted there (by area, so tilt counts once, as
    /// `CapsuleLayout.mapScale` measures the overview).
    var centre: LatLon
    var heading: Double
    var pitch: Double
    var scale: Double
    /// Where `centre` lands in the picture, if not at its middle (the sheet picture's junction).
    var focus: CGPoint? = nil

    /// Points per metre across the view at the centre: `scale` before the tilt shortens the
    /// ground along the view.
    var acrossScale: Double { scale / sqrt(cos(pitch * .pi / 180)) }

    /// How far Mapbox's camera stands from what it looks at, in view heights (its 36.87° field of
    /// view): also the picture's focal length, in its points per view height.
    static let standoff = 1.5
}

extension SnapshotCamera {
    /// A junction's camera (spec §6.3 step 1): centred on it, along the approach, at the spec's
    /// distance and pitch. Mapbox's camera stands 1.5 view heights from what it looks at (its
    /// 36.87° field of view), which turns the distance into a zoom.
    ///
    /// The sheet picture passes the strip's frame as `like` and where its junction goes as
    /// `focus`: it is taken at the strip's scale with the junction where the strip has it, and the
    /// rest of the picture carries on below.
    init(junction spec: JunctionImageSpec, size: CGSize, like frame: CGSize? = nil, focus: CGPoint? = nil) {
        let across = Self.standoff * (frame ?? size).height / spec.distance_m
        let worldMetres = 40_075_016.686 * cos(spec.center.lat * .pi / 180)
        // Mapbox puts the camera's centre in the middle of what padding leaves.
        let padding = focus.map { f in
            UIEdgeInsets(top: max(2 * f.y - size.height, 0), left: max(2 * f.x - size.width, 0),
                         bottom: max(size.height - 2 * f.y, 0), right: max(size.width - 2 * f.x, 0))
        }
        self.init(size: size, pixelScale: 1,
                  mapbox: CameraOptions(center: spec.center.coordinate, padding: padding, zoom: log2(across * worldMetres / 512),
                                        bearing: spec.heading, pitch: spec.pitch_deg),
                  centre: spec.center, heading: spec.heading, pitch: spec.pitch_deg,
                  scale: across * sqrt(cos(spec.pitch_deg * .pi / 180)), focus: focus)
    }
}

extension LatLon {
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
}

/// Takes pictures of the ground down `SnapshotSource`'s list: the first source that gives a
/// picture with imagery in it wins. Flyover and Satellite must come back with detail in them (a
/// snapshot whose tiles never came can still "succeed"); the base map is drawn from the bundled
/// style and the plain backdrop can't fail.
@MainActor
final class SnapshotChain {
    /// The first source tried. `-WFRenderer` starts further down: Flyover doesn't load on the
    /// development Mac, and tests want the plain backdrop, which is fastest.
    var first: SnapshotSource = .flyover

    /// Least `detail` a Flyover or Satellite picture needs to count as imagery. A snapshot whose
    /// tiles never came measures under 1 (MapKit on the development Mac returns a plain green
    /// gradient instead of failing); Mapbox Satellite over Oslo measures 35–45.
    static let minimumDetail = 3.0
    /// How long Flyover may take before the next source stands in.
    static let flyoverTimeout: TimeInterval = 20
    /// How long a Mapbox snapshot may take for its style and tiles.
    static let mapboxTimeout: TimeInterval = 30

    enum Failure: LocalizedError {
        case timedOut, noProjection, blank, noStyle, skipped, none(String)
        var errorDescription: String? {
            switch self {
            case .timedOut: "it didn't come back in time"
            case .noProjection: "it came back without its projection"
            case .blank: "it came back without imagery"
            case .noStyle: "the bundled base-map style is missing"
            case .skipped: "skipped by -WFRenderer"
            case .none(let reasons): "No picture: \(reasons)"
            }
        }
    }

    /// The sources tried for a picture that may fall back as far as `last`.
    func sources(through last: SnapshotSource) -> [SnapshotSource] {
        SnapshotSource.allCases.filter { $0 >= first && $0 <= last }
    }

    /// The best picture the sources from `first` to `last` give. The overview stops at Satellite
    /// (its windows show the live base map without one); junction images go on to the plain backdrop.
    func take(_ camera: SnapshotCamera, through last: SnapshotSource = .plain) async throws -> GroundSnapshot {
        let sources = sources(through: last)
        guard !sources.isEmpty else { throw Failure.skipped }
        var reasons: [String] = []
        for source in sources {
            do {
                var made = try await take(camera, from: source)
                made.note = reasons.isEmpty ? nil : reasons.joined(separator: "; ")
                return made
            } catch {
                reasons.append("\(source.label): \(error.localizedDescription)")
            }
        }
        throw Failure.none(reasons.joined(separator: "; "))
    }

    private func take(_ camera: SnapshotCamera, from source: SnapshotSource) async throws -> GroundSnapshot {
        switch source {
        case .flyover: try await flyover(camera)
        case .satellite: try await mapbox(camera, source: .satellite)
        case .baseMap: try await mapbox(camera, source: .baseMap)
        case .plain: plain(camera)
        }
    }

    // MARK: Flyover

    /// MapKit's camera isn't Mapbox's, so the picture is measured, and taken once more from the
    /// distance that gives the wanted scale if it came out more than a tenth off.
    ///
    /// MapKit always looks at the middle of its picture. For a `focus`, the camera then moves
    /// back along the heading, keeping its height and tilt, by as far as the ground beyond the
    /// centre that the picture shows at the focus: moved that way, the centre lands there. The
    /// centre is then a little further away, so its scale comes out a little smaller.
    private func flyover(_ camera: SnapshotCamera) async throws -> GroundSnapshot {
        // Mapbox's camera stands 1.5 view heights from the centre: a first guess for MapKit's
        // (around a focus, the heights of a view with the focus in its middle).
        let frame = camera.focus.map { 2 * min($0.y, camera.size.height - $0.y) } ?? camera.size.height
        var distance = 1.5 * frame / camera.acrossScale
        var made = try await flyoverSnapshot(camera, looking: camera.centre, distance: distance)
        let off = Self.scale(made.project, at: camera.centre) / camera.scale
        if off.isFinite, off > 0, off < 0.9 || off > 1.1 {
            distance *= off
            made = try await flyoverSnapshot(camera, looking: camera.centre, distance: distance)
        }
        if let focus = camera.focus, let back = Self.groundBeyond(camera, in: made.project, showingAt: focus.y) {
            made = try await flyoverSnapshot(camera, looking: Geo.destination(from: camera.centre, bearing: camera.heading + 180, distance: back),
                                             distance: distance)
        }
        return made
    }

    /// How far beyond the centre, along the heading, lies the ground a picture shows at height
    /// `y` (above its middle); nil if it shows none there.
    private static func groundBeyond(_ camera: SnapshotCamera, in project: (LatLon) -> CGPoint, showingAt y: CGFloat) -> Double? {
        func height(_ t: Double) -> CGFloat { project(Geo.destination(from: camera.centre, bearing: camera.heading, distance: t)).y }
        var low = 0.0, high = 2_000.0
        guard y < camera.size.height / 2, height(high) < y else { return nil }
        for _ in 0 ..< 30 {
            let mid = (low + high) / 2
            if height(mid) > y { low = mid } else { high = mid }
        }
        return (low + high) / 2
    }

    private func flyoverSnapshot(_ camera: SnapshotCamera, looking at: LatLon, distance: Double) async throws -> GroundSnapshot {
        let options = MKMapSnapshotter.Options()
        options.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .realistic)
        options.camera = MKMapCamera(lookingAtCenter: at.coordinate, fromDistance: distance,
                                     pitch: camera.pitch, heading: camera.heading)
        options.size = camera.size
        options.traitCollection = UITraitCollection(displayScale: camera.pixelScale)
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
        try Self.requireImagery(snapshot.image)
        return GroundSnapshot(image: snapshot.image, project: { snapshot.point(for: $0.coordinate) }, source: .flyover)
    }

    // MARK: Mapbox

    /// Mapbox Satellite or the bundled base map, from Mapbox's camera.
    private func mapbox(_ camera: SnapshotCamera, source: SnapshotSource) async throws -> GroundSnapshot {
        let snapshotter = Snapshotter(options: MapSnapshotOptions(size: camera.size, pixelRatio: camera.pixelScale))
        if source == .satellite {
            snapshotter.styleURI = .satellite
        } else {
            guard let url = BaseMapPreparer.styleURL, let json = try? String(contentsOf: url, encoding: .utf8) else { throw Failure.noStyle }
            snapshotter.styleJSON = json
        }
        snapshotter.setCamera(to: camera.mapbox)
        let (image, project) = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<(UIImage, (CLLocationCoordinate2D) -> CGPoint), Error>) in
            let run = MapboxSnapshotRun(snapshotter: snapshotter, continuation: continuation)
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.mapboxTimeout) {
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
        // The base map has wide plain areas by design; only imagery must show detail.
        if source.isImagery { try Self.requireImagery(image) }
        return GroundSnapshot(image: image, project: { project($0.coordinate) }, source: source)
    }

    // MARK: Plain

    /// The ground seen from straight above, heading-up, at the camera's scale across the view.
    private func plain(_ camera: SnapshotCamera) -> GroundSnapshot {
        let size = camera.size, k = camera.acrossScale
        let centre = camera.focus ?? CGPoint(x: size.width / 2, y: size.height / 2)
        let project: (LatLon) -> CGPoint = { p in
            let d = Geo.distance(camera.centre, p), b = (Geo.bearing(from: camera.centre, to: p) - camera.heading) * .pi / 180
            return CGPoint(x: centre.x + sin(b) * d * k, y: centre.y - cos(b) * d * k)
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = camera.pixelScale
        let image = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIColor(red: 0.86, green: 0.87, blue: 0.85, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            let text = "No imagery" as NSString
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: max(size.height / 18, 11), weight: .semibold),
                .foregroundColor: UIColor.darkGray,
            ]
            // Centred near the top, so the round bubble crop keeps it.
            let width = text.size(withAttributes: attributes).width
            text.draw(at: CGPoint(x: (size.width - width) / 2, y: size.height / 8), withAttributes: attributes)
        }
        return GroundSnapshot(image: image, project: project, source: .plain)
    }

    // MARK: Checks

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
    private static func requireImagery(_ image: UIImage) throws {
        guard let cg = image.cgImage, detail(cg) >= minimumDetail else { throw Failure.blank }
    }

    /// Points per metre at a ground point in a picture, by area (so tilt counts once).
    private static func scale(_ project: (LatLon) -> CGPoint, at c: LatLon) -> Double {
        let p = project(c), e = project(Geo.destination(from: c, bearing: 90, distance: 5)), n = project(Geo.destination(from: c, bearing: 0, distance: 5))
        let det = ((e.x - p.x) * (n.y - p.y) - (n.x - p.x) * (e.y - p.y)) / 25
        return sqrt(abs(det))
    }
}

/// Keeps a Mapbox snapshotter alive until it answers, and answers once: the snapshot or the
/// timeout, whichever comes first.
private final class MapboxSnapshotRun {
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

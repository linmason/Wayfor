import GeoKit
import MapKit
import Observation
import SitePack
import StudyLog
import SwiftUI
import UIKit

/// A junction for the Flyover check.
struct SpikeJunction: Identifiable, Sendable {
    let id: String
    let name: String
    let coordinate: LatLon
    /// Bearing of travel into the junction along the first street; the camera heads this way.
    let approach_deg: Double

    /// Six central Oslo junctions. Coordinates are OpenStreetMap junction nodes
    /// (© OpenStreetMap contributors, ODbL); each approach runs along the first-named street.
    static let oslo: [SpikeJunction] = [
        SpikeJunction(id: "J1", name: "Karl Johans gate × Rosenkrantz’ gate", coordinate: LatLon(lat: 59.913806, lon: 10.738819), approach_deg: 120),
        SpikeJunction(id: "J2", name: "Kongens gate × Prinsens gate", coordinate: LatLon(lat: 59.911459, lon: 10.743129), approach_deg: 206),
        SpikeJunction(id: "J3", name: "Rådhusgata × Kirkegata", coordinate: LatLon(lat: 59.909404, lon: 10.742922), approach_deg: 296),
        SpikeJunction(id: "J4", name: "Roald Amundsens gate × Stortingsgata", coordinate: LatLon(lat: 59.913783, lon: 10.735433), approach_deg: 207),
        SpikeJunction(id: "J5", name: "Dronning Mauds gate × Ruseløkkveien", coordinate: LatLon(lat: 59.913185, lon: 10.727254), approach_deg: 305),
        SpikeJunction(id: "J6", name: "Haakon VIIs gate × Munkedamsveien", coordinate: LatLon(lat: 59.913874, lon: 10.730561), approach_deg: 339),
    ]

    /// Points around the junction used to compare snapshot and live-view projections.
    var testPoints: [(name: String, coordinate: LatLon)] {
        let c = coordinate, a = approach_deg
        return [
            ("centre", c),
            ("back25", Geo.destination(from: c, bearing: a + 180, distance: 25)),
            ("back50", Geo.destination(from: c, bearing: a + 180, distance: 50)),
            ("ahead30", Geo.destination(from: c, bearing: a, distance: 30)),
            ("left20", Geo.destination(from: c, bearing: a - 90, distance: 20)),
            ("right20", Geo.destination(from: c, bearing: a + 90, distance: 20)),
        ]
    }
}

extension LatLon {
    var clCoordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
}

/// Spike #5. For each junction: a realistic-elevation (Flyover) snapshot, a flat-elevation
/// snapshot as the "did it render 3D?" control, and a render of a live `MKMapView` with the same
/// camera. Then it compares `snapshot.point(for:)` against `MKMapView.convert(_:toPointTo:)`.
@Observable
final class FlyoverSpike {
    struct JunctionResult: Identifiable {
        let junction: SpikeJunction
        var id: String { junction.id }
        var snapshotMarked: UIImage?
        var mapViewMarked: UIImage?
        var snapshotMs = 0
        var mapViewMs = 0
        var mapViewFullyRendered: Bool?
        /// Mean absolute pixel difference (0–255) between realistic and flat snapshots. Near 0 means it rendered flat.
        var realisticVsFlat = 0.0
        /// The same between the realistic snapshot and the live view render.
        var snapshotVsMapView = 0.0
        /// Distance between snapshot.point(for:) and the live view's point, per test point, in pixels.
        var pointErrors_px: [String: Double] = [:]
        var centreOffset_px = 0.0
        var cameraReadback = ""
        var error: String?

        var maxPointError_px: Double { pointErrors_px.values.max() ?? .nan }
    }

    private(set) var results: [JunctionResult] = []
    private(set) var isRunning = false
    private(set) var status = "Not run yet"
    let mapHost = MapRenderHost()

    /// The camera comes from the site settings (spec §6.3). Phase 3 reads the pack's site.json;
    /// the spike uses the defaults.
    let settings = SiteSettings.defaults.snapshot
    /// Snapshots are rendered at 2× so `size_px` pixels is `size_px / 2` points.
    static let scale: CGFloat = 2

    var pointSize: CGSize {
        CGSize(width: CGFloat(settings.size_px) / Self.scale, height: CGFloat(settings.size_px) / Self.scale)
    }

    private let log: SpikeLog
    private var outputFolder: URL { log.subfolder("flyover") }

    init(log: SpikeLog) {
        self.log = log
    }

    func run() async {
        guard !isRunning else { return }
        isRunning = true
        results = []
        defer { isRunning = false }

        log.log(.flyover, "start", [
            ("distance_m", .double(settings.distance_m)), ("pitch_deg", .double(settings.pitch_deg)),
            ("size_px", .int(Int64(settings.size_px))), ("junctions", .int(Int64(SpikeJunction.oslo.count))),
        ])

        for junction in SpikeJunction.oslo {
            let result = await render(junction)
            results.append(result)
            log.log(.flyover, "junction", [
                ("id", .string(junction.id)),
                ("snapshot_ms", .int(Int64(result.snapshotMs))),
                ("mapview_ms", .int(Int64(result.mapViewMs))),
                ("mapview_fully_rendered", result.mapViewFullyRendered.map(JSONValue.bool) ?? .null),
                ("realistic_vs_flat", .rounded(result.realisticVsFlat, places: 2)),
                ("snapshot_vs_mapview", .rounded(result.snapshotVsMapView, places: 2)),
                ("centre_offset_px", .rounded(result.centreOffset_px, places: 2)),
                ("max_point_err_px", .rounded(result.maxPointError_px, places: 2)),
                ("point_err_px", .object(result.pointErrors_px.sorted { $0.key < $1.key }.map { ($0.key, JSONValue.rounded($0.value, places: 2)) })),
                ("camera", .string(result.cameraReadback)),
                ("error", result.error.map(JSONValue.string) ?? .null),
            ])
        }

        let rendered = results.filter { $0.error == nil }
        let flatLooking = rendered.filter { $0.realisticVsFlat < 4 }.map(\.id)
        let worstPoint = rendered.map(\.maxPointError_px).filter { !$0.isNaN }.max() ?? .nan
        // No snapshot at all says nothing about Flyover: MapKit couldn't fetch tiles (network, or a
        // region where Apple serves other map data). Say so, rather than report it as a failure.
        let inconclusive = rendered.isEmpty
        let summary = inconclusive
            ? "Inconclusive: none of \(results.count) snapshots rendered, because MapKit couldn't load tiles. Check the network and run it again."
            : "\(rendered.count)/\(results.count) rendered; looks flat: \(flatLooking.isEmpty ? "none" : flatLooking.joined(separator: ", ")); worst point error \(worstPoint.isNaN ? "–" : String(format: "%.1f px", worstPoint))"
        status = summary
        log.result(.flyover, summary: summary, [
            ("inconclusive", .bool(inconclusive)),
            ("rendered", .int(Int64(rendered.count))),
            ("flat_looking", .array(flatLooking.map(JSONValue.string))),
            ("max_point_err_px", .rounded(worstPoint, places: 2)),
            ("folder", "Spike/flyover"),
        ])
    }

    private func render(_ junction: SpikeJunction) async -> JunctionResult {
        var result = JunctionResult(junction: junction)
        do {
            status = "\(junction.id): Flyover snapshot"
            let start = ContinuousClock.now
            let realistic = try await snapshot(junction, elevation: .realistic)
            result.snapshotMs = Int(LegClock.milliseconds(ContinuousClock.now - start))

            status = "\(junction.id): flat snapshot"
            let flat = try await snapshot(junction, elevation: .flat)
            result.realisticVsFlat = ImageCompare.meanDifference(realistic.image, flat.image)

            status = "\(junction.id): live map view"
            let mapStart = ContinuousClock.now
            let live = await mapHost.render(camera: camera(junction), points: junction.testPoints, size: pointSize, scale: Self.scale)
            result.mapViewMs = Int(LegClock.milliseconds(ContinuousClock.now - mapStart))
            result.mapViewFullyRendered = live.fullyRendered
            result.cameraReadback = live.cameraDescription

            // Project the test points both ways.
            var snapPoints: [(String, CGPoint)] = []
            var livePoints: [(String, CGPoint)] = []
            for (name, coordinate) in junction.testPoints {
                let s = realistic.point(for: coordinate.clCoordinate)
                let l = live.points[name] ?? .zero
                snapPoints.append((name, s))
                livePoints.append((name, l))
                result.pointErrors_px[name] = hypot(s.x - l.x, s.y - l.y) * Self.scale
            }
            if let centre = snapPoints.first?.1 {
                result.centreOffset_px = hypot(centre.x - pointSize.width / 2, centre.y - pointSize.height / 2) * Self.scale
            }

            let snapshotMarked = Overlay.mark(realistic.image, route: snapPoints, livePoints: livePoints, scale: Self.scale)
            result.snapshotMarked = snapshotMarked
            if let liveImage = live.image {
                result.snapshotVsMapView = ImageCompare.meanDifference(realistic.image, liveImage)
                result.mapViewMarked = Overlay.mark(liveImage, route: livePoints, livePoints: nil, scale: Self.scale)
                save(liveImage, "\(junction.id)-mapview.png")
                save(result.mapViewMarked, "\(junction.id)-mapview-marked.png")
            } else {
                result.error = "The live map view did not render"
            }
            save(realistic.image, "\(junction.id)-snapshot.png")
            save(flat.image, "\(junction.id)-flat.png")
            save(snapshotMarked, "\(junction.id)-snapshot-marked.png")
        } catch {
            result.error = String(describing: error)
        }
        return result
    }

    private func camera(_ junction: SpikeJunction) -> MKMapCamera {
        MKMapCamera(lookingAtCenter: junction.coordinate.clCoordinate,
                    fromDistance: settings.distance_m,
                    pitch: settings.pitch_deg,
                    heading: junction.approach_deg)
    }

    private func snapshot(_ junction: SpikeJunction, elevation: MKMapConfiguration.ElevationStyle) async throws -> MKMapSnapshotter.Snapshot {
        let options = MKMapSnapshotter.Options()
        options.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: elevation)
        options.camera = camera(junction)
        options.size = pointSize
        options.traitCollection = UITraitCollection(displayScale: Self.scale)
        return try await MKMapSnapshotter(options: options).start()
    }

    private func save(_ image: UIImage?, _ name: String) {
        guard let data = image?.pngData() else { return }
        try? data.write(to: outputFolder.appending(path: name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

/// Hosts a live `MKMapView` on screen (MapKit only renders a map view that is in a window) and
/// renders it to an image once a camera has finished drawing.
@Observable
final class MapRenderHost: NSObject, MKMapViewDelegate {
    struct Render {
        var image: UIImage?
        var fullyRendered: Bool?
        var points: [String: CGPoint]
        var cameraDescription: String
    }

    @ObservationIgnored let mapView: MKMapView = {
        let view = MKMapView(frame: CGRect(x: 0, y: 0, width: 300, height: 300))
        view.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .realistic)
        view.isUserInteractionEnabled = false
        view.showsCompass = false
        view.showsScale = false
        return view
    }()
    @ObservationIgnored private var waiter: CheckedContinuation<Bool?, Never>?
    @ObservationIgnored private var lastFullyRendered: Bool?
    @ObservationIgnored private var waiterID = 0

    override init() {
        super.init()
        mapView.delegate = self
    }

    func render(camera: MKMapCamera, points testPoints: [(name: String, coordinate: LatLon)], size: CGSize, scale: CGFloat,
                timeout: Duration = .seconds(25)) async -> Render {
        mapView.frame.size = size
        mapView.layoutIfNeeded()
        lastFullyRendered = nil
        mapView.setCamera(camera, animated: false)

        // Wait for a fully rendered frame, or the timeout.
        let deadline = ContinuousClock.now + timeout
        var fully: Bool?
        while ContinuousClock.now < deadline {
            fully = await nextRender(before: deadline)
            if fully == true { break }
        }
        // Give the last tiles a moment to land.
        try? await Task.sleep(for: .milliseconds(700))

        var points: [String: CGPoint] = [:]
        for (name, coordinate) in testPoints {
            points[name] = mapView.convert(coordinate.clCoordinate, toPointTo: mapView)
        }

        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        let image: UIImage? = mapView.window == nil ? nil : UIGraphicsImageRenderer(bounds: mapView.bounds, format: format).image { _ in
            mapView.drawHierarchy(in: mapView.bounds, afterScreenUpdates: true)
        }
        let c = mapView.camera
        let readback = String(format: "pitch %.1f, distance %.0f, heading %.1f", c.pitch, c.centerCoordinateDistance, c.heading)
        return Render(image: image, fullyRendered: fully, points: points, cameraDescription: readback)
    }

    private func nextRender(before deadline: ContinuousClock.Instant) async -> Bool? {
        waiterID += 1
        let id = waiterID
        return await withCheckedContinuation { continuation in
            waiter = continuation
            Task { @MainActor in
                try? await Task.sleep(until: deadline, clock: .continuous)
                // Only time out the wait that started this timer.
                if waiterID == id, let waiter {
                    self.waiter = nil
                    waiter.resume(returning: nil)
                }
            }
        }
    }

    nonisolated func mapViewDidFinishRenderingMap(_ mapView: MKMapView, fullyRendered: Bool) {
        MainActor.assumeIsolated {
            lastFullyRendered = fullyRendered
            if let waiter {
                self.waiter = nil
                waiter.resume(returning: fullyRendered)
            }
        }
    }
}

struct MapRenderHostView: UIViewRepresentable {
    let host: MapRenderHost

    func makeUIView(context: Context) -> MKMapView { host.mapView }
    func updateUIView(_ uiView: MKMapView, context: Context) {}
}

/// Draws the check's markings: the approach and exit as the overlay painter will (blue line
/// through back50 → back25 → centre → ahead30, arrowhead at the end), red crosses at the image's
/// own projected points, and cyan rings where the live view put them.
enum Overlay {
    static func mark(_ image: UIImage, route: [(String, CGPoint)], livePoints: [(String, CGPoint)]?, scale: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        return UIGraphicsImageRenderer(size: image.size, format: format).image { context in
            image.draw(at: .zero)
            let cg = context.cgContext
            let lookup = Dictionary(route, uniquingKeysWith: { a, _ in a })
            let path = ["back50", "back25", "centre", "ahead30"].compactMap { lookup[$0] }
            if path.count == 4 {
                cg.setStrokeColor(UIColor.systemBlue.cgColor)
                cg.setLineWidth(5)
                cg.setLineCap(.round)
                cg.setLineJoin(.round)
                cg.addLines(between: path)
                cg.strokePath()
                // Arrowhead at the exit end.
                let tip = path[3], from = path[2]
                let angle = atan2(tip.y - from.y, tip.x - from.x)
                let size: CGFloat = 12
                cg.setFillColor(UIColor.systemBlue.cgColor)
                cg.move(to: tip)
                cg.addLine(to: CGPoint(x: tip.x - size * cos(angle - .pi / 6), y: tip.y - size * sin(angle - .pi / 6)))
                cg.addLine(to: CGPoint(x: tip.x - size * cos(angle + .pi / 6), y: tip.y - size * sin(angle + .pi / 6)))
                cg.closePath()
                cg.fillPath()
            }
            cg.setStrokeColor(UIColor.systemRed.cgColor)
            cg.setLineWidth(2)
            for (_, p) in route {
                cg.move(to: CGPoint(x: p.x - 5, y: p.y - 5)); cg.addLine(to: CGPoint(x: p.x + 5, y: p.y + 5))
                cg.move(to: CGPoint(x: p.x - 5, y: p.y + 5)); cg.addLine(to: CGPoint(x: p.x + 5, y: p.y - 5))
            }
            cg.strokePath()
            if let livePoints {
                cg.setStrokeColor(UIColor.cyan.cgColor)
                cg.setLineWidth(2)
                for (_, p) in livePoints {
                    cg.strokeEllipse(in: CGRect(x: p.x - 8, y: p.y - 8, width: 16, height: 16))
                }
            }
        }
    }
}

enum ImageCompare {
    /// Mean absolute RGB difference (0–255) of two images, both scaled down to 64 × 64.
    static func meanDifference(_ a: UIImage, _ b: UIImage) -> Double {
        guard let pa = pixels(a), let pb = pixels(b), pa.count == pb.count else { return .nan }
        var total = 0
        var samples = 0
        for i in stride(from: 0, to: pa.count, by: 4) {
            total += abs(Int(pa[i]) - Int(pb[i])) + abs(Int(pa[i + 1]) - Int(pb[i + 1])) + abs(Int(pa[i + 2]) - Int(pb[i + 2]))
            samples += 3
        }
        return samples == 0 ? .nan : Double(total) / Double(samples)
    }

    /// The fraction of pixels (0–1) that differ from `background` by more than `tolerance` per channel.
    static func fractionDiffering(_ image: UIImage, from background: (r: UInt8, g: UInt8, b: UInt8), tolerance: Int = 12) -> Double {
        guard let p = pixels(image) else { return .nan }
        var differing = 0
        for i in stride(from: 0, to: p.count, by: 4) {
            if abs(Int(p[i]) - Int(background.r)) > tolerance || abs(Int(p[i + 1]) - Int(background.g)) > tolerance
                || abs(Int(p[i + 2]) - Int(background.b)) > tolerance {
                differing += 1
            }
        }
        return Double(differing) / Double(p.count / 4)
    }

    private static func pixels(_ image: UIImage, side: Int = 64) -> [UInt8]? {
        guard let cgImage = image.cgImage else { return nil }
        var data = [UInt8](repeating: 0, count: side * side * 4)
        let ok = data.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                          bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return ok ? data : nil
    }
}

struct FlyoverSpikeView: View {
    let spike: FlyoverSpike
    @Environment(AppModel.self) private var model

    var body: some View {
        // The live map view sits outside the Form: a List row that scrolls away leaves the
        // window, and MapKit only renders a map view that is in one.
        VStack(spacing: 0) {
            MapRenderHostView(host: spike.mapHost)
                .frame(width: spike.pointSize.width, height: spike.pointSize.height)
                .overlay(alignment: .bottomLeading) {
                    Text("Live map view").font(.caption2).padding(4).background(.thinMaterial)
                }
                .frame(maxWidth: .infinity)
                .accessibilityLabel("Live satellite map used for the comparison render")
            form
        }
    }

    private var form: some View {
        Form {
            SpikeHeader(check: .flyover)
            Section {
                LabeledContent("Camera", value: "\(Int(spike.settings.distance_m)) m, \(Int(spike.settings.pitch_deg))°, \(spike.settings.size_px) px")
                Button(spike.isRunning ? "Running…" : "Render 6 Oslo junctions") {
                    Task { await spike.run() }
                }
                .disabled(spike.isRunning)
                .accessibilityIdentifier("flyover.run")
                Text(spike.status).font(.callout).foregroundStyle(.secondary)
                    .accessibilityIdentifier("flyover.status")
            } footer: {
                Text("Images go to Spike/flyover. Blue line: approach and exit drawn with snapshot.point(for:). Red crosses: the snapshot's own points. Cyan rings: where the live map view puts the same points.")
            }

            ForEach(spike.results) { result in
                Section(result.junction.id) {
                    Text(result.junction.name).font(.caption).foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        thumbnail(result.snapshotMarked, label: "Snapshot")
                        thumbnail(result.mapViewMarked, label: "Live view")
                    }
                    SpikeStat(label: "Realistic vs flat", value: String(format: "%.1f", result.realisticVsFlat))
                    SpikeStat(label: "Snapshot vs live view", value: String(format: "%.1f", result.snapshotVsMapView))
                    SpikeStat(label: "Worst point error", value: String(format: "%.1f px", result.maxPointError_px))
                    SpikeStat(label: "Centre offset", value: String(format: "%.1f px", result.centreOffset_px))
                    SpikeStat(label: "Time (snapshot / view)", value: "\(result.snapshotMs) / \(result.mapViewMs) ms")
                    Text(result.cameraReadback).font(.caption2).foregroundStyle(.secondary)
                    if let error = result.error {
                        Text(error).font(.caption).foregroundStyle(.red)
                    }
                }
            }
        }
        .task {
            if model.launch.runSpike == SpikeCheck.flyover.launchName, spike.results.isEmpty, !spike.isRunning {
                // Let the live map view join the window first.
                try? await Task.sleep(for: .seconds(1))
                await spike.run()
            }
        }
    }

    private func thumbnail(_ image: UIImage?, label: String) -> some View {
        VStack(spacing: 2) {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
                    .accessibilityLabel("\(label) image")
            } else {
                Color.secondary.opacity(0.2).aspectRatio(1, contentMode: .fit)
            }
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
    }
}

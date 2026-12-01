@preconcurrency import MapboxMaps
import GeoKit
import SitePack
import UIKit

/// Stands in when Flyover can't be had (no network, no coverage, or MapKit refusing, as on the
/// development Mac): the site's own base map — streets, parks, water and busy areas — seen along
/// the approach, from the same tiles as the overview (offline once the region is downloaded), so
/// the junction still reads. Like the plain backdrop it counts as without imagery: the preview
/// won't tick it outside test launches.
struct MapboxBackdropRenderer: JunctionRenderer {
    var reason: String
    /// How long to wait for the style and tiles before falling back to the plain backdrop.
    var timeout: TimeInterval = 20

    /// Tilted enough to read as "seen while approaching", but not so far that the far arm shrinks away.
    static let pitch = 40.0

    enum Failure: LocalizedError {
        case noStyle, timedOut, failed(String)
        var errorDescription: String? {
            switch self {
            case .noStyle: "The bundled base-map style is missing"
            case .timedOut: "The base map didn't load in time"
            case .failed(let reason): "The base map snapshot failed: \(reason)"
            }
        }
    }

    func base(for spec: JunctionImageSpec, size: CGSize) async throws -> RenderedBase {
        guard let url = BaseMapPreparer.styleURL, let json = try? String(contentsOf: url, encoding: .utf8) else {
            throw Failure.noStyle
        }
        let snapshotter = Snapshotter(options: MapSnapshotOptions(size: size, pixelRatio: 1))
        snapshotter.styleJSON = json
        // Framed like the plain backdrop: the junction 60% of the way down, its arms with margin.
        let metresAcross = 3.2 * max(Polyline(spec.approach).length, 40)
        let metresPerPoint = metresAcross / Double(min(size.width, size.height))
        let worldMetres = 40_075_016.686 * cos(spec.center.lat * .pi / 180)
        snapshotter.setCamera(to: CameraOptions(
            center: spec.center.coordinate,
            padding: UIEdgeInsets(top: size.height * 0.2, left: 0, bottom: 0, right: 0),
            zoom: log2(worldMetres / (512 * metresPerPoint)),
            bearing: spec.heading,
            pitch: Self.pitch))
        let note = "Base map, no imagery: \(reason)"
        return try await withCheckedThrowingContinuation { continuation in
            let run = SnapshotRun(snapshotter: snapshotter, continuation: continuation)
            DispatchQueue.main.asyncAfter(deadline: .now() + timeout) {
                MainActor.assumeIsolated { run.finish(.failure(Failure.timedOut)) }
            }
            snapshotter.start(overlayHandler: { overlay in
                MainActor.assumeIsolated { run.project = overlay.pointForCoordinate }
            }, completion: { result in
                MainActor.assumeIsolated {
                    switch result {
                    case .success(let image):
                        guard let project = run.project else {
                            run.finish(.failure(Failure.failed("no projection")))
                            return
                        }
                        run.finish(.success(RenderedBase(image: image, project: { project($0.coordinate) }, imagery: false, note: note)))
                    case .failure(let error):
                        run.finish(.failure(Failure.failed(error.localizedDescription)))
                    }
                }
            })
        }
    }
}

/// Keeps the snapshotter alive until it answers, and answers the caller once: the snapshot or
/// the timeout, whichever comes first.
private final class SnapshotRun {
    private var snapshotter: Snapshotter?
    private var continuation: CheckedContinuation<RenderedBase, Error>?
    var project: ((CLLocationCoordinate2D) -> CGPoint)?

    init(snapshotter: Snapshotter, continuation: CheckedContinuation<RenderedBase, Error>) {
        self.snapshotter = snapshotter
        self.continuation = continuation
    }

    func finish(_ result: Result<RenderedBase, Error>) {
        guard let continuation else { return }
        self.continuation = nil
        snapshotter = nil
        continuation.resume(with: result)
    }
}

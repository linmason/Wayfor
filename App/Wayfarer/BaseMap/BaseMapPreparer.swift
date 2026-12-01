@preconcurrency import MapboxMaps
import GeoKit
import Observation
import SitePack
import UIKit

/// Gets a site's base map ready at import (spec B2, B3):
///
/// 1. An offline tile region over every leg plus `offlineMargin_m`, so the overview needs no network.
/// 2. `AreaExtractor`: a Mapbox map is driven over the site, and the parks, water and busy areas
///    in its loaded tiles are kept as `areas.json`, so compass arcs need no map on screen.
@Observable
final class BaseMapPreparer {
    private(set) var progress: Double?
    private(set) var status = ""
    private(set) var lastError: String?
    /// The map the extractor drives; the Base map screen shows it.
    @ObservationIgnored let container = UIView()
    @ObservationIgnored private var mapView: MapView?
    @ObservationIgnored private var cancelables = Set<AnyCancelable>()

    static let zoomRange: ClosedRange<UInt8> = 10 ... 16
    static var styleURL: URL? { Bundle.main.url(forResource: "wayfarer-base", withExtension: "json") }
    /// The bundled style's street layers, which the `faintStreets` setting shows or hides.
    static let streetLayerIDs = ["streets-minor", "streets-major"]

    static func showStreets(_ visible: Bool, on map: MapboxMap) {
        for id in streetLayerIDs {
            try? map.setLayerProperty(for: id, property: "visibility", value: visible ? "visible" : "none")
        }
    }

    var isRunning: Bool { progress != nil }

    func regionID(for item: PackStore.Installed) -> String { "site-\(item.sha256.prefix(12))" }

    /// The site's bounding box: every leg's paths, widened by `offlineMargin_m`.
    static func bounds(of pack: SitePack) -> (southWest: LatLon, northEast: LatLon) {
        let points = pack.legs.values.flatMap { leg in leg.pathIDs.compactMap { leg.path($0) }.flatMap(\.points) }
        let lats = points.map(\.lat), lons = points.map(\.lon)
        let margin = pack.settings.offlineMargin_m
        let sw = LatLon(lat: lats.min() ?? 0, lon: lons.min() ?? 0), ne = LatLon(lat: lats.max() ?? 0, lon: lons.max() ?? 0)
        let south = Geo.destination(from: sw, bearing: 180, distance: margin), west = Geo.destination(from: sw, bearing: 270, distance: margin)
        let north = Geo.destination(from: ne, bearing: 0, distance: margin), east = Geo.destination(from: ne, bearing: 90, distance: margin)
        return (LatLon(lat: south.lat, lon: west.lon), LatLon(lat: north.lat, lon: east.lon))
    }

    func prepare(_ item: PackStore.Installed, packs: PackStore) async {
        guard let pack = item.pack, !isRunning, let styleURL = Self.styleURL,
              let styleJSON = try? String(contentsOf: styleURL, encoding: .utf8) else { return }
        lastError = nil
        progress = 0
        defer { progress = nil }
        let box = Self.bounds(of: pack)

        status = "Downloading the offline region"
        if let error = await downloadRegion(id: regionID(for: item), box: box, styleURL: styleURL) {
            lastError = "Offline region: \(error)"
            status = "Failed"
            return
        }

        status = "Reading parks, water and busy areas"
        do {
            let areas = try await extractAreas(box: box, styleJSON: styleJSON)
            packs.saveAreas(AreaSet(packSHA256: item.sha256, areas: areas), for: item.id)
            let counts = Dictionary(grouping: areas, by: \.kind).mapValues(\.count)
            status = "Ready: \(AreaSet.describe(counts))"
        } catch {
            lastError = "Areas: \(error.localizedDescription)"
            status = "Failed"
        }
    }

    // MARK: Offline region

    private func downloadRegion(id: String, box: (southWest: LatLon, northEast: LatLon), styleURL: URL) async -> String? {
        guard let styleURI = StyleURI(url: styleURL) else { return "bad style URL" }
        let descriptor = OfflineManager().createTilesetDescriptor(for: TilesetDescriptorOptions(
            styleURI: styleURI, zoomRange: Self.zoomRange, tilesets: ["mapbox://mapbox.mapbox-streets-v8"]))
        let sw = box.southWest.coordinate, ne = box.northEast.coordinate
        let ring = [sw, CLLocationCoordinate2D(latitude: sw.latitude, longitude: ne.longitude), ne,
                    CLLocationCoordinate2D(latitude: ne.latitude, longitude: sw.longitude), sw]
        guard let options = TileRegionLoadOptions(geometry: .polygon(Polygon([ring])), descriptors: [descriptor], acceptExpired: true) else {
            return "invalid load options"
        }
        let sink = ProgressHop { [weak self] fraction in self?.progress = fraction * 0.8 }
        let result: Result<TileRegion, Error> = await withCheckedContinuation { continuation in
            _ = TileStore.default.loadTileRegion(forId: id, loadOptions: options, progress: { p in
                sink.send(p.requiredResourceCount == 0 ? 0 : Double(p.completedResourceCount) / Double(p.requiredResourceCount))
            }, completion: { continuation.resume(returning: $0) })
        }
        switch result {
        case .success: return nil
        case .failure(let error): return String(describing: error)
        }
    }

    // MARK: Area extraction

    private func extractAreas(box: (southWest: LatLon, northEast: LatLon), styleJSON: String) async throws -> [AreaSet.Area] {
        mapView?.removeFromSuperview()
        cancelables.removeAll()
        let view = MapView(frame: container.bounds, mapInitOptions: MapInitOptions(styleJSON: styleJSON))
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.ornaments.options.scaleBar.visibility = .hidden
        view.ornaments.options.compass.visibility = .hidden
        container.addSubview(view)
        mapView = view
        let corners = [box.southWest.coordinate, box.northEast.coordinate]
        if let camera = try? view.mapboxMap.camera(for: corners, camera: CameraOptions(bearing: 0, pitch: 0),
                                                    coordinatesPadding: .zero, maxZoom: 16, offset: nil) {
            view.mapboxMap.setCamera(to: camera)
        }
        await waitForIdle(view.mapboxMap, timeout: .seconds(30))
        progress = 0.9

        var areas: [AreaSet.Area] = []
        let park: Any = ["match", ["get", "class"], ["park", "grass", "wood", "pitch"], true, false]
        let busy: Any = ["==", ["get", "class"], "commercial_area"]
        areas += try await query(view.mapboxMap, layer: "landuse", filter: park, kind: .park)
        areas += try await query(view.mapboxMap, layer: "landuse", filter: busy, kind: .busy)
        areas += try await query(view.mapboxMap, layer: "water", filter: true, kind: .water)
        return areas
    }

    private func query(_ map: MapboxMap, layer: String, filter: Any, kind: AreaSet.Kind) async throws -> [AreaSet.Area] {
        let options = SourceQueryOptions(sourceLayerIds: [layer], filter: filter)
        // Features become plain areas inside the callback, so only Sendable values cross over.
        return try await withCheckedThrowingContinuation { continuation in
            map.querySourceFeatures(for: "streets", options: options) { result in
                continuation.resume(with: result.map { features in features.flatMap { Self.areas(from: $0, kind: kind) } })
            }
        }
    }

    private nonisolated static func areas(from feature: QueriedSourceFeature, kind: AreaSet.Kind) -> [AreaSet.Area] {
        func ring(_ coordinates: [CLLocationCoordinate2D]) -> AreaSet.Area {
            AreaSet.Area(kind: kind, ring: coordinates.map { LatLon(lat: $0.latitude, lon: $0.longitude) })
        }
        switch feature.queriedFeature.feature.geometry {
        case .polygon(let polygon)?: return polygon.coordinates.prefix(1).map(ring)
        case .multiPolygon(let multi)?: return multi.coordinates.compactMap(\.first).map(ring)
        default: return []
        }
    }

    private func waitForIdle(_ map: MapboxMap, timeout: Duration) async {
        let once = Once()
        map.onMapIdle.observeNext { _ in MainActor.assumeIsolated { once.finish() } }.store(in: &cancelables)
        await withCheckedContinuation { continuation in
            once.continuation = continuation
            Task { @MainActor in
                try? await Task.sleep(for: timeout)
                once.finish()
            }
        }
    }
}

private final class Once {
    var continuation: CheckedContinuation<Void, Never>?
    func finish() {
        continuation?.resume()
        continuation = nil
    }
}

/// Hops progress from a TileStore worker thread to the main actor.
private final class ProgressHop: Sendable {
    private let handler: @MainActor @Sendable (Double) -> Void
    init(_ handler: @escaping @MainActor @Sendable (Double) -> Void) { self.handler = handler }
    nonisolated func send(_ fraction: Double) { Task { @MainActor in handler(fraction) } }
}

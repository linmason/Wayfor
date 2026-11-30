@preconcurrency import MapboxMaps
import Observation
import SitePack
import StudyLog
import SwiftUI
import UIKit

/// Spike #9. Loads the bundled base style online, clears the temporary map cache, downloads a
/// tile region over the Oslo dev site, then cuts the Mapbox stack off the network
/// (`OfflineSwitch`, which works the same in the Simulator and on the phone) and loads three
/// fresh maps: the online view again (compared pixel by pixel with the online image), a view
/// inside the region never shown online, and a control outside every downloaded tile.
///
/// Pass: both offline views inside the region draw map content, and the control stays blank.
/// On the iPhone, repeat it in flight mode (spec §10.1).
@Observable
final class MapboxOfflineSpike {
    struct Step: Identifiable {
        let id = UUID()
        let name: String
        var ok: Bool
        var detail: String
        var image: UIImage?
    }

    private(set) var steps: [Step] = []
    private(set) var isRunning = false
    private(set) var status = "Not run yet"
    private(set) var downloadProgress: Double?
    /// The view the current map is shown in.
    @ObservationIgnored let container = UIView()

    @ObservationIgnored private var mapView: MapView?
    @ObservationIgnored private var cancelables = Set<AnyCancelable>()
    private let log: SpikeLog

    static let regionID = "spike-oslo"
    /// The Oslo dev site (build plan Phase 2: base near Rådhusplassen, routes toward Bjørvika and
    /// Slottsparken), as south-west and north-east corners, widened by `offlineMargin_m`.
    static let siteSouthWest = CLLocationCoordinate2D(latitude: 59.9060, longitude: 10.7200)
    static let siteNorthEast = CLLocationCoordinate2D(latitude: 59.9200, longitude: 10.7560)
    static let zoomRange: ClosedRange<UInt8> = 10...16
    /// Background colour of wayfarer-base.json, to measure how much of a snapshot has map content.
    static let background: (r: UInt8, g: UInt8, b: UInt8) = (0xF1, 0xEE, 0xE8)

    static let onlineView = CameraOptions(center: CLLocationCoordinate2D(latitude: 59.9116, longitude: 10.7335), zoom: 15, bearing: 180, pitch: 50)
    /// Slottsparken, inside the region, north of the online view, which faces south.
    static let insideView = CameraOptions(center: CLLocationCoordinate2D(latitude: 59.9172, longitude: 10.7275), zoom: 16, bearing: 0, pitch: 0)
    /// The control has to lie outside every downloaded tile, not just outside the box: the region's
    /// lowest zoom has the biggest tiles (a z10 tile is about 20 km wide in Oslo), and Mapbox
    /// over-zooms them where no finer tile exists. So it sits two lowest-zoom tiles east of the box.
    static var outsideView: CameraOptions {
        let tiles = pow(2, Double(zoomRange.lowerBound))
        let eastTile = ((siteNorthEast.longitude + 180) / 360 * tiles).rounded(.down)
        let longitude = (eastTile + 2.5) / tiles * 360 - 180
        let latitude = (siteSouthWest.latitude + siteNorthEast.latitude) / 2
        return CameraOptions(center: CLLocationCoordinate2D(latitude: latitude, longitude: longitude), zoom: 16, bearing: 0, pitch: 0)
    }

    init(log: SpikeLog) {
        self.log = log
        container.backgroundColor = .secondarySystemBackground
    }

    var styleURL: URL? { Bundle.main.url(forResource: "wayfarer-base", withExtension: "json") }

    func run() async {
        guard !isRunning else { return }
        guard DeviceInfo.hasMapboxToken else {
            status = "No Mapbox token: add MAPBOX_TOKEN to Config/Secrets.xcconfig and rebuild."
            log.result(.mapboxOffline, summary: "Not run: no Mapbox token")
            return
        }
        guard let styleURL, let styleJSON = try? String(contentsOf: styleURL, encoding: .utf8) else {
            status = "wayfarer-base.json is missing from the app bundle."
            return
        }
        isRunning = true
        steps = []
        defer {
            OfflineSwitch.shared.isMapboxStackConnected = true
            isRunning = false
        }
        OfflineSwitch.shared.isMapboxStackConnected = true
        log.log(.mapboxOffline, "start", [("region", .string(Self.regionID)), ("zoom", .string("\(Self.zoomRange.lowerBound)-\(Self.zoomRange.upperBound)"))])

        // 1. Online.
        status = "Loading the style online"
        let online = await showMap(styleJSON: styleJSON, camera: Self.onlineView, timeout: .seconds(40))
        record("Online", online, expectContent: true)

        // 2. Clear the temporary cache so the offline maps can only use the tile region.
        status = "Clearing the temporary map cache"
        removeMap()
        let clearError = await Self.clearTemporaryData()
        steps.append(Step(name: "Clear cache", ok: clearError == nil, detail: clearError ?? "Cleared"))
        log.log(.mapboxOffline, "clear_cache", [("error", clearError.map(StudyLog.JSONValue.string) ?? .null)])

        // 3. Download the tile region.
        status = "Downloading the tile region"
        let download = await downloadRegion(styleURL: styleURL)
        steps.append(Step(name: "Tile region", ok: download.ok, detail: download.detail))
        log.log(.mapboxOffline, "tile_region", download.fields)

        // 4. Offline: the online view again, from the tile region only.
        OfflineSwitch.shared.isMapboxStackConnected = false
        status = "Offline: loading the online view again"
        let same = await showMap(styleJSON: styleJSON, camera: Self.onlineView, timeout: .seconds(20))
        record("Offline, same view as online", same, expectContent: true)
        // Mean difference 0–255. Near 0: offline draws what online drew. The pitched view's far
        // edge lies outside the box and is drawn from coarser tiles, so a small difference is fine.
        let sameVsOnline = online.image.flatMap { a in same.image.map { ImageCompare.meanDifference(a, $0) } } ?? .nan

        // 5. Offline, inside the region, a view never shown online.
        status = "Offline: loading inside the region"
        let inside = await showMap(styleJSON: styleJSON, camera: Self.insideView, timeout: .seconds(20))
        record("Offline, inside region", inside, expectContent: true)

        // 6. Offline, outside every downloaded tile (control: should stay blank).
        status = "Offline: loading outside the region"
        let outside = await showMap(styleJSON: styleJSON, camera: Self.outsideView, timeout: .seconds(15))
        record("Offline, outside region (control)", outside, expectContent: false)

        OfflineSwitch.shared.isMapboxStackConnected = true
        let pass = online.drawn > 0.05 && same.drawn > 0.05 && inside.drawn > 0.05 && outside.drawn < 0.01
        let summary = String(format: "%@: online %.0f%% drawn; offline same view %.0f%% (differs from online by %.1f), inside %.0f%%, control %.0f%%; region %@",
                             pass ? "Pass" : "Fail", online.drawn * 100, same.drawn * 100, sameVsOnline, inside.drawn * 100,
                             outside.drawn * 100, download.detail)
        status = summary
        let control = Self.outsideView.center ?? CLLocationCoordinate2D()
        log.result(.mapboxOffline, summary: summary, [
            ("pass", .bool(pass)),
            ("online_drawn", .rounded(online.drawn, places: 3)),
            ("same_view_drawn", .rounded(same.drawn, places: 3)),
            ("same_vs_online", .rounded(sameVsOnline, places: 2)),
            ("inside_drawn", .rounded(inside.drawn, places: 3)),
            ("outside_drawn", .rounded(outside.drawn, places: 3)),
            ("control_lat", .rounded(control.latitude, places: 4)),
            ("control_lon", .rounded(control.longitude, places: 4)),
            ("descriptor", .string(download.approach)),
        ])
    }

    /// Removes the downloaded region, so the check can start from scratch.
    func removeRegion() async {
        let error: String? = await withCheckedContinuation { continuation in
            TileStore.default.removeRegion(forId: Self.regionID) { result in
                switch result {
                case .success: continuation.resume(returning: nil)
                case .failure(let error): continuation.resume(returning: String(describing: error))
                }
            }
        }
        status = error.map { "Remove failed: \($0)" } ?? "Tile region removed"
        log.log(.mapboxOffline, "remove_region", [("error", error.map(StudyLog.JSONValue.string) ?? .null)])
    }

    func setFaintStreets(_ visible: Bool) {
        try? mapView?.mapboxMap.setLayerProperty(for: "streets-faint", property: "visibility", value: visible ? "visible" : "none")
    }

    // MARK: Steps

    private struct MapLoad {
        var idle = false
        var ms = 0
        var errors: [String] = []
        var drawn = 0.0
        var image: UIImage?
    }

    private func record(_ name: String, _ load: MapLoad, expectContent: Bool) {
        let ok = expectContent ? load.drawn > 0.05 : load.drawn < 0.01
        let errors = load.errors.isEmpty ? "no errors" : "\(load.errors.count) errors, first: \(load.errors[0])"
        let detail = String(format: "%@, %ld ms, %.0f%% drawn, %@", load.idle ? "idle" : "timed out", load.ms, load.drawn * 100, errors)
        steps.append(Step(name: name, ok: ok, detail: detail, image: load.image))
        log.log(.mapboxOffline, "map_load", [
            ("step", .string(name)), ("idle", .bool(load.idle)), ("load_ms", .int(Int64(load.ms))),
            ("drawn", .rounded(load.drawn, places: 3)), ("errors", .array(load.errors.prefix(5).map(StudyLog.JSONValue.string))),
            ("error_count", .int(Int64(load.errors.count))),
        ])
        if let data = load.image?.pngData() {
            let file = name.lowercased().replacingOccurrences(of: "[^a-z]+", with: "-", options: .regularExpression)
                .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
            try? data.write(to: log.subfolder("mapbox").appending(path: "\(file).png"), options: .atomic)
        }
    }

    private func showMap(styleJSON: String, camera: CameraOptions, timeout: Duration) async -> MapLoad {
        removeMap()
        let options = MapInitOptions(cameraOptions: camera, styleURI: nil, styleJSON: styleJSON)
        let view = MapView(frame: container.bounds, mapInitOptions: options)
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.ornaments.options.scaleBar.visibility = .hidden
        view.ornaments.options.compass.visibility = .hidden
        container.addSubview(view)
        mapView = view

        var load = MapLoad()
        let start = ContinuousClock.now
        let collector = ErrorCollector()
        view.mapboxMap.onMapLoadingError.observe { error in
            collector.errors.append("\(error.type): \(error.message)")
        }.store(in: &cancelables)
        load.idle = await waitForIdle(view.mapboxMap, timeout: timeout)
        load.ms = Int(LegClock.milliseconds(ContinuousClock.now - start))
        try? await Task.sleep(for: .milliseconds(500))
        load.errors = collector.errors
        load.image = try? view.snapshot(includeOverlays: false)
        if let image = load.image {
            load.drawn = ImageCompare.fractionDiffering(image, from: Self.background)
        }
        return load
    }

    private func removeMap() {
        cancelables.removeAll()
        mapView?.removeFromSuperview()
        mapView = nil
    }

    private struct Download {
        var ok: Bool
        var detail: String
        var approach: String
        var fields: [(String, StudyLog.JSONValue)]
    }

    /// Tries the tileset descriptor two ways: from the bundled style's file URL plus the Streets v8
    /// tileset, then, if that fails, from Mapbox Streets with the tileset added.
    private func downloadRegion(styleURL: URL) async -> Download {
        let attempts: [(String, StyleURI?)] = [
            ("bundled style file + streets-v8", StyleURI(url: styleURL)),
            ("mapbox streets style + streets-v8", .streets),
        ]
        var lastError = "no attempt"
        for (approach, styleURI) in attempts {
            guard let styleURI else { continue }
            let descriptorOptions = TilesetDescriptorOptions(styleURI: styleURI, zoomRange: Self.zoomRange,
                                                             tilesets: ["mapbox://mapbox.mapbox-streets-v8"])
            let descriptor = OfflineManager().createTilesetDescriptor(for: descriptorOptions)
            let ring = [
                Self.siteSouthWest,
                CLLocationCoordinate2D(latitude: Self.siteSouthWest.latitude, longitude: Self.siteNorthEast.longitude),
                Self.siteNorthEast,
                CLLocationCoordinate2D(latitude: Self.siteNorthEast.latitude, longitude: Self.siteSouthWest.longitude),
                Self.siteSouthWest,
            ]
            guard let loadOptions = TileRegionLoadOptions(geometry: .polygon(Polygon([ring])), descriptors: [descriptor], acceptExpired: true) else {
                lastError = "invalid load options"
                continue
            }
            let start = ContinuousClock.now
            let progressSink = ProgressSink { [weak self] fraction in self?.downloadProgress = fraction }
            let result: Result<(count: UInt64, bytes: UInt64), Error> = await withCheckedContinuation { continuation in
                _ = TileStore.default.loadTileRegion(forId: Self.regionID, loadOptions: loadOptions, progress: { progress in
                    let fraction = progress.requiredResourceCount == 0 ? 0 : Double(progress.completedResourceCount) / Double(progress.requiredResourceCount)
                    progressSink.send(fraction)
                }, completion: { result in
                    continuation.resume(returning: result.map { region in
                        (count: UInt64(region.completedResourceCount), bytes: UInt64(region.completedResourceSize))
                    })
                })
            }
            downloadProgress = nil
            let ms = Int64(LegClock.milliseconds(ContinuousClock.now - start))
            switch result {
            case .success(let region):
                let detail = "\(region.count) resources, \(ByteCountFormatter.string(fromByteCount: Int64(region.bytes), countStyle: .file)), \(ms) ms via \(approach)"
                return Download(ok: region.count > 0, detail: detail, approach: approach, fields: [
                    ("ok", true), ("approach", .string(approach)), ("resources", .int(Int64(region.count))),
                    ("bytes", .int(Int64(region.bytes))), ("download_ms", .int(ms)),
                ])
            case .failure(let error):
                lastError = "\(approach): \(error)"
                log.log(.mapboxOffline, "tile_region_attempt_failed", [("approach", .string(approach)), ("error", .string(String(describing: error)))])
            }
        }
        return Download(ok: false, detail: "failed: \(lastError)", approach: "none", fields: [("ok", false), ("error", .string(lastError))])
    }

    private func waitForIdle(_ map: MapboxMap, timeout: Duration) async -> Bool {
        let once = OnceFlag()
        let idle = map.onMapIdle.observeNext { _ in
            MainActor.assumeIsolated { once.finish(true) }
        }
        idle.store(in: &cancelables)
        return await withCheckedContinuation { continuation in
            once.continuation = continuation
            Task { @MainActor in
                try? await Task.sleep(for: timeout)
                once.finish(false)
            }
        }
    }

    private static func clearTemporaryData() async -> String? {
        await withCheckedContinuation { continuation in
            MapboxMap.clearData { error in
                continuation.resume(returning: error.map { String(describing: $0) })
            }
        }
    }
}

/// Resumes a continuation once, whichever of the idle event or the timeout comes first.
private final class OnceFlag {
    var continuation: CheckedContinuation<Bool, Never>?

    func finish(_ value: Bool) {
        continuation?.resume(returning: value)
        continuation = nil
    }
}

private final class ErrorCollector {
    var errors: [String] = []
}

/// Hops download progress, reported on a TileStore worker thread, to the main actor.
private final class ProgressSink: Sendable {
    private let handler: @MainActor @Sendable (Double) -> Void

    init(_ handler: @escaping @MainActor @Sendable (Double) -> Void) {
        self.handler = handler
    }

    nonisolated func send(_ fraction: Double) {
        Task { @MainActor in handler(fraction) }
    }
}

struct MapboxContainerView: UIViewRepresentable {
    let container: UIView

    func makeUIView(context: Context) -> UIView { container }
    func updateUIView(_ uiView: UIView, context: Context) {}
}

struct MapboxOfflineSpikeView: View {
    let spike: MapboxOfflineSpike
    @Environment(AppModel.self) private var model
    @State private var faintStreets = false

    var body: some View {
        // The map sits outside the Form so it never leaves the window when the list scrolls.
        VStack(spacing: 0) {
            MapboxContainerView(container: spike.container)
                .frame(height: 260)
                .accessibilityLabel("Base map preview")
            form
        }
    }

    private var form: some View {
        Form {
            SpikeHeader(check: .mapboxOffline)
            Section {
                Button(spike.isRunning ? "Running…" : "Run online → offline check") {
                    Task { await spike.run() }
                }
                .disabled(spike.isRunning)
                .accessibilityIdentifier("mapbox.run")
                if let progress = spike.downloadProgress {
                    ProgressView(value: progress) { Text("Downloading tiles") }
                }
                Text(spike.status).font(.callout).foregroundStyle(.secondary)
                    .accessibilityIdentifier("mapbox.status")
                Toggle("Faint streets", isOn: $faintStreets)
                    .onChange(of: faintStreets) { _, on in spike.setFaintStreets(on) }
                Button("Remove the tile region", role: .destructive) {
                    Task { await spike.removeRegion() }
                }
                .disabled(spike.isRunning)
            } footer: {
                Text("On the iPhone, also run it once in flight mode. Snapshots go to Spike/mapbox.")
            }

            if !spike.steps.isEmpty {
                Section("Steps") {
                    ForEach(spike.steps) { step in
                        VStack(alignment: .leading, spacing: 6) {
                            Label(step.name, systemImage: step.ok ? "checkmark.circle.fill" : "xmark.octagon.fill")
                                .foregroundStyle(step.ok ? .green : .red)
                                .accessibilityLabel("\(step.name): \(step.ok ? "passed" : "failed")")
                            Text(step.detail).font(.caption).foregroundStyle(.secondary)
                            if let image = step.image {
                                Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 160)
                                    .accessibilityLabel("\(step.name) snapshot")
                            }
                        }
                    }
                }
            }
        }
        .task {
            if model.launch.runSpike == SpikeCheck.mapboxOffline.launchName, spike.steps.isEmpty, !spike.isRunning {
                try? await Task.sleep(for: .seconds(1))
                await spike.run()
            }
        }
    }
}

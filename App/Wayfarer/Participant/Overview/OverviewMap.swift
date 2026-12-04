// Restricted: hiding the attribution button, allowed because OverviewView shows the attribution as text.
@_spi(Restricted) @preconcurrency import MapboxMaps
import GeoKit
import NavEngine
import Observation
import ParticipantPlan
import SitePack
import SwiftUI
import UIKit
import os

/// Turns coordinates into points on the overview map, for the SwiftUI overlay. `version` changes
/// with the camera, so the overlay re-places itself.
@Observable
final class MapProjection {
    private(set) var version = 0
    private(set) var bearing: Double = 0
    /// The turns whose windows fuse into capsules once the camera arrives (`CapsuleLayout`).
    private(set) var groups: [[String]] = []
    /// The stage pictures to show through the windows (`StageImagery`), the one being left first:
    /// while the map eases, it still covers ground the new one doesn't.
    private(set) var stages: [String] = []
    @ObservationIgnored weak var map: MapboxMap?

    func point(_ c: LatLon) -> CGPoint? {
        _ = version
        guard let map else { return nil }
        let p = map.point(for: c.coordinate)
        return p.x.isFinite && p.y.isFinite && p.x > -1000 ? p : nil
    }

    func cameraChanged(bearing: Double) {
        self.bearing = bearing
        version += 1
    }

    func planned(groups: [[String]], stage: String?) {
        if groups != self.groups { self.groups = groups }
        if let stage, stage != stages.last { stages = Array((stages.filter { $0 != stage } + [stage]).suffix(2)) }
    }
}

/// The overview's Mapbox map (spec V1.1–V1.2): the bundled base style. The route and the
/// alternatives are drawn over it by `OverviewView`, at one width over map and imagery alike. It
/// doesn't move with the finger; it reframes only when told.
struct OverviewMapView: UIViewRepresentable {
    let model: ParticipantModel
    let projection: MapProjection
    let imagery: StageImagery
    /// Space the bubbles need around the framed points (V1.1: 24 pt margin plus bubble radius).
    let padding: UIEdgeInsets

    func makeCoordinator() -> Coordinator { Coordinator(projection: projection, imagery: imagery) }

    func makeUIView(context: Context) -> MapView {
        let json = BaseMapPreparer.styleURL.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        let view = MapView(frame: .zero, mapInitOptions: MapInitOptions(styleJSON: json))
        view.gestures.options.panEnabled = false
        view.gestures.options.pinchEnabled = false
        view.gestures.options.rotateEnabled = false
        view.gestures.options.pitchEnabled = false
        view.gestures.options.doubleTapToZoomInEnabled = false
        view.gestures.options.doubleTouchToZoomOutEnabled = false
        view.gestures.options.quickZoomEnabled = false
        view.ornaments.options.scaleBar.visibility = .hidden
        view.ornaments.options.compass.visibility = .hidden
        // The attribution button opens links out of the app, so participant mode can't have it
        // (AT13). Mapbox allows that when the attribution is shown another way: OverviewView
        // writes it beside the logo.
        view.ornaments.options.attributionButton.visibility = .hidden
        view.accessibilityElementsHidden = true
        projection.map = view.mapboxMap
        let coordinator = context.coordinator
        view.mapboxMap.onStyleLoaded.observeNext { _ in
            MainActor.assumeIsolated {
                coordinator.styleReady = true
                // The bundled style can load before the view is laid out: update on the next run loop.
                DispatchQueue.main.async { coordinator.update(view, model: model, padding: padding, force: true) }
            }
        }.store(in: &coordinator.cancelables)
        view.mapboxMap.onCameraChanged.observe { event in
            MainActor.assumeIsolated { projection.cameraChanged(bearing: event.cameraState.bearing) }
        }.store(in: &coordinator.cancelables)
        return view
    }

    /// Runs on every engine update; it only reframes when the frame token changed.
    func updateUIView(_ view: MapView, context: Context) {
        _ = model.frameToken
        _ = model.nav
        context.coordinator.update(view, model: model, padding: padding, force: false)
    }

    final class Coordinator {
        static let log = Logger(subsystem: "com.linmason.wayfor", category: "overview")
        var cancelables = Set<AnyCancelable>()
        var styleReady = false
        private var framed = -1
        /// The camera the map is at or easing to, its stage picture, and the windows the capsules were planned for.
        private var target: CameraOptions?
        private var targetKey = ""
        private var laidOut = ""
        private var plannedFor = ""
        private let projection: MapProjection
        private let imagery: StageImagery

        init(projection: MapProjection, imagery: StageImagery) {
            self.projection = projection
            self.imagery = imagery
        }

        func update(_ view: MapView, model: ParticipantModel, padding: UIEdgeInsets, force: Bool) {
            // An inline style can finish loading inside MapView's init, before onStyleLoaded is observed.
            if !styleReady, view.mapboxMap?.isStyleLoaded == true { styleReady = true }
            guard styleReady, let nav = model.nav, view.bounds.width > 0, let map = view.mapboxMap else { return }
            // The safe area settles after the first layout, changing the padding: fit again at once
            // whenever the view or its padding changes, so a stage always gets the same camera.
            let layout = "\(Int(view.bounds.width))x\(Int(view.bounds.height))|\(Int(padding.top)),\(Int(padding.left)),\(Int(padding.bottom)),\(Int(padding.right))"
            let force = force || framed < 0 || layout != laidOut
            laidOut = layout
            if force { BaseMapPreparer.showStreets(model.settings.faintStreets, on: map) }
            // Camera: only when the frame token changes (V1.1).
            var ease: CameraOptions?
            if force || framed != model.frameToken {
                framed = model.frameToken
                let framing = OverviewPlan.framing(leg: model.leg, state: nav)
                if let camera = fit(map, bounds: view.bounds, coordinates: framing.coordinates.map(\.coordinate),
                                    bearing: framing.bearing, pitch: model.settings.overviewPitch_deg, padding: padding) {
                    target = camera
                    targetKey = key(framing, model: model, bounds: view.bounds, padding: padding)
                    Self.log.debug("frame \(self.framed) stage \(self.targetKey, privacy: .public) layout \(layout, privacy: .public)")
                    if force {
                        map.setCamera(to: camera)
                    } else {
                        ease = camera
                    }
                }
            }
            // Capsules and imagery: at each reframe, and whenever the windows change in between
            // (reaching a turn drops it before the engine counts it as passed, and the next one grows).
            let shown = OverviewPlan.bubbles(leg: model.leg, state: nav, settings: model.settings).filter(\.window)
            let signature = "\(framed)|\(targetKey)|" + shown.map { "\($0.id):\(Int($0.diameter))" }.joined(separator: ",")
            if signature != plannedFor, let target {
                plannedFor = signature
                plan(map, bounds: view.bounds, camera: target, key: targetKey, model: model, nav: nav, padding: padding)
            }
            // After planning, whose trial cameras would otherwise land mid-ease.
            if let ease { view.camera.ease(to: ease, duration: 0.6) }
        }

        /// Which turns fuse into capsules once the camera arrives, and the stage pictures wanted: this
        /// stage's now, the next one's soon, so it is ready when the walker passes the next turn.
        /// Both are measured under trial cameras, set and undone before the next frame draws.
        private func plan(_ map: MapboxMap, bounds: CGRect, camera: CameraOptions, key: String, model: ParticipantModel,
                          nav: NavState, padding: UIEdgeInsets) {
            let original = CameraOptions(cameraState: map.cameraState)
            map.setCamera(to: camera)
            let groups = CapsuleLayout.groups(map: map, leg: model.leg, state: nav, settings: model.settings)
            let now = shot(map, bounds: bounds, key: key)
            var soon: [StageImagery.Shot] = []
            // Off the route the camera follows the walker, so the next stage can't be known yet.
            if nav.phase != .offRoute, let later = CapsulePlan.nextStage(leg: model.leg, state: nav) {
                let framing = OverviewPlan.framing(leg: model.leg, state: later)
                if let next = fit(map, bounds: bounds, coordinates: framing.coordinates.map(\.coordinate), bearing: framing.bearing,
                                  pitch: model.settings.overviewPitch_deg, padding: padding) {
                    map.setCamera(to: next)
                    if let shot = shot(map, bounds: bounds, key: self.key(framing, model: model, bounds: bounds, padding: padding)) {
                        soon.append(shot)
                    }
                }
            }
            map.setCamera(to: original)
            Self.log.debug("capsules \(groups.map { $0.joined(separator: "+") }, privacy: .public) stage \(key, privacy: .public) next \(soon.map(\.key), privacy: .public)")
            projection.planned(groups: groups, stage: now?.key)
            imagery.want(now: now, soon: soon)
        }

        /// The stage's key, from everything its camera is fitted from.
        private func key(_ framing: (bearing: Double, coordinates: [LatLon]), model: ParticipantModel, bounds: CGRect,
                         padding: UIEdgeInsets) -> String {
            StageImagery.key(framing: framing.coordinates, bearing: framing.bearing, pitch: model.settings.overviewPitch_deg,
                             size: bounds.size, padding: padding, first: imagery.snapshots.first)
        }

        /// The map's current camera as a stage picture to take: the camera, and four ground points
        /// spread over the view (where the windows can be) to map the picture back by.
        private func shot(_ map: MapboxMap, bounds: CGRect, key: String) -> StageImagery.Shot? {
            let state = map.cameraState
            let mid = CGPoint(x: bounds.midX, y: bounds.midY)
            guard let scale = CapsuleLayout.mapScale(map, at: mid) else { return nil }
            func ground(_ p: CGPoint) -> LatLon {
                let c = map.coordinate(for: p)
                return LatLon(lat: c.latitude, lon: c.longitude)
            }
            let anchors = [(0.15, 0.35), (0.85, 0.35), (0.85, 0.9), (0.15, 0.9)].map {
                ground(CGPoint(x: bounds.width * $0.0, y: bounds.height * $0.1))
            }
            let camera = StageImagery.Camera(centre: LatLon(lat: state.center.latitude, lon: state.center.longitude), zoom: state.zoom,
                                             bearing: state.bearing, pitch: state.pitch, top: state.padding.top, left: state.padding.left,
                                             bottom: state.padding.bottom, right: state.padding.right,
                                             width: bounds.width, height: bounds.height)
            return StageImagery.Shot(key: key, camera: camera, centre: ground(mid), scale: scale, anchors: anchors)
        }

        /// The camera that fits the points inside the padded view at this bearing and pitch.
        /// Mapbox's own fit leaves a pitched walk about two zoom levels too small, so this one
        /// measures where the points land and corrects zoom and centre a few times. The trial
        /// cameras are all set and undone before the next frame draws.
        private func fit(_ map: MapboxMap, bounds: CGRect, coordinates: [CLLocationCoordinate2D], bearing: Double,
                         pitch: Double, padding: UIEdgeInsets) -> CameraOptions? {
            let target = bounds.inset(by: padding)
            guard !coordinates.isEmpty, target.width > 0, target.height > 0,
                  var camera = try? map.camera(for: coordinates, camera: CameraOptions(bearing: bearing, pitch: 0),
                                               coordinatesPadding: padding, maxZoom: 18, offset: nil) else { return nil }
            let original = CameraOptions(cameraState: map.cameraState)
            camera.pitch = pitch
            // The padded area's centre is the camera's centre, so recentring moves the box onto it.
            camera.padding = padding
            for _ in 0..<6 {
                map.setCamera(to: camera)
                let zoom = map.cameraState.zoom
                let points = coordinates.map { map.point(for: $0) }
                // Mapbox marks a point it can't place with (-1, -1): step back out.
                if points.contains(where: { $0.x == -1 && $0.y == -1 }) {
                    camera.zoom = zoom - 0.5
                    continue
                }
                let xs = points.map(\.x), ys = points.map(\.y)
                let box = CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
                let scale = min(target.width / max(box.width, 1), target.height / max(box.height, 1))
                let step = log2(Double(scale))
                let offset = hypot(box.midX - target.midX, box.midY - target.midY)
                if abs(step) < 0.03 && offset < 2 { break }
                camera.center = map.coordinate(for: CGPoint(x: box.midX, y: box.midY))
                // Pitch makes the near edge grow faster than the far one: approach the fit from below.
                camera.zoom = min(18, zoom + (step > 0 ? step * 0.9 : step))
            }
            map.setCamera(to: original)
            return camera
        }
    }
}

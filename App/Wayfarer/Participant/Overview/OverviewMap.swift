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
}

/// The overview's Mapbox map (spec V1.1–V1.2): the bundled base style, the route in blue and the
/// alternatives dashed light blue. It doesn't move with the finger; it reframes only when told.
struct OverviewMapView: UIViewRepresentable {
    let model: ParticipantModel
    let projection: MapProjection
    /// Space the bubbles need around the framed points (V1.1: 24 pt margin plus bubble radius).
    let padding: UIEdgeInsets

    static let routeColor = UIColor(red: 0.17, green: 0.44, blue: 0.90, alpha: 1)
    static let altColor = UIColor(red: 0.56, green: 0.77, blue: 1.0, alpha: 1)

    func makeCoordinator() -> Coordinator { Coordinator() }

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

    /// Runs on every engine update; it only redraws or reframes when the path or frame token changed.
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
        private var drawnPath = ""

        func update(_ view: MapView, model: ParticipantModel, padding: UIEdgeInsets, force: Bool) {
            // An inline style can finish loading inside MapView's init, before onStyleLoaded is observed.
            if !styleReady, view.mapboxMap?.isStyleLoaded == true { styleReady = true }
            guard styleReady, let nav = model.nav, view.bounds.width > 0, let map = view.mapboxMap else { return }
            let force = force || framed < 0
            if force { BaseMapPreparer.showStreets(model.settings.faintStreets, on: map) }
            // Lines: the path being followed, and alternatives still ahead.
            let key = "\(nav.activePath)|\(nav.alternativeMinutes.keys.sorted())"
            if force || key != drawnPath {
                drawnPath = key
                let path = model.leg.path(nav.activePath) ?? model.leg.main
                setLine(map, id: "wf-route", coordinates: [path.points], color: OverviewMapView.routeColor, width: 7, dashed: false)
                let alts = model.leg.alternatives.filter { nav.alternativeMinutes[$0.id] != nil }.map(\.line.points)
                setLine(map, id: "wf-alts", coordinates: alts, color: OverviewMapView.altColor, width: 5, dashed: true)
            }
            // Camera: only when the frame token changes (V1.1).
            if force || framed != model.frameToken {
                framed = model.frameToken
                let framing = OverviewPlan.framing(leg: model.leg, state: nav)
                if let camera = fit(map, bounds: view.bounds, coordinates: framing.coordinates.map(\.coordinate),
                                    bearing: framing.bearing, pitch: model.settings.overviewPitch_deg, padding: padding) {
                    if force {
                        map.setCamera(to: camera)
                    } else {
                        view.camera.ease(to: camera, duration: 0.6)
                    }
                }
            }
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

        private func setLine(_ map: MapboxMap, id: String, coordinates: [[LatLon]], color: UIColor, width: Double, dashed: Bool) {
            let lines = coordinates.filter { $0.count > 1 }.map { LineString($0.map(\.coordinate)) }
            let data: GeoJSONSourceData = .geometry(.multiLineString(MultiLineString(lines.map(\.coordinates))))
            if map.sourceExists(withId: id) {
                map.updateGeoJSONSource(withId: id, data: data)
                return
            }
            var source = GeoJSONSource(id: id)
            source.data = data
            do { try map.addSource(source) } catch { Self.log.error("map source \(id, privacy: .public): \(String(describing: error), privacy: .public)") }
            var casing = LineLayer(id: "\(id)-casing", source: id)
            casing.lineColor = .constant(StyleColor(.white))
            casing.lineWidth = .constant(width + 4)
            casing.lineCap = .constant(.round)
            casing.lineJoin = .constant(.round)
            do { try map.addLayer(casing) } catch { Self.log.error("map layer \(id, privacy: .public)-casing: \(String(describing: error), privacy: .public)") }
            var layer = LineLayer(id: id, source: id)
            layer.lineColor = .constant(StyleColor(color))
            layer.lineWidth = .constant(width)
            layer.lineCap = .constant(dashed ? .butt : .round)
            layer.lineJoin = .constant(.round)
            if dashed { layer.lineDasharray = .constant([1.6, 1.2]) }
            do { try map.addLayer(layer) } catch { Self.log.error("map layer \(id, privacy: .public): \(String(describing: error), privacy: .public)") }
        }
    }
}

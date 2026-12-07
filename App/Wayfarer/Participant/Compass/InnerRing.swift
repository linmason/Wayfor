// Restricted: hiding the attribution button, allowed because the ring shows the attribution as text.
@_spi(Restricted) @preconcurrency import MapboxMaps
import GeoKit
import NavEngine
import ParticipantPlan
import SitePack
import SwiftUI
import UIKit

/// Compass mode's inner ring (V3.2–V3.3): centred on the walker, turning with the heading, about
/// `compassRadius_m` across its radius. Away from a turn it shows the base map, as the overview
/// does. While the next turn is inside it, the ring is that turn's bubble: it shows the turn's
/// picture from straight above (`RingShots`), Flyover or Mapbox Satellite, over the map, which
/// still shows until the picture is ready or if none can be had. The route, the alternatives and
/// the street already walked are drawn over both, at one width.
struct InnerRing: View {
    @Environment(StudyModel.self) private var study
    let model: ParticipantModel
    let geometry: CompassGeometry
    let heading: Double
    /// The screen's bottom safe area: the attribution sits above it.
    let bottomInset: CGFloat

    var body: some View {
        let nav = model.nav
        let walker = model.walker ?? nav.map { OverviewPlan.walkerPosition(leg: model.leg, state: $0) } ?? model.leg.main.start ?? model.leg.destination
        let scale = geometry.ringScale(settings: model.settings)
        let projection = RingProjection(walker: walker, heading: heading, centre: geometry.center, scale: scale)
        let _ = study.ringImagery.generation
        let turn = nav.flatMap { CompassPlan.ringTurn(leg: model.leg, state: $0, settings: model.settings, walker: model.walker) }
        let shot = turn.map { RingShots.shot($0, geometry: geometry, settings: model.settings, first: study.snapshots.first) }
        let shown = shot.flatMap { s in study.ringImagery.picture(s.key).map { (key: s.key, picture: $0) } }
        ZStack(alignment: .topLeading) {
            RingMapView(walker: walker, heading: heading, scale: scale, geometry: geometry,
                        streets: model.settings.faintStreets, logo: CGPoint(x: logoLeft, y: bottomInset + Self.logoGap))
                .frame(width: geometry.size.width, height: geometry.size.height)
            if let shown, let h = shown.picture.homography(projection.point) {
                // Hanging from the corner without sizing the ring, mapped onto the ground through its anchors.
                Color.clear
                    .overlay(alignment: .topLeading) {
                        Image(uiImage: shown.picture.image)
                            .resizable()
                            .frame(width: shown.picture.image.size.width, height: shown.picture.image.size.height)
                            .projectionEffect(h.projection)
                    }
                    .id(shown.key)
                    .transition(.opacity)
            }
            if let nav {
                RingLines(leg: model.leg, nav: nav, walked: CompassPlan.walked(leg: model.leg, state: nav, settings: model.settings),
                          projection: projection)
            }
            // The destination as a turn: its marker, as in its overview window.
            if let turn, turn.isDestination {
                DestinationMarker().position(projection.point(turn.coordinate))
            }
            // Mapbox's logo is the map's own; the attribution is text, since the button would lead out of the app.
            Text(verbatim: Self.attribution)
                .font(.system(size: 9))
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(shown == nil ? .black.opacity(0.55) : .white.opacity(0.85))
                .frame(width: Self.attributionWidth, alignment: .leading)
                .position(x: logoLeft + Self.logoSize.width + Self.attributionGap + Self.attributionWidth / 2,
                          y: geometry.size.height - bottomInset - Self.logoGap - Self.logoSize.height / 2)
        }
        .frame(width: geometry.size.width, height: geometry.size.height)
        .animation(.easeInOut(duration: 0.4), value: shown?.key)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(shown == nil ? "Map of your surroundings" : turn?.isDestination == true ? "Your destination from above" : "Your next turn from above")
    }

    static let attribution = "© Mapbox © OpenStreetMap"
    static let logoSize = CGSize(width: 85, height: 21)
    static let attributionGap: CGFloat = 6
    static let attributionWidth: CGFloat = 128
    /// Between the logo and the bottom safe area.
    static let logoGap: CGFloat = 8

    /// Where Mapbox's logo starts: with the attribution beside it, centred across the bottom of
    /// the ring, below the walker's circle.
    private var logoLeft: CGFloat {
        ((geometry.size.width - Self.logoSize.width - Self.attributionGap - Self.attributionWidth) / 2).rounded()
    }
}

/// Ground to the inner ring: the walker on the ring's centre, heading up, `scale` points per
/// metre. Within the ring it matches the base map's own projection to well under a point.
nonisolated struct RingProjection {
    let walker: LatLon
    let heading: Double
    let centre: CGPoint
    let scale: Double

    func point(_ p: LatLon) -> CGPoint {
        let d = Geo.distance(walker, p), b = (Geo.bearing(from: walker, to: p) - heading) * .pi / 180
        return CGPoint(x: centre.x + sin(b) * d * scale, y: centre.y - cos(b) * d * scale)
    }

    /// The Mapbox zoom that shows `scale` points per metre at a latitude.
    static func zoom(scale: Double, latitude: Double) -> Double {
        log2(scale * 40_075_016.686 * cos(latitude * .pi / 180) / 512)
    }
}

/// Compass mode's turn pictures: for each decision point and the destination, one picture from straight above, north
/// up, centred on it, at the inner ring's scale. They come down the same `SnapshotChain` as the
/// junction images, as far as Mapbox Satellite, and are kept like the overview's stage pictures.
/// The ring shows a turn's picture from anywhere within `compassRadius_m` of it, so the picture
/// reaches twice that around the turn.
enum RingShots {
    /// Pixels per point. A picture is four ring radii across, about 1,150 pt on the study phone.
    static let pixelScale: CGFloat = 2

    static func shot(_ point: DecisionPoint, geometry: CompassGeometry, settings: SiteSettings, first: SnapshotSource) -> StageImagery.Shot {
        let scale = geometry.ringScale(settings: settings)
        let side = (4 * settings.compassRadius_m * scale).rounded()
        let centre = point.coordinate
        let camera = StageImagery.Camera(centre: centre, zoom: RingProjection.zoom(scale: scale, latitude: centre.lat), bearing: 0, pitch: 0,
                                         top: 0, left: 0, bottom: 0, right: 0, width: side, height: side)
        let anchors = [315.0, 45, 135, 225].map { Geo.destination(from: centre, bearing: $0, distance: 1.5 * settings.compassRadius_m) }
        let key = StageImagery.hash("ring|\(StageImagery.version)|\(first.rawValue)|"
            + String(format: "%.7f,%.7f|%.4f|%.0f|%.1f", centre.lat, centre.lon, scale, side, pixelScale))
        return StageImagery.Shot(key: key, camera: camera, centre: centre, scale: scale, anchors: anchors, pixelScale: pixelScale)
    }

    /// The pictures to have ready: the next turn's, then the one after (either can be the destination's).
    static func wanted(leg: RouteLeg, state: NavState, geometry: CompassGeometry, settings: SiteSettings, first: SnapshotSource) -> [StageImagery.Shot] {
        OverviewPlan.upcoming(leg: leg, state: state).prefix(2).map { shot($0.point, geometry: geometry, settings: settings, first: first) }
    }
}

/// The path being followed in blue and the alternatives still ahead dashed light blue, each on a
/// white casing as in the overview (V3.3), and the street already walked in grey over the path.
struct RingLines: View {
    let leg: RouteLeg
    let nav: NavState
    let walked: [LatLon]
    let projection: RingProjection

    var body: some View {
        let path = leg.path(nav.activePath) ?? leg.main
        let route = line(path.points)
        let alternatives = leg.alternatives.filter { nav.alternativeMinutes[$0.id] != nil }.map { line($0.line.points) }
        let behind = line(walked)
        ZStack {
            ForEach(alternatives.indices, id: \.self) { i in
                alternatives[i].stroke(.white.opacity(0.85), style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round))
                alternatives[i].stroke(Palette.alternative, style: StrokeStyle(lineWidth: 5, lineCap: .butt, lineJoin: .round, dash: [8, 6]))
            }
            route.stroke(.white.opacity(0.9), style: StrokeStyle(lineWidth: 11, lineCap: .round, lineJoin: .round))
            route.stroke(Palette.route, style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
            if let end = path.end { LastStretch(from: projection.point(end), to: projection.point(leg.destination)) }
            behind.stroke(Color(white: 0.6), style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
        }
    }

    private func line(_ points: [LatLon]) -> Path {
        var p = Path()
        for (i, c) in points.enumerated() {
            let q = projection.point(c)
            if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
        }
        return p
    }
}

/// The ring's base map: the overview's bundled style, centred on the walker, heading up, at the
/// ring's scale. It fills the screen, padded so its centre is the ring's, and doesn't move with
/// the finger.
struct RingMapView: UIViewRepresentable {
    let walker: LatLon
    let heading: Double
    let scale: Double
    let geometry: CompassGeometry
    let streets: Bool
    /// Where Mapbox's logo goes: its left edge, and its bottom edge up from the screen's bottom.
    let logo: CGPoint

    final class Coordinator {
        var cancelables = Set<AnyCancelable>()
        var styled = false
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MapView {
        let json = BaseMapPreparer.styleURL.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        let view = MapView(frame: CGRect(origin: .zero, size: geometry.size),
                           mapInitOptions: MapInitOptions(cameraOptions: camera, styleJSON: json))
        view.gestures.options.panEnabled = false
        view.gestures.options.pinchEnabled = false
        view.gestures.options.rotateEnabled = false
        view.gestures.options.pitchEnabled = false
        view.gestures.options.doubleTapToZoomInEnabled = false
        view.gestures.options.doubleTouchToZoomOutEnabled = false
        view.gestures.options.quickZoomEnabled = false
        view.ornaments.options.scaleBar.visibility = .hidden
        view.ornaments.options.compass.visibility = .hidden
        // The attribution button opens links out of the app (AT13); InnerRing writes it as text.
        view.ornaments.options.attributionButton.visibility = .hidden
        view.ornaments.options.logo.position = .bottomLeft
        view.ornaments.options.logo.margins = .zero
        view.accessibilityElementsHidden = true
        let coordinator = context.coordinator, streets = streets
        view.mapboxMap.onStyleLoaded.observeNext { _ in
            MainActor.assumeIsolated {
                coordinator.styled = true
                BaseMapPreparer.showStreets(streets, on: view.mapboxMap)
            }
        }.store(in: &coordinator.cancelables)
        return view
    }

    func updateUIView(_ view: MapView, context: Context) {
        // An inline style can finish loading inside MapView's init, before onStyleLoaded is observed.
        if !context.coordinator.styled, view.mapboxMap.isStyleLoaded {
            context.coordinator.styled = true
            BaseMapPreparer.showStreets(streets, on: view.mapboxMap)
        }
        // Mapbox places the logo inside the map's own safe area, which SwiftUI sets as it likes.
        let inset = view.safeAreaInsets
        let margins = CGPoint(x: max(logo.x - inset.left, 0), y: max(logo.y - inset.bottom, 0))
        if view.ornaments.options.logo.margins != margins { view.ornaments.options.logo.margins = margins }
        view.mapboxMap.setCamera(to: camera)
    }

    private var camera: CameraOptions {
        let size = geometry.size, centre = geometry.center
        let padding = UIEdgeInsets(top: max(2 * centre.y - size.height, 0), left: 0, bottom: max(size.height - 2 * centre.y, 0), right: 0)
        return CameraOptions(center: walker.coordinate, padding: padding, zoom: RingProjection.zoom(scale: scale, latitude: walker.lat),
                             bearing: heading, pitch: 0)
    }
}

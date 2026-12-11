// Restricted: hiding the attribution button, allowed because the ring shows the attribution as text.
@_spi(Restricted) @preconcurrency import MapboxMaps
import GeoKit
import MapKit
import NavEngine
import ParticipantPlan
import SitePack
import SwiftUI
import UIKit

/// Compass mode's inner ring (V3.2–V3.3): centred on the walker, turning with the heading, about
/// `compassRadius_m` across its radius. It is one map, the base map as in the overview, with each
/// turn's picture on it as a disc fixed on the ground (`RingSectionsLayer`, Mason 11 Dec): a turn's
/// disc comes in from the ring's edge and the walker walks into it, rather than the whole ring
/// changing at once. The route, the alternatives and the street already walked are drawn over
/// both, at one width.
struct InnerRing: View {
    @Environment(StudyModel.self) private var study
    let model: ParticipantModel
    let geometry: CompassGeometry
    let heading: Double
    /// The screen's bottom safe area: the attribution sits above it.
    let bottomInset: CGFloat
    /// While the pull carries the next turn's disc to its strip (`RingPull`), the ring leaves it
    /// out, so the map shows where it was rather than a second copy.
    var lifted = false

    var body: some View {
        let nav = model.nav
        let walker = Self.walker(model)
        let scale = geometry.ringScale(settings: model.settings)
        let projection = RingProjection(walker: walker, heading: heading, centre: geometry.center, scale: scale)
        let _ = study.ringImagery.generation
        let radius = CGFloat(model.settings.compassPreview_m * scale)
        let away = lifted ? nav.flatMap { CompassPlan.ringTurn(leg: model.leg, state: $0, settings: model.settings, walker: model.walker)?.name } : nil
        let points = nav.map { CompassPlan.sections(leg: model.leg, state: $0, settings: model.settings, walker: walker) } ?? []
        let sections: [RingSection] = points.filter { $0.name != away }.map { point in
            let shot = RingShots.shot(point, geometry: geometry, settings: model.settings, first: study.snapshots.first)
            return RingSection(point: point, centre: projection.point(point.coordinate), radius: radius, picture: study.ringImagery.picture(shot.key))
        }
        let attributionSpot = CGPoint(x: logoLeft + Self.logoSize.width + Self.attributionGap + Self.attributionWidth / 2,
                                      y: geometry.size.height - bottomInset - Self.logoGap - Self.logoSize.height / 2)
        let overImagery = sections.contains { $0.picture != nil && hypot(attributionSpot.x - $0.centre.x, attributionSpot.y - $0.centre.y) < $0.radius }
        ZStack(alignment: .topLeading) {
            RingMapView(walker: walker, heading: heading, scale: scale, geometry: geometry,
                        streets: model.settings.faintStreets, logo: CGPoint(x: logoLeft, y: bottomInset + Self.logoGap))
                .frame(width: geometry.size.width, height: geometry.size.height)
            RingSectionsLayer(sections: sections, projection: projection, geometry: geometry)
            if let nav {
                RingLines(leg: model.leg, nav: nav, walked: CompassPlan.walked(leg: model.leg, state: nav, settings: model.settings),
                          projection: projection)
            }
            // The destination's disc carries its marker, as its overview window does.
            if let end = sections.first(where: \.point.isDestination) {
                DestinationMarker().position(end.centre)
            }
            // Mapbox's logo is the map's own; the attribution is text, since the button would lead out of the app.
            Text(verbatim: sections.contains(where: \.live) ? Self.attribution + " © Apple" : Self.attribution)
                .font(.system(size: 9))
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(overImagery ? .white.opacity(0.85) : .black.opacity(0.55))
                .frame(width: Self.attributionWidth, alignment: .leading)
                .position(attributionSpot)
        }
        .frame(width: geometry.size.width, height: geometry.size.height)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.label(sections))
    }

    /// Where the ring centres: the walker, or before the first fix where the leg starts.
    static func walker(_ model: ParticipantModel) -> LatLon {
        model.walker ?? model.nav.map { OverviewPlan.walkerPosition(leg: model.leg, state: $0) } ?? model.leg.main.start ?? model.leg.destination
    }

    /// What the ring shows, for VoiceOver: the nearest turn whose picture is on it.
    static func label(_ sections: [RingSection]) -> String {
        guard let nearest = sections.first(where: { $0.picture != nil }) else { return "Map of your surroundings" }
        return nearest.point.isDestination ? "Map of your surroundings, with your destination from above"
            : "Map of your surroundings, with a turn from above"
    }

    static let attribution = "© Mapbox © OpenStreetMap"
    static let logoSize = CGSize(width: 85, height: 21)
    static let attributionGap: CGFloat = 6
    static let attributionWidth: CGFloat = 156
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
nonisolated struct RingProjection: GroundProjection {
    let walker: LatLon
    let heading: Double
    let centre: CGPoint
    let scale: Double

    func point(_ p: LatLon) -> CGPoint {
        let d = Geo.distance(walker, p), b = (Geo.bearing(from: walker, to: p) - heading) * .pi / 180
        return CGPoint(x: centre.x + sin(b) * d * scale, y: centre.y - cos(b) * d * scale)
    }

    func place(_ p: LatLon) -> CGPoint? { point(p) }

    func line(_ points: [LatLon]) -> Path {
        var path = Path()
        for (i, c) in points.enumerated() {
            if i == 0 { path.move(to: point(c)) } else { path.addLine(to: point(c)) }
        }
        return path
    }

    /// The Mapbox zoom that shows `scale` points per metre at a latitude.
    static func zoom(scale: Double, latitude: Double) -> Double {
        log2(scale * 40_075_016.686 * cos(latitude * .pi / 180) / 512)
    }
}

/// Compass mode's turn pictures: for each decision point and the destination, one picture of its
/// disc (`compassPreview_m`) from straight above, north up, centred on it, at the inner ring's
/// scale. They come down the same `SnapshotChain` as the junction images, as far as Mapbox
/// Satellite, and are kept like the overview's stage pictures. A Satellite picture is what the disc
/// shows; a Flyover one says Flyover can be had there, and stands in until the live view has drawn.
enum RingShots {
    /// Pixels per point. A picture is the disc's width and a little more, about 590 pt on the study phone.
    static let pixelScale: CGFloat = 2
    /// How far the picture reaches past the disc, in points, under its ring.
    static let margin: CGFloat = 4

    static func shot(_ point: DecisionPoint, geometry: CompassGeometry, settings: SiteSettings, first: SnapshotSource) -> StageImagery.Shot {
        let scale = geometry.ringScale(settings: settings)
        let side = (2 * settings.compassPreview_m * scale).rounded(.up) + 2 * margin
        let centre = point.coordinate
        let camera = StageImagery.Camera(centre: centre, zoom: RingProjection.zoom(scale: scale, latitude: centre.lat), bearing: 0, pitch: 0,
                                         top: 0, left: 0, bottom: 0, right: 0, width: side, height: side)
        let anchors = [315.0, 45, 135, 225].map { Geo.destination(from: centre, bearing: $0, distance: settings.compassPreview_m) }
        let key = StageImagery.hash("ring|\(StageImagery.version)|\(first.rawValue)|"
            + String(format: "%.7f,%.7f|%.4f|%.0f|%.1f", centre.lat, centre.lon, scale, side, pixelScale))
        return StageImagery.Shot(key: key, camera: camera, centre: centre, scale: scale, anchors: anchors, pixelScale: pixelScale)
    }

    /// The pictures to have ready: the discs on the ring now, nearest first, then the next two
    /// turns (either can be the destination's), so they're there before they come into the ring.
    static func wanted(leg: RouteLeg, state: NavState, geometry: CompassGeometry, settings: SiteSettings, first: SnapshotSource,
                       walker: LatLon?) -> [StageImagery.Shot] {
        var seen = Set<String>()
        let points = CompassPlan.sections(leg: leg, state: state, settings: settings, walker: walker)
            + OverviewPlan.upcoming(leg: leg, state: state).prefix(2).map(\.point)
        return points.filter { seen.insert($0.name).inserted }.map { shot($0, geometry: geometry, settings: settings, first: first) }
    }
}

/// A turn's disc on the inner ring, where it is on screen now, and its picture once taken.
struct RingSection: Identifiable {
    let point: DecisionPoint
    let centre: CGPoint
    let radius: CGFloat
    let picture: StageImagery.Picture?
    var id: String { point.name }
    /// Flyover can be had here: the disc shows it live.
    var live: Bool { picture?.source == .flyover }
    var outline: WindowOutline { .circle(centre: centre, radius: radius) }
}

/// The turns' discs on the ring's map (V3.2; Mason, 11 Dec), drawn as the overview draws its
/// windows: a white and blue ring (red for the destination's) under the imagery, so discs that
/// overlap read as one shape. A disc keeps its size on the ground. Inside it, Mapbox Satellite is
/// the turn's one flat picture, which stays as it is while the walker moves, as a flat picture has
/// no perspective to change; Flyover is live (`RingFlyoverView`), seen from straight above the
/// walker, so its buildings lean away from where the walker stands as they walk through. The
/// Flyover picture stands in until the live view has drawn imagery, and again if it draws none.
/// With no picture yet, or none to be had, the disc shows the base map through its ring.
struct RingSectionsLayer: View {
    let sections: [RingSection]
    let projection: RingProjection
    let geometry: CompassGeometry
    @State private var liveDrawn = false

    var body: some View {
        let live = sections.filter(\.live)
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                ForEach(sections) { SectionRing(destination: $0.point.isDestination, radius: $0.radius).position($0.centre) }
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
            .compositingGroup()
            .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
            if !live.isEmpty {
                // The live view is a square around the ring, its centre the ring's, as MapKit centres its camera.
                let side = (geometry.innerRadius * 2).rounded(.up) + 2
                Color.clear
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .overlay(alignment: .topLeading) {
                        RingFlyoverView(walker: projection.walker, heading: projection.heading, scale: projection.scale,
                                        size: CGSize(width: side, height: side), drawn: { liveDrawn = $0 })
                            .frame(width: side, height: side)
                            .offset(x: geometry.center.x - side / 2, y: geometry.center.y - side / 2)
                    }
                    .clipShape(WindowsShape(windows: live.map(\.outline)))
            }
            ForEach(sections.filter { $0.picture != nil }) { section in
                SectionPicture(picture: section.picture!, projection: projection, shown: !(section.live && liveDrawn))
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipShape(WindowsShape(windows: [section.outline]))
            }
        }
        .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
        // A new live view draws afresh.
        .onChange(of: live.isEmpty) { _, none in if none { liveDrawn = false } }
    }
}

/// A disc's ring, as an overview window's: white next to the imagery, then the route's blue, or
/// the destination's red (its marker sits in the middle, so colour isn't the only sign).
struct SectionRing: View {
    let destination: Bool
    let radius: CGFloat

    var body: some View {
        let d = radius * 2, outer: CGFloat = destination ? 3 : 2.5
        ZStack {
            Circle().stroke(destination ? Palette.destination : Palette.route, lineWidth: outer).frame(width: d + 3 + outer, height: d + 3 + outer)
            Circle().stroke(.white, lineWidth: 1.5).frame(width: d + 1.5, height: d + 1.5)
        }
    }
}

/// A turn's flat picture, mapped onto the ring through its ground points, so it turns and slides
/// with the map. It fades in when it comes, and out while the live view stands in for it. Only the
/// fade is animated: an animation over the whole layer would ease the discs' rings to where the
/// walker's last step put them while the imagery's outline jumped there.
struct SectionPicture: View {
    let picture: StageImagery.Picture
    let projection: RingProjection
    let shown: Bool
    @State private var appeared = false

    var body: some View {
        // Hanging from the corner without sizing the ring.
        Color.clear
            .overlay(alignment: .topLeading) {
                if let h = picture.homography(projection.point) {
                    Image(uiImage: picture.image)
                        .resizable()
                        .frame(width: picture.image.size.width, height: picture.image.size.height)
                        .projectionEffect(h.projection)
                }
            }
            .animation(.easeInOut(duration: 0.4)) { $0.opacity(appeared && shown ? 1 : 0) }
            .onAppear { appeared = true }
    }
}

/// Flyover, live, for the discs where it can be had (V3.2; Mason, 11 Dec): Apple's 3D imagery
/// looked at from straight above the walker, heading up, at the ring's scale, so what stands up
/// leans away from the walker as it would below a camera overhead, and changes as they walk. It
/// has no names (`MKImageryMapConfiguration`) and takes no touches. MapKit doesn't give its
/// camera's field of view, so the first update measures the scale it got and sets the distance
/// that gives the ring's.
struct RingFlyoverView: UIViewRepresentable {
    let walker: LatLon
    let heading: Double
    let scale: Double
    let size: CGSize
    /// Called when the view has drawn everything in it: whether that has imagery in it.
    let drawn: (Bool) -> Void

    final class Coordinator: NSObject, MKMapViewDelegate {
        var drawn: (Bool) -> Void = { _ in }
        /// Points per metre times the camera's distance: the same at any distance, looking straight down.
        var reach: Double?
        private var checked = Date.distantPast
        private var due = false

        /// MapKit can say it has drawn everything when its tiles never came (on the development
        /// Mac it draws plain green), so what it drew is measured as the chain measures a snapshot:
        /// at most every `checkEvery`, and a drawing finished in between is measured when that's up.
        func mapViewDidFinishRenderingMap(_ mapView: MKMapView, fullyRendered: Bool) {
            guard fullyRendered, !due else { return }
            due = true
            let wait = max(RingFlyoverView.checkEvery + checked.timeIntervalSinceNow, 0)
            Task { @MainActor [weak self, weak mapView] in
                try? await Task.sleep(for: .seconds(wait))
                guard let self, let mapView, mapView.bounds.width > 0 else { return }
                due = false
                checked = Date()
                drawn(Self.imagery(in: mapView))
            }
        }

        private static func imagery(in view: MKMapView) -> Bool {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 0.25
            let image = UIGraphicsImageRenderer(bounds: view.bounds, format: format).image { _ in
                _ = view.drawHierarchy(in: view.bounds, afterScreenUpdates: false)
            }
            return image.cgImage.map { SnapshotChain.detail($0) >= SnapshotChain.minimumDetail } ?? false
        }
    }

    /// How often what the live view drew is measured, at most.
    static let checkEvery: TimeInterval = 2

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MKMapView {
        let view = MKMapView(frame: CGRect(origin: .zero, size: size))
        view.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .realistic)
        view.isUserInteractionEnabled = false
        view.showsCompass = false
        view.showsScale = false
        view.showsUserLocation = false
        view.accessibilityElementsHidden = true
        view.delegate = context.coordinator
        return view
    }

    func updateUIView(_ view: MKMapView, context: Context) {
        let coordinator = context.coordinator
        coordinator.drawn = drawn
        // Until measured, Mapbox's: its camera stands 1.5 view heights away.
        let reach = coordinator.reach ?? 1.5 * Double(size.height)
        view.camera = MKMapCamera(lookingAtCenter: walker.coordinate, fromDistance: reach / scale, pitch: 0, heading: heading)
        guard coordinator.reach == nil, view.bounds.width > 0 else { return }
        let a = view.convert(walker.coordinate, toPointTo: view)
        let b = view.convert(Geo.destination(from: walker, bearing: heading + 90, distance: 10).coordinate, toPointTo: view)
        let measured = Double(hypot(b.x - a.x, b.y - a.y)) / 10
        guard measured.isFinite, measured > 0 else { return }
        let measuredReach = measured * reach / scale
        coordinator.reach = measuredReach
        view.camera = MKMapCamera(lookingAtCenter: walker.coordinate, fromDistance: measuredReach / scale, pitch: 0, heading: heading)
    }
}

/// The path being followed in blue and the alternatives still ahead dashed light blue, each on a
/// white casing as in the overview (V3.3), and the street already walked in grey over the path.
struct RingLines<Projection: GroundProjection>: View {
    let leg: RouteLeg
    let nav: NavState
    let walked: [LatLon]
    let projection: Projection

    var body: some View {
        let path = leg.path(nav.activePath) ?? leg.main
        let route = projection.line(path.points)
        let alternatives = leg.alternatives.filter { nav.alternativeMinutes[$0.id] != nil }.map { projection.line($0.line.points) }
        let behind = projection.line(walked)
        ZStack {
            ForEach(alternatives.indices, id: \.self) { i in
                alternatives[i].stroke(.white.opacity(0.85), style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round))
                alternatives[i].stroke(Palette.alternative, style: StrokeStyle(lineWidth: 5, lineCap: .butt, lineJoin: .round, dash: [8, 6]))
            }
            route.stroke(.white.opacity(0.9), style: StrokeStyle(lineWidth: 11, lineCap: .round, lineJoin: .round))
            route.stroke(Palette.route, style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
            if let end = path.end.flatMap(projection.place), let destination = projection.place(leg.destination) {
                LastStretch(from: end, to: destination)
            }
            behind.stroke(Color(white: 0.6), style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
        }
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

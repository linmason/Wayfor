import GeoKit
import MapKit
import NavEngine
import ParticipantPlan
import SitePack
import SwiftUI

/// Compass mode's geometry, in full-screen points.
nonisolated struct CompassGeometry {
    let size: CGSize
    var center: CGPoint { CGPoint(x: size.width / 2, y: size.height * 0.70) }
    /// The inner ring: the live 3D view of about `compassRadius_m` around the walker.
    var innerRadius: CGFloat { size.width * 0.72 }
    var bandWidth: CGFloat { 44 }
    var bandRadius: CGFloat { innerRadius + bandWidth / 2 }
    var outerRadius: CGFloat { innerRadius + bandWidth }
    var walkerRadius: CGFloat { size.width * 0.30 }

    /// Where the sheet reaches lowest, at the screen's sides: its picture's strip part fills down to here.
    var sheetBottom: CGFloat { sheetEdge(x: 0, flatten: 0) }

    /// Where the sheet puts its turn's junction: the middle of the strip part.
    var previewJunction: CGPoint { CGPoint(x: size.width / 2, y: sheetBottom / 2) }

    /// The sheet's points per picture pixel: the strip part as tall as the sheet at its sides.
    func previewScale(settings: SiteSettings) -> CGFloat {
        sheetBottom / JunctionImageStore.size(.strip, settings: settings).height
    }

    /// Where the sheet picture ends below the ring, once the pull has uncovered it.
    func previewReach(settings: SiteSettings) -> CGFloat {
        previewJunction.y + (1 - JunctionImageStore.sheetJunction.y) * JunctionImageStore.size(.sheet, settings: settings).height * previewScale(settings: settings)
    }

    /// The sheet's lower edge at x: the top of the outer ring, straightening as `flatten` goes to 1.
    func sheetEdge(x: CGFloat, flatten: CGFloat) -> CGFloat {
        let dx = x - center.x
        let arc = center.y - sqrt(max(outerRadius * outerRadius - dx * dx, 0))
        let flat = center.y - outerRadius + (size.height - (center.y - outerRadius)) * flatten
        return arc + (flat - arc) * flatten
    }

    /// A point on a circle of `radius`, at a bearing relative to the phone's heading (0 = up).
    func point(bearing: Double, heading: Double, radius: CGFloat) -> CGPoint {
        let a = (bearing - heading) * .pi / 180
        return CGPoint(x: center.x + radius * sin(a), y: center.y - radius * cos(a))
    }
}

/// Compass mode (spec §4.3, canvas screen 3).
struct CompassView: View {
    @Environment(AppModel.self) private var app
    let model: ParticipantModel

    var body: some View {
        GeometryReader { geo in
            let full = CGSize(width: geo.size.width + geo.safeAreaInsets.leading + geo.safeAreaInsets.trailing,
                              height: geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom)
            let g = CompassGeometry(size: full)
            let heading = model.displayHeading
            let flatten = sheetFlatten
            ZStack(alignment: .topLeading) {
                Color(.systemGroupedBackground)
                InnerRing(model: model, geometry: g, heading: heading)
                    .mask(Circle().frame(width: g.innerRadius * 2, height: g.innerRadius * 2).position(g.center))
                OuterRing(model: model, geometry: g, heading: heading)
                WalkerDisc(model: model, geometry: g, heading: heading, shrink: ringToStrip ? flatten : 0)
                // The preview's pill sits under the top bar (canvas screen 3).
                PreviewSheet(model: model, geometry: g, flatten: flatten, pillTop: geo.safeAreaInsets.top + 8 + 44 + 12)
                    // While pulled towards the next turns, the morph layer draws the preview instead.
                    .opacity(flatten > 0 ? 0 : 1)
                // The chrome is laid out in the same full-screen space, padded by the safe area by
                // hand: overlays on this layer would start at the safe area and run off the bottom.
                VStack(spacing: 0) {
                    HStack(alignment: .top) {
                        TopBar(nav: model.nav).opacity(1 - flatten)
                        Spacer()
                        RightColumn(model: model, mapBearing: 0, compassActive: true)
                    }
                    .padding(.horizontal, 16)
                    Spacer(minLength: 0)
                    #if DEBUG
                    if !CompassHeading.available {
                        HeadingSlider(model: model).padding(.horizontal, 24)
                    }
                    #endif
                }
                .padding(.top, geo.safeAreaInsets.top + 8)
                .padding(.bottom, geo.safeAreaInsets.bottom + 8)
                .frame(width: full.width, height: full.height)
            }
            .ignoresSafeArea()
            .onAppear {
                model.ringFrame = CGRect(x: g.center.x - g.walkerRadius, y: g.center.y - g.walkerRadius,
                                         width: g.walkerRadius * 2, height: g.walkerRadius * 2)
                model.sheetFrame = CGRect(x: 0, y: 0, width: full.width, height: g.center.y - g.outerRadius)
            }
        }
    }

    /// How far the sheet's edge has straightened: the pull towards the next turns (T3).
    private var sheetFlatten: CGFloat {
        guard let t = model.transition, Set([t.from, t.to]) == [.compass, .nextTurns] else { return 0 }
        return CGFloat(t.to == .nextTurns ? t.progress : 1 - t.progress)
    }

    private var ringToStrip: Bool {
        guard let nav = model.nav else { return false }
        return CompassPlan.nextIsInsideRing(leg: model.leg, state: nav, settings: model.settings, walker: model.walker)
    }
}

/// The live Apple 3D view centred on the walker, turning with the heading (V3.2), with the route,
/// alternatives and the street already walked (V3.3). No names: satellite imagery has none.
struct InnerRing: View {
    let model: ParticipantModel
    let geometry: CompassGeometry
    let heading: Double

    var body: some View {
        let nav = model.nav
        let walker = model.walker ?? nav.map { OverviewPlan.walkerPosition(leg: model.leg, state: $0) } ?? model.leg.main.start ?? model.leg.destination
        // The map's centre is the walker, so it must sit on the ring's centre: the map is twice as
        // tall as the ring centre is low, and runs off the bottom of the screen.
        let mapHeight = geometry.center.y * 2
        // Metres per point so the ring spans compassRadius_m. MapKit shows about 1/1.9 of the
        // camera distance across the view's height (a 30° field of view).
        let metresPerPoint = model.settings.compassRadius_m / Double(geometry.innerRadius)
        let distance = Double(mapHeight) * metresPerPoint * 1.9
        let path = nav.flatMap { model.leg.path($0.activePath) } ?? model.leg.main
        let walked = nav.map { CompassPlan.walked(leg: model.leg, state: $0, settings: model.settings) } ?? []
        Map(position: .constant(.camera(MapCamera(centerCoordinate: walker.coordinate, distance: distance, heading: heading, pitch: 0))),
            interactionModes: []) {
            MapPolyline(coordinates: path.points.map(\.coordinate)).stroke(Palette.route, lineWidth: 8)
            ForEach(model.leg.alternatives, id: \.id) { alt in
                MapPolyline(coordinates: alt.line.points.map(\.coordinate)).stroke(Palette.alternative, lineWidth: 5)
            }
            if walked.count > 1 {
                MapPolyline(coordinates: walked.map(\.coordinate)).stroke(.gray.opacity(0.8), lineWidth: 6)
            }
        }
        .mapStyle(.imagery(elevation: .realistic))
        .mapControlVisibility(.hidden)
        .allowsHitTesting(false)
        .frame(width: geometry.size.width, height: mapHeight)
        .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
        .accessibilityLabel("Your surroundings from above")
    }
}

/// The solid outer ring (V3.4): areas within range as arcs by bearing, saved places, the
/// destination, and a blue turn icon where the route leaves the inner ring.
struct OuterRing: View {
    let model: ParticipantModel
    let geometry: CompassGeometry
    let heading: Double

    var body: some View {
        let g = geometry
        let nav = model.nav
        let walker = model.walker ?? nav.map { OverviewPlan.walkerPosition(leg: model.leg, state: $0) }
        let arcs = (model.areas.flatMap { a in walker.map { CompassPlan.arcs(areas: a, walker: $0, range: model.settings.compassArcRange_m) } }) ?? []
        let icons = nav.map { CompassPlan.icons(leg: model.leg, state: $0, settings: model.settings, walker: walker) } ?? []
        ZStack {
            Circle().stroke(.white, lineWidth: g.bandWidth)
                .frame(width: g.bandRadius * 2, height: g.bandRadius * 2).position(g.center)
                .shadow(color: .black.opacity(0.12), radius: 3)
            ForEach(Array(arcs.enumerated()), id: \.offset) { _, arc in
                ArcShape(center: g.center, radius: g.bandRadius, start: arc.start - heading, span: arc.span)
                    .stroke(Palette.area(arc.kind), style: StrokeStyle(lineWidth: g.bandWidth - 14, lineCap: .round))
                if arc.span > 12 {
                    Text(Words.areaWord(arc.kind))
                        .font(.caption.weight(.bold).italic())
                        .foregroundStyle(Palette.areaText(arc.kind))
                        .position(g.point(bearing: arc.start + arc.span / 2, heading: heading, radius: g.bandRadius))
                        .accessibilityLabel("\(Words.areaWord(arc.kind)) this way")
                }
            }
            ForEach(Array(icons.enumerated()), id: \.offset) { _, icon in
                RingIconView(icon: icon)
                    .position(g.point(bearing: icon.bearing, heading: heading, radius: g.bandRadius))
            }
        }
        .accessibilityElement(children: .contain)
    }
}

nonisolated struct ArcShape: Shape {
    let center: CGPoint
    let radius: CGFloat
    /// Degrees clockwise from up.
    let start: Double
    let span: Double

    func path(in rect: CGRect) -> Path {
        var p = Path()
        // SwiftUI angles start at 3 o'clock; ours at 12.
        p.addArc(center: center, radius: radius, startAngle: .degrees(start - 90), endAngle: .degrees(start + min(span, 359.9) - 90), clockwise: false)
        return p
    }
}

struct RingIconView: View {
    let icon: CompassPlan.RingIcon

    var body: some View {
        Group {
            switch icon.kind {
            case .place(let symbol):
                Image(systemName: symbol == "cafe" ? "cup.and.saucer.fill" : "star.fill")
                    .foregroundStyle(.white).frame(width: 32, height: 32).background(Circle().fill(Palette.place))
                    .accessibilityLabel("Saved \(Words.symbol(symbol)) this way")
            case .destination:
                Circle().fill(.white).frame(width: 12, height: 12)
                    .frame(width: 32, height: 32).background(Circle().fill(Palette.destination))
                    .accessibilityLabel("Destination this way")
            case .turn(let turn):
                Image(systemName: turnSymbol(turn)).font(.headline.bold())
                    .foregroundStyle(.white).frame(width: 36, height: 36).background(Circle().fill(Palette.route))
                    .accessibilityLabel("Next: \(Words.turn(turn).lowercased())")
            }
        }
        .overlay(Circle().stroke(.white, lineWidth: 2))
    }
}

/// The walker's circle with the arrow to the exit of the next decision point, or back to the
/// route when off it (V3.3), relative to the heading.
struct WalkerDisc: View {
    let model: ParticipantModel
    let geometry: CompassGeometry
    let heading: Double
    /// 0…1 as the ring becomes the first strip (T3): the arrow shrinks into it.
    let shrink: CGFloat

    var body: some View {
        let r = geometry.walkerRadius * (1 - shrink * 0.7)
        let bearing = model.nav?.arrowBearing
        ZStack {
            Circle().fill(.white).shadow(color: .black.opacity(0.2), radius: 6)
            if let bearing {
                Image(systemName: "arrow.up")
                    .font(.system(size: r * 1.1, weight: .bold))
                    .foregroundStyle(Palette.route)
                    .rotationEffect(.degrees(bearing - heading))
            }
        }
        .frame(width: r * 2, height: r * 2)
        .position(geometry.center)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(bearing.map { "Arrow: \(Words.clock($0 - heading))" } ?? "Waiting for position")
        .accessibilityIdentifier("compass.arrow")
    }
}

/// The preview sheet (V3.5): the first turn outside the ring, its strip and minutes; the lower
/// edge arcs to meet the ring, turns to frosted glass and has a grab bar. Pulling it down opens
/// the next turns (T3).
struct PreviewSheet: View {
    let model: ParticipantModel
    let geometry: CompassGeometry
    let flatten: CGFloat
    let pillTop: CGFloat

    var body: some View {
        let g = geometry
        let preview = model.nav.flatMap { CompassPlan.previewTurn(leg: model.leg, state: $0, settings: model.settings, walker: model.walker) }
        let shape = SheetShape(geometry: g, flatten: flatten)
        ZStack(alignment: .topLeading) {
            // The turn's picture framed to the sheet, so its junction and route show above the ring.
            // The picture carries on under the ring, for the pull to uncover (T3).
            PreviewPicture(key: preview.map { "\(model.leg.key)-\($0.point.name)" }, sha: model.runner.packSHA,
                           junction: g.previewJunction, scale: g.previewScale(settings: model.settings))
                .frame(width: g.size.width, height: g.size.height)
                .clipShape(shape)
            // Frosted glass along the edge, and the grab bar.
            Rectangle().fill(.ultraThinMaterial)
                .frame(width: g.size.width, height: g.size.height)
                .mask(SheetEdgeBand(geometry: g, flatten: flatten, width: 34))
            Capsule().fill(.white.opacity(0.9)).frame(width: 40, height: 5)
                .position(x: g.center.x, y: g.sheetEdge(x: g.center.x, flatten: flatten) - 16)
            if let preview {
                MinutesPill(minutes: preview.minutes, turn: preview.point.turn)
                    .padding(.leading, 16)
                    .padding(.top, pillTop)
            }
        }
        .compositingGroup()
        .shadow(color: .black.opacity(0.25), radius: 8, y: 4)
        .contentShape(shape)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(preview.map { "Next turn outside the circle: \(Words.turn($0.point.turn).lowercased()) in \(Words.minutes($0.minutes)). Pull down for the next turns" } ?? "No more turns")
        .accessibilityIdentifier("compass.sheet")
        .accessibilityAction(named: "Show the next turns") { model.begin(to: .nextTurns, via: .pull) }
    }
}

nonisolated struct SheetShape: Shape {
    let geometry: CompassGeometry
    let flatten: CGFloat

    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: .zero)
        p.addLine(to: CGPoint(x: geometry.size.width, y: 0))
        for x in stride(from: geometry.size.width, through: 0, by: -4) {
            p.addLine(to: CGPoint(x: x, y: geometry.sheetEdge(x: x, flatten: flatten)))
        }
        p.closeSubpath()
        return p
    }
}

nonisolated struct SheetEdgeBand: Shape {
    let geometry: CompassGeometry
    let flatten: CGFloat
    let width: CGFloat

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let xs = Array(stride(from: 0, through: geometry.size.width, by: 4))
        p.move(to: CGPoint(x: 0, y: geometry.sheetEdge(x: 0, flatten: flatten) - width))
        for x in xs { p.addLine(to: CGPoint(x: x, y: geometry.sheetEdge(x: x, flatten: flatten) - width)) }
        for x in xs.reversed() { p.addLine(to: CGPoint(x: x, y: geometry.sheetEdge(x: x, flatten: flatten))) }
        p.closeSubpath()
        return p
    }
}

#if DEBUG
/// Debug builds only: the Simulator has no compass, so a slider stands in (build plan).
struct HeadingSlider: View {
    let model: ParticipantModel

    var body: some View {
        HStack {
            Text("Heading \(Int(model.displayHeading))°").font(.caption.monospacedDigit())
            Slider(value: Binding(get: { model.headingOverride ?? model.heading ?? 0 },
                                  set: { model.headingOverride = $0; model.updateHeading($0, accuracy: -1) }),
                   in: 0 ... 359)
                .accessibilityIdentifier("debug.heading")
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.9)))
    }
}
#endif

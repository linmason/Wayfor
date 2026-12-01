import GeoKit
import NavEngine
import ParticipantPlan
import SitePack
import SwiftUI

/// The bird's-eye overview (spec §4.1, canvas screen 1).
struct OverviewView: View {
    let model: ParticipantModel
    @State private var projection = MapProjection()
    @State private var labels: [AreaLabels.Label] = []
    @State private var labelsToken = -1

    var body: some View {
        GeometryReader { geo in
            let nav = model.nav
            let bubbles = nav.map { OverviewPlan.bubbles(leg: model.leg, state: $0, settings: model.settings) } ?? []
            ZStack(alignment: .top) {
                OverviewMapView(model: model, projection: projection, padding: Self.mapPadding(safe: geo.safeAreaInsets))
                    .ignoresSafeArea()

                // In the map's own coordinates (full screen): area type words (V0.2), bubbles, walker.
                ZStack {
                    // Area words stay clear of the top bar and of the attribution along the bottom.
                    let wordBand = (geo.safeAreaInsets.top + 8 + 44 + 16) ... (geo.size.height + geo.safeAreaInsets.top - 30)
                    ForEach(Array(labels.enumerated()), id: \.offset) { _, label in
                        if let p = projection.point(label.coordinate), wordBand.contains(p.y) {
                            Text(Words.areaWord(label.kind))
                                .font(.subheadline.weight(.semibold).italic())
                                .foregroundStyle(Palette.areaText(label.kind))
                                .position(p)
                                .accessibilityLabel("\(Words.areaWord(label.kind)) area")
                        }
                    }
                    ForEach(bubbles.reversed()) { bubble in
                        if let p = projection.point(bubble.coordinate) {
                            BubbleView(bubble: bubble, sha: model.runner.packSHA, local: localView(at: bubble.coordinate, p))
                                .position(p)
                                .onTapGesture { open(bubble) }
                                .onChange(of: projection.version, initial: true) { record(bubble, at: p) }
                        }
                    }
                    if let nav, let walker = nav.lastFix, let p = projection.point(LatLon(lat: walker.lat, lon: walker.lon)) {
                        WalkerPuck(course: walker.crs >= 0 ? walker.crs - projection.bearing : nil)
                            .position(p)
                    }
                }
                .ignoresSafeArea()

                VStack(spacing: 0) {
                    HStack(alignment: .top) {
                        TopBar(nav: nav)
                        Spacer()
                        RightColumn(model: model, mapBearing: projection.bearing, compassActive: false)
                    }
                    .padding(.horizontal, 16)
                    Spacer()
                    StateBanner(nav: nav, gpsLost: model.runner.gpsLost)
                        .padding(.bottom, 24)
                }
                .padding(.top, 8)

                // The map's attribution, as text: the button would lead out of the app.
                Text(verbatim: "© Mapbox © OpenStreetMap")
                    .font(.system(size: 9))
                    .foregroundStyle(.black.opacity(0.55))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .padding(.leading, 99).padding(.bottom, 13)
                    .allowsHitTesting(false)
            }
            .onChange(of: model.frameToken, initial: true) { _, token in
                guard token != labelsToken, let areas = model.areas, let nav else { return }
                labelsToken = token
                let path = model.leg.path(nav.activePath) ?? model.leg.main
                labels = AreaLabels.pick(areas, near: [path] + model.leg.alternatives.map(\.line), within: 120, spacing: 260, perKind: 2)
            }
            .onAppear { _ = geo.size }
        }
    }

    /// Where framed points may go on the full-screen map (V1.1): a 24 pt margin around each bubble
    /// and its minutes pill, below the top bar and inside the safe area. The next turn's bubble is
    /// the biggest (66 pt radius) and sits near the walker at the bottom; up top it's the
    /// destination and later turns (42 pt at most), each with its pill above.
    static func mapPadding(safe: EdgeInsets) -> UIEdgeInsets {
        let margin: CGFloat = 24, topBar: CGFloat = 8 + 44, pill: CGFloat = 28
        return UIEdgeInsets(top: safe.top + topBar + margin + pill + 42, left: margin + 66,
                            bottom: safe.bottom + margin + 66, right: margin + 66)
    }

    private func open(_ bubble: Bubble) {
        // Any bubble opens the next turns (V1.5).
        model.tap(bubble.id)
        model.begin(to: .nextTurns, via: .tap)
    }

    /// The bubble's circle on screen and its picture, for the bubble-to-strip morph (T2).
    private func record(_ bubble: Bubble, at p: CGPoint) {
        let d = bubble.diameter
        model.bubbleFrames[bubble.id] = CGRect(x: p.x - d / 2, y: p.y - d / 2, width: d, height: d)
        model.bubbleLooks[bubble.id] = bubble.image.map { BubbleLook(image: $0, local: localView(at: bubble.coordinate, p)) }
    }

    /// The map's view at a junction: where points 5 m east and north of it land on screen.
    private func localView(at c: LatLon, _ p: CGPoint) -> LocalView? {
        guard let e = projection.point(Geo.destination(from: c, bearing: 90, distance: 5)),
              let n = projection.point(Geo.destination(from: c, bearing: 0, distance: 5)) else { return nil }
        return LocalView(at: p, east: e, north: n)
    }
}

/// One overview bubble (V1.3).
struct BubbleView: View {
    let bubble: Bubble
    let sha: String
    /// The map's view at the bubble, which its picture is bent to.
    var local: LocalView?

    /// The circle is centred on the junction; the pill hangs above it.
    var body: some View {
        face
            .overlay(alignment: .top) {
                pill.fixedSize().offset(y: -26).allowsHitTesting(false)
            }
            .contentShape(Circle())
            .accessibilityElement(children: .ignore)
        .accessibilityLabel(bubble.accessibilityLabel)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("bubble.\(bubble.id)")
    }

    /// The junction picture, bent to the map around the bubble.
    @ViewBuilder private var picture: some View {
        if let image = bubble.image {
            BubblePicture(look: BubbleLook(image: image, local: local), sha: sha)
        } else {
            Rectangle().fill(Palette.alternative)
        }
    }

    @ViewBuilder private var pill: some View {
        switch bubble.kind {
        case .decision(let turn):
            // Every turn shows its direction: in the pill, or inside a solid bubble.
            MinutesPill(minutes: bubble.minutes, turn: bubble.imageKey == nil ? nil : turn)
        case .alternative(_, let extra):
            MinutesPill(minutes: nil, extra: extra)
        case .destination:
            MinutesPill(minutes: bubble.minutes, destination: true)
        case .place:
            EmptyView()
        }
    }

    @ViewBuilder private var face: some View {
        let d = bubble.diameter
        switch bubble.kind {
        case .decision(let turn) where bubble.imageKey == nil:
            // Turns beyond the next four (V1.3): a small blue circle with the turn arrow, as well
            // as colour (V0.2).
            Image(systemName: turnSymbol(turn))
                .font(.system(size: d * 0.45, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: d, height: d)
                .background(Circle().fill(Palette.route))
                .overlay(Circle().stroke(.white, lineWidth: 2))
                .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
        case .decision:
            picture
                .frame(width: d, height: d)
                .clipShape(Circle())
                .overlay(Circle().stroke(.white, lineWidth: 3))
                .overlay(Circle().stroke(Palette.route, lineWidth: d >= 132 ? 4 : 2).padding(-2))
                .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
        case .alternative:
            picture
                .frame(width: d, height: d)
                .clipShape(Circle())
                .overlay(Circle().stroke(.white, lineWidth: 3))
                .overlay(Circle().stroke(Palette.alternative, style: StrokeStyle(lineWidth: 3, dash: [6, 4])).padding(-3))
                .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
        case .destination:
            // A flag shape as well as red (V0.2).
            Image(systemName: "flag.checkered")
                .font(.system(size: d * 0.38, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: d, height: d)
                .background(Circle().fill(Palette.destination))
                .overlay(Circle().stroke(.white, lineWidth: 3))
                .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
        case .place(let symbol):
            Image(systemName: symbol == "cafe" ? "cup.and.saucer.fill" : "star.fill")
                .font(.system(size: d * 0.45, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: d, height: d)
                .background(Circle().fill(Palette.place))
                .overlay(Circle().stroke(.white, lineWidth: 2))
        }
    }
}

/// The walker's dot with a heading cone (V1.2).
struct WalkerPuck: View {
    /// Course relative to the map's bearing, or nil when unknown.
    let course: Double?

    var body: some View {
        ZStack {
            if let course {
                Cone().fill(Palette.route.opacity(0.25)).frame(width: 64, height: 64).rotationEffect(.degrees(course))
            }
            Circle().fill(Palette.route).frame(width: 18, height: 18).overlay(Circle().stroke(.white, lineWidth: 3))
                .shadow(color: .black.opacity(0.25), radius: 2)
        }
        .accessibilityLabel("You are here")
        .accessibilityIdentifier("walker")
    }

    nonisolated struct Cone: Shape {
        func path(in rect: CGRect) -> Path {
            var p = Path()
            let c = CGPoint(x: rect.midX, y: rect.midY)
            p.move(to: c)
            p.addArc(center: c, radius: rect.width / 2, startAngle: .degrees(-90 - 28), endAngle: .degrees(-90 + 28), clockwise: false)
            p.closeSubpath()
            return p
        }
    }
}

/// Minutes left and arrival time (V1.4). No End button: only the researcher ends a leg.
struct TopBar: View {
    let nav: NavState?

    var body: some View {
        let minutes = nav?.minutes ?? 1
        let arrival = Date().addingTimeInterval(Double(minutes) * 60)
        // Minutes never go below 1 (V0.1), so on arrival the bar says so instead of "1 min".
        let arrived = nav?.phase == .arrived
        HStack(spacing: 6) {
            if arrived {
                Text("Arrived").font(.title3.bold())
            } else {
                Text("\(minutes) min").font(.title3.bold()).monospacedDigit()
                Text("· arrive \(arrival.formatted(date: .omitted, time: .shortened))").font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Capsule().fill(.white).shadow(color: .black.opacity(0.15), radius: 4, y: 2))
        .foregroundStyle(.black)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(arrived ? "Arrived" : "\(Words.minutes(minutes)) left, arriving at \(arrival.formatted(date: .omitted, time: .shortened))")
        .accessibilityIdentifier("topbar")
    }
}

/// North indicator (tap to reframe) and the compass-mode button (V1.4, V3.1).
struct RightColumn: View {
    let model: ParticipantModel
    let mapBearing: Double
    let compassActive: Bool

    var body: some View {
        VStack(spacing: 10) {
            if !compassActive {
                Button {
                    model.reframe()
                } label: {
                    Image(systemName: "location.north.line.fill")
                        .font(.title3)
                        .foregroundStyle(Palette.destination)
                        .rotationEffect(.degrees(-mapBearing))
                        .frame(width: 48, height: 48)
                        .background(Circle().fill(.white).shadow(color: .black.opacity(0.18), radius: 4, y: 2))
                }
                .accessibilityLabel("North. Reframe the map")
                .accessibilityIdentifier("north")
            }
            RoundButton(systemImage: "location.north.circle", active: compassActive,
                        label: compassActive ? "Close compass mode" : "Open compass mode", id: "compass-btn") {
                model.tap("compass-btn")
                model.begin(to: compassActive ? .overview : .compass, via: .tap)
            }
        }
    }
}

/// "Arrived" and "Finding position" (V1.4, spec §5 GPS loss).
struct StateBanner: View {
    let nav: NavState?
    let gpsLost: Bool

    var body: some View {
        if nav?.phase == .arrived {
            Label("Arrived", systemImage: "flag.checkered")
                .font(.title2.bold())
                .padding(.horizontal, 20).padding(.vertical, 12)
                .background(Capsule().fill(.white).shadow(radius: 4))
                .accessibilityIdentifier("state.arrived")
        } else if gpsLost || nav?.gpsLost == true {
            Label("Finding position", systemImage: "location.slash")
                .font(.headline)
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(Capsule().fill(.white).shadow(radius: 4))
                .accessibilityIdentifier("state.gpsLost")
        }
    }
}

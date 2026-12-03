import GeoKit
import NavEngine
import ParticipantPlan
import SitePack
import SwiftUI

/// The bird's-eye overview (spec §4.1, canvas screen 1).
struct OverviewView: View {
    @Environment(StudyModel.self) private var study
    let model: ParticipantModel
    @State private var projection = MapProjection()
    @State private var labels: [AreaLabels.Label] = []
    @State private var labelsToken = -1

    var body: some View {
        GeometryReader { geo in
            let nav = model.nav
            let bubbles = nav.map { OverviewPlan.bubbles(leg: model.leg, state: $0, settings: model.settings) } ?? []
            ZStack(alignment: .top) {
                OverviewMapView(model: model, projection: projection, capsules: study.capsules,
                                padding: Self.mapPadding(safe: geo.safeAreaInsets))
                    .ignoresSafeArea()

                // In the map's own coordinates (full screen): area type words (V0.2), bubbles, walker.
                ZStack {
                    // Runs of overlapping turns show as one capsule magnifier (Mason, 3 Dec).
                    let lives = capsules(bubbles)
                    // Bubbles and their pills are placed first, so area words can step aside for them.
                    let placed = place(bubbles, capsules: lives,
                                       screen: CGSize(width: geo.size.width + geo.safeAreaInsets.leading + geo.safeAreaInsets.trailing,
                                                      height: geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom))
                    // Area words stay clear of the top bar and of the attribution along the bottom.
                    let wordBand = (geo.safeAreaInsets.top + 8 + 44 + 16) ... (geo.size.height + geo.safeAreaInsets.top - 30)
                    ForEach(Array(labels.enumerated()), id: \.offset) { _, label in
                        if let p = projection.point(label.coordinate), wordBand.contains(p.y), clear(p, of: placed, capsules: lives) {
                            Text(Words.areaWord(label.kind))
                                .font(.subheadline.weight(.semibold).italic())
                                .foregroundStyle(Palette.areaText(label.kind))
                                .position(p)
                                .allowsHitTesting(false)
                                .accessibilityLabel("\(Words.areaWord(label.kind)) area")
                        }
                    }
                    // Bubbles in layers, so overlapping ones fuse (Mason, 2 Dec): every ring under
                    // every picture, then the pills, placed outside the fused shapes.
                    ZStack {
                        ForEach(placed.reversed()) { item in
                            if item.capsule == nil { BubbleRing(bubble: item.bubble).position(item.point) }
                        }
                        ForEach(lives.indices, id: \.self) { i in CapsuleRing(live: lives[i]) }
                    }
                    .compositingGroup()
                    .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    ForEach(placed.reversed()) { item in
                        if let i = item.capsule {
                            // A capsule is drawn once, in its first turn's place.
                            if lives[i].capsule.members.first == item.id {
                                let members = placed.filter { $0.capsule == i }
                                CapsuleFace(live: lives[i], projection: projection, bubbles: members.map(\.bubble), sha: model.runner.packSHA)
                                    .accessibilityElement(children: .ignore)
                                    .accessibilityLabel(members.map(\.bubble.accessibilityLabel).joined(separator: ", then "))
                                    .accessibilityAddTraits(.isButton)
                                    .accessibilityIdentifier("bubble.\(item.id)")
                                    .onTapGesture { open(item.bubble) }
                                    .onChange(of: projection.version, initial: true) {
                                        for member in members { record(member.bubble, at: member.point) }
                                    }
                            }
                        } else {
                            BubbleView(bubble: item.bubble, sha: model.runner.packSHA, local: localView(at: item.bubble.coordinate))
                                .position(item.point)
                                .onTapGesture { open(item.bubble) }
                                .onChange(of: projection.version, initial: true) { record(item.bubble, at: item.point) }
                        }
                    }
                    ForEach(placed) { item in
                        if let box = item.pill {
                            // A pill is its bubble's label: tapping it opens the next turns too, and
                            // where a crowded group leaves it over another bubble, it doesn't swallow the tap.
                            BubblePill(bubble: item.bubble)
                                .contentShape(Capsule())
                                .onTapGesture { open(item.bubble) }
                                .position(x: box.x, y: box.y)
                        }
                    }
                    // On the route and steady, gliding from one fix to the next (`WalkerDot`).
                    if let fix = nav?.lastFix, let walker = model.walker, let p = projection.point(walker) {
                        WalkerPuck(course: fix.crs >= 0 ? fix.crs - projection.bearing : nil)
                            .position(p)
                            .animation(.linear(duration: model.fixInterval), value: model.walker)
                            .allowsHitTesting(false)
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

    /// The capsules planned at the last reframe whose turns are all still shown, laid out where
    /// the map puts their turns now.
    private func capsules(_ bubbles: [Bubble]) -> [LiveCapsule] {
        var points: [String: CGPoint] = [:]
        for bubble in bubbles where bubble.image != nil {
            if case .decision = bubble.kind, let p = projection.point(bubble.coordinate) { points[bubble.id] = p }
        }
        return projection.capsules.compactMap { LiveCapsule($0, points: points) }
    }

    /// Each bubble's place on screen and its pill's, clear of every bubble and capsule
    /// (`PillPlacement`). A capsule's turns sit where its zoom puts them.
    private func place(_ bubbles: [Bubble], capsules: [LiveCapsule], screen: CGSize) -> [PlacedBubble] {
        var inside: [String: Int] = [:]
        for (i, live) in capsules.enumerated() { for id in live.capsule.members { inside[id] = i } }
        let onScreen: [PlacedBubble] = bubbles.compactMap { b in
            if let i = inside[b.id], let p = capsules[i].position(b.id) {
                return PlacedBubble(bubble: b, point: p, capsule: i, radius: capsules[i].radius)
            }
            return projection.point(b.coordinate).map { PlacedBubble(bubble: b, point: $0, radius: b.diameter / 2) }
        }
        var discs = onScreen.map { PillPlacement.Disc(x: $0.point.x, y: $0.point.y, r: $0.radius + BubbleRing.width) }
        var sizes = onScreen.map { BubblePill.size(for: $0.bubble) }
        // The stretches between a capsule's turns keep pills off too.
        for live in capsules {
            for filler in CapsulePlan.discs(live.capsule) where filler.id == nil {
                discs.append(PillPlacement.Disc(x: filler.disc.x, y: filler.disc.y, r: filler.disc.r + BubbleRing.width))
                sizes.append(nil)
            }
        }
        let boxes = PillPlacement.place(discs: discs, sizes: sizes,
                                        bounds: .init(x: screen.width / 2, y: screen.height / 2, width: screen.width, height: screen.height))
        return onScreen.enumerated().map { i, item in
            var placed = item
            placed.pill = boxes[i]
            return placed
        }
    }

    /// Whether an area word at `p` is clear of every bubble, capsule and pill (a word is about 70 × 20 pt).
    private func clear(_ p: CGPoint, of placed: [PlacedBubble], capsules: [LiveCapsule]) -> Bool {
        let word = PillPlacement.Box(x: p.x, y: p.y, width: 70, height: 20)
        let point = CapsulePlan.Point(x: p.x, y: p.y)
        return placed.allSatisfy { item in
            hypot(item.point.x - p.x, item.point.y - p.y) > item.radius + BubbleRing.width + 10
                && !(item.pill.map { abs($0.x - word.x) < ($0.width + word.width) / 2 && abs($0.y - word.y) < ($0.height + word.height) / 2 } ?? false)
        } && capsules.allSatisfy { live in
            CapsulePlan.distance(point, toSegment: live.capsule.start, live.capsule.end) > live.radius + BubbleRing.width + 10
        }
    }

    /// The bubble's circle on screen and its picture, for the bubble-to-strip morph (T2).
    private func record(_ bubble: Bubble, at p: CGPoint) {
        let d = bubble.diameter
        model.bubbleFrames[bubble.id] = CGRect(x: p.x - d / 2, y: p.y - d / 2, width: d, height: d)
        model.bubbleLooks[bubble.id] = bubble.image.map { BubbleLook(image: $0, local: localView(at: bubble.coordinate)) }
    }

    /// The map's view at a junction: where points 5 m east and north of it land on screen.
    private func localView(at c: LatLon) -> LocalView? {
        guard let p = projection.point(c), let e = projection.point(Geo.destination(from: c, bearing: 90, distance: 5)),
              let n = projection.point(Geo.destination(from: c, bearing: 0, distance: 5)) else { return nil }
        return LocalView(at: p, east: e, north: n)
    }
}

struct PlacedBubble: Identifiable {
    var bubble: Bubble
    var point: CGPoint
    var pill: PillPlacement.Box?
    /// The capsule it sits in, if any (an index into the overview's capsules).
    var capsule: Int?
    /// How far its circle, or its capsule, reaches around `point`.
    var radius: CGFloat
    var id: String { bubble.id }
}

/// A bubble's white and blue (or dashed) ring, drawn under every bubble's picture: where bubbles
/// overlap, the pictures cover the rings between them and the group reads as one fused shape.
struct BubbleRing: View {
    let bubble: Bubble
    /// How far the widest ring reaches beyond the circle.
    static let width: Double = 4.5

    var body: some View {
        let d = bubble.diameter
        switch bubble.kind {
        case .decision where bubble.image == nil:
            Circle().fill(.white).frame(width: d + 4, height: d + 4)
        case .decision:
            // White next to the picture, then the route's blue; the next turn's is wider.
            let blue: CGFloat = d >= 132 ? 4 : 2
            ZStack {
                Circle().fill(Palette.route).frame(width: d + 4 + blue, height: d + 4 + blue)
                Circle().fill(.white).frame(width: d + 3, height: d + 3)
            }
        case .alternative:
            // Dashed as well as light blue (V0.2).
            ZStack {
                Circle().fill(.white).frame(width: d + 3, height: d + 3)
                Circle().stroke(Palette.alternative, style: StrokeStyle(lineWidth: 3, dash: [6, 4])).frame(width: d + 6, height: d + 6)
            }
        case .destination:
            Circle().fill(.white).frame(width: d + 3, height: d + 3)
        case .place:
            EmptyView()
        }
    }
}

/// A bubble's turn arrow and minutes, placed outside the bubbles by `PillPlacement`.
struct BubblePill: View {
    let bubble: Bubble

    var body: some View {
        switch bubble.kind {
        case .decision(let turn):
            // Every turn shows its direction: in the pill, or inside a solid bubble.
            MinutesPill(minutes: bubble.minutes, turn: bubble.image == nil ? nil : turn).fixedSize()
        case .alternative(_, let extra):
            MinutesPill(minutes: nil, extra: extra).fixedSize()
        case .destination:
            MinutesPill(minutes: bubble.minutes, destination: true).fixedSize()
        case .place:
            EmptyView()
        }
    }

    /// The pill's size, from its font, for placing it before it is drawn; nil without a pill.
    static func size(for bubble: Bubble) -> (width: Double, height: Double)? {
        switch bubble.kind {
        case .decision: MinutesPill.size(text: "\(bubble.minutes ?? 1) min", icon: bubble.image != nil)
        case .alternative(_, let extra): MinutesPill.size(text: "+\(extra) min", icon: false)
        case .destination: MinutesPill.size(text: "\(bubble.minutes ?? 1) min", icon: true)
        case .place: nil
        }
    }
}

/// One overview bubble's face (V1.3): its picture, solid circle or flag. Its ring and pill are
/// drawn in their own layers (`BubbleRing`, `BubblePill`).
struct BubbleView: View {
    let bubble: Bubble
    let sha: String
    /// The map's view at the bubble, which its picture is bent to.
    var local: LocalView?

    /// The circle is centred on the junction.
    var body: some View {
        face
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
        case .decision, .alternative:
            picture
                .frame(width: d, height: d)
                .clipShape(Circle())
        case .destination:
            // A flag shape as well as red (V0.2).
            Image(systemName: "flag.checkered")
                .font(.system(size: d * 0.38, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: d, height: d)
                .background(Circle().fill(Palette.destination))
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

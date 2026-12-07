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
            let screen = CGSize(width: geo.size.width + geo.safeAreaInsets.leading + geo.safeAreaInsets.trailing,
                                height: geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom)
            ZStack(alignment: .top) {
                OverviewMapView(model: model, projection: projection, imagery: study.stageImagery,
                                padding: Self.mapPadding(safe: geo.safeAreaInsets))
                    .ignoresSafeArea()

                // In the map's own coordinates (full screen): area type words (V0.2), windows, route, walker.
                ZStack {
                    // Runs of touching turns show as one capsule (Mason, 3 Dec).
                    let lives = capsules(bubbles)
                    // Bubbles and their pills are placed first, so area words can step aside for them.
                    let placed = place(bubbles, capsules: lives, screen: screen)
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
                    // Every ring under the imagery: where windows overlap, the imagery covers the
                    // rings between them and they read as one shape (Mason, 2 Dec).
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
                    // The windows: the stage's imagery at 1×, continuous with the map (Mason, 4 Dec).
                    StageImageryLayer(projection: projection, windows: windows(placed, capsules: lives))
                    // The route and alternatives over map and imagery alike, at one width.
                    if let nav {
                        RouteLines(leg: model.leg, nav: nav, projection: projection,
                                   turns: placed.filter { $0.bubble.window && $0.bubble.isDecision }.map { ($0.id, $0.bubble.diameter / 2) })
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                    // Where the route ends, in the destination's window (or its capsule).
                    ForEach(placed.filter { $0.bubble.window && $0.bubble.kind == .destination }) { item in
                        DestinationMarker().position(item.point)
                    }
                    ForEach(placed.reversed()) { item in
                        if let i = item.capsule {
                            // A capsule takes taps once, in its first turn's place.
                            if lives[i].capsule.members.first == item.id {
                                let members = placed.filter { $0.capsule == i }
                                CapsuleTarget(live: lives[i], bubbles: members.map(\.bubble))
                                    .onTapGesture { open(item.bubble) }
                                    .onChange(of: projection.version, initial: true) {
                                        for member in members { record(member.bubble, at: member.point) }
                                    }
                            }
                        } else {
                            BubbleView(bubble: item.bubble)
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
            .onChange(of: projection.version, initial: true) { recordLook(bubbles) }
            .onChange(of: study.stageImagery.generation) { recordLook(bubbles) }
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

    /// The capsules planned at the last reframe, laid out where the map puts their turns now. A
    /// turn reached drops out; one left alone is a plain window again.
    private func capsules(_ bubbles: [Bubble]) -> [LiveCapsule] {
        let windows = Dictionary(bubbles.filter { $0.window && $0.isTurn }.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return projection.groups.compactMap { group in
            let members = group.compactMap { id -> CapsulePlan.Member? in
                guard let bubble = windows[id], let p = projection.point(bubble.coordinate) else { return nil }
                return CapsulePlan.Member(id: id, point: .init(x: p.x, y: p.y), diameter: bubble.diameter)
            }
            return CapsulePlan.capsule(members).map(LiveCapsule.init)
        }
    }

    /// The windows' outlines on screen, for the imagery's mask.
    private func windows(_ placed: [PlacedBubble], capsules: [LiveCapsule]) -> [WindowOutline] {
        placed.filter { $0.bubble.window && $0.capsule == nil }.map { .circle(centre: $0.point, radius: $0.bubble.diameter / 2) }
            + capsules.map { .stadium(start: $0.start, end: $0.end, radius: $0.radius) }
    }

    /// Each bubble's place on screen and its pill's, clear of every bubble and capsule
    /// (`PillPlacement`).
    private func place(_ bubbles: [Bubble], capsules: [LiveCapsule], screen: CGSize) -> [PlacedBubble] {
        var inside: [String: Int] = [:]
        for (i, live) in capsules.enumerated() { for id in live.capsule.members { inside[id] = i } }
        let onScreen: [PlacedBubble] = bubbles.compactMap { b in
            guard let p = projection.point(b.coordinate) else { return nil }
            if let i = inside[b.id] { return PlacedBubble(bubble: b, point: p, capsule: i, radius: capsules[i].radius) }
            return PlacedBubble(bubble: b, point: p, radius: b.diameter / 2)
        }
        var discs = onScreen.map { PillPlacement.Disc(x: $0.point.x, y: $0.point.y, r: $0.radius + BubbleRing.width) }
        var sizes = onScreen.map { BubblePill.size(for: $0.bubble) }
        // The stretches between a capsule's turns keep pills off too.
        for live in capsules {
            for disc in CapsulePlan.discs(live.capsule) {
                discs.append(PillPlacement.Disc(x: disc.x, y: disc.y, r: disc.r + BubbleRing.width))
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

    /// The bubble's circle on screen, for the bubble-to-strip morph (T2).
    private func record(_ bubble: Bubble, at p: CGPoint) {
        let d = bubble.diameter
        model.bubbleFrames[bubble.id] = CGRect(x: p.x - d / 2, y: p.y - d / 2, width: d, height: d)
    }

    /// What the windows show, so the morph to the next turns starts from it (T2).
    private func recordLook(_ bubbles: [Bubble]) {
        let windows = Set(bubbles.filter(\.window).map(\.id))
        for key in projection.stages.reversed() {
            if let picture = study.stageImagery.picture(key), let h = picture.homography(projection.point) {
                model.overviewLook = OverviewLook(image: picture.image, transform: h.projection, windows: windows)
                return
            }
        }
        model.overviewLook = nil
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

/// A bubble's white and blue (or dashed) ring, drawn under the imagery: where windows overlap,
/// the imagery covers the rings between them and the group reads as one shape. A window's ring
/// is only a ring, so with no imagery the window shows the base map through it.
struct BubbleRing: View {
    let bubble: Bubble
    /// How far the widest ring reaches beyond the circle.
    static let width: Double = 4.5

    /// The blue ring's width: the next turn's is wider.
    static func blue(radius: CGFloat) -> CGFloat { radius >= 66 ? 2.5 : 1.5 }

    var body: some View {
        let d = bubble.diameter
        switch bubble.kind {
        case .decision where !bubble.window:
            Circle().fill(.white).frame(width: d + 4, height: d + 4)
        case .decision:
            // White next to the imagery, then the route's blue.
            let blue = Self.blue(radius: d / 2)
            ZStack {
                Circle().stroke(Palette.route, lineWidth: blue).frame(width: d + 3 + blue, height: d + 3 + blue)
                Circle().stroke(.white, lineWidth: 1.5).frame(width: d + 1.5, height: d + 1.5)
            }
        case .alternative:
            // Dashed as well as light blue (V0.2).
            ZStack {
                Circle().stroke(.white, lineWidth: 1.5).frame(width: d + 1.5, height: d + 1.5)
                Circle().stroke(Palette.alternative, style: StrokeStyle(lineWidth: 3, dash: [6, 4])).frame(width: d + 6, height: d + 6)
            }
        case .destination where bubble.window:
            // White next to the imagery, then red, as the flag bubble is (`DestinationMarker` adds the flag).
            let red = Self.blue(radius: d / 2) + 0.5
            ZStack {
                Circle().stroke(Palette.destination, lineWidth: red).frame(width: d + 3 + red, height: d + 3 + red)
                Circle().stroke(.white, lineWidth: 1.5).frame(width: d + 1.5, height: d + 1.5)
            }
        case .destination:
            Circle().fill(.white).frame(width: d + 3, height: d + 3)
        case .place:
            EmptyView()
        }
    }
}

/// The next turn's arrow and minutes (the destination's flag once it is next), or an
/// alternative's extra minutes, placed outside the bubbles by `PillPlacement`. No other bubble
/// has a pill (`Bubble.pill`, Mason 6 Dec).
struct BubblePill: View {
    let bubble: Bubble

    var body: some View {
        if bubble.pill {
            switch bubble.kind {
            case .decision(let turn): MinutesPill(minutes: bubble.minutes, turn: bubble.window ? turn : nil).fixedSize()
            case .alternative(_, let extra): MinutesPill(minutes: nil, extra: extra).fixedSize()
            case .destination: MinutesPill(minutes: bubble.minutes, destination: true).fixedSize()
            case .place: EmptyView()
            }
        }
    }

    /// The pill's size, from its font, for placing it before it is drawn; nil without a pill.
    static func size(for bubble: Bubble) -> (width: Double, height: Double)? {
        guard bubble.pill else { return nil }
        return switch bubble.kind {
        case .decision: MinutesPill.size(text: "\(bubble.minutes ?? 1) min", icon: bubble.window)
        case .alternative(_, let extra): MinutesPill.size(text: "+\(extra) min", icon: false)
        case .destination: MinutesPill.size(text: "\(bubble.minutes ?? 1) min", icon: true)
        case .place: nil
        }
    }
}

/// One overview bubble (V1.3): a window onto the imagery takes taps here and shows through
/// `StageImageryLayer`; a solid bubble draws its circle or flag. Rings and pills are drawn in
/// their own layers (`BubbleRing`, `BubblePill`).
struct BubbleView: View {
    let bubble: Bubble

    /// The circle is centred on the junction.
    var body: some View {
        face
            .contentShape(Circle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(bubble.accessibilityLabel)
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("bubble.\(bubble.id)")
    }

    @ViewBuilder private var face: some View {
        let d = bubble.diameter
        switch bubble.kind {
        case .decision where bubble.window, .alternative where bubble.window, .destination where bubble.window:
            // The imagery shows through from below; this only takes the taps.
            Circle().fill(.white.opacity(0.001)).frame(width: d, height: d)
        case .decision(let turn):
            // Turns beyond the next four (V1.3): a small blue circle with the turn arrow, as well
            // as colour (V0.2).
            Image(systemName: turnSymbol(turn))
                .font(.system(size: d * 0.45, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: d, height: d)
                .background(Circle().fill(Palette.route))
        case .alternative:
            Circle().fill(Palette.alternative).frame(width: d, height: d)
        case .destination:
            // Beyond the next four: a flag shape as well as red (V0.2).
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

extension Bubble {
    var isDecision: Bool {
        if case .decision = kind { true } else { false }
    }

    /// A turn or the destination, which joins capsules as the last turn (Mason, 6 Dec).
    var isTurn: Bool { isDecision || kind == .destination }
}

/// From the route's end to the destination, which can lie a few metres off it (within
/// `arrival_m`): dotted, as the pictures draw it (`OverlayPainter`).
struct LastStretch: View {
    let from: CGPoint
    let to: CGPoint

    var body: some View {
        let line = Path { p in
            p.move(to: from)
            p.addLine(to: to)
        }
        ZStack {
            line.stroke(.white.opacity(0.9), style: StrokeStyle(lineWidth: 8, lineCap: .round, dash: [0, 10]))
            line.stroke(Palette.route, style: StrokeStyle(lineWidth: 5, lineCap: .round, dash: [0, 10]))
        }
    }
}

/// The destination's marker in its window: a red disc with a flag on a white ring, as on its
/// pictures (`OverlayPainter`). Its bubble carries the label.
struct DestinationMarker: View {
    var body: some View {
        Image(systemName: "flag.checkered")
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 24, height: 24)
            .background(Circle().fill(Palette.destination))
            .overlay(Circle().stroke(.white, lineWidth: 2))
            .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// A window's outline on the map: a turn's or an alternative's circle, or a capsule.
nonisolated enum WindowOutline: Equatable {
    case circle(centre: CGPoint, radius: CGFloat)
    case stadium(start: CGPoint, end: CGPoint, radius: CGFloat)
}

/// Every window's outline as one shape, in the map's coordinates. All turn the same way, so
/// where they overlap the shape is their union.
nonisolated struct WindowsShape: Shape {
    let windows: [WindowOutline]

    func path(in rect: CGRect) -> Path {
        var p = Path()
        for window in windows {
            switch window {
            case .circle(let c, let r):
                p.move(to: CGPoint(x: c.x + r, y: c.y))
                p.addArc(center: c, radius: r, startAngle: .zero, endAngle: .degrees(360), clockwise: false)
                p.closeSubpath()
            case .stadium(let a, let b, let r):
                p.addPath(Stadium(start: a, end: b, radius: r).path(in: rect))
            }
        }
        return p
    }
}

/// The stage's imagery through the windows (V1.3, Mason 4 Dec): one picture for the whole view,
/// mapped onto the map through its ground points so it moves with the map as it eases, and shown
/// only inside the windows. It fades in when it is ready; until then the windows show the map.
struct StageImageryLayer: View {
    @Environment(StudyModel.self) private var study
    let projection: MapProjection
    let windows: [WindowOutline]

    private struct Shown: Identifiable {
        let id: String
        let picture: StageImagery.Picture
        let homography: Homography
    }

    var body: some View {
        let _ = study.stageImagery.generation
        let shown = projection.stages.compactMap { key -> Shown? in
            guard let picture = study.stageImagery.picture(key), let h = picture.homography(projection.point) else { return nil }
            return Shown(id: key, picture: picture, homography: h)
        }
        // Filling the overlay, whose coordinates are the map's; the pictures hang from its corner
        // without sizing it, so a picture never feeds back into the map's layout.
        Color.clear
            .overlay(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    ForEach(shown) { item in
                        Image(uiImage: item.picture.image)
                            .resizable()
                            .frame(width: item.picture.image.size.width, height: item.picture.image.size.height)
                            .projectionEffect(item.homography.projection)
                            .transition(.opacity)
                    }
                }
            }
            .clipShape(WindowsShape(windows: windows))
        .animation(.easeIn(duration: 0.4), value: shown.map(\.id))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The path being followed in blue and the alternatives still ahead dashed light blue, each on a
/// white casing (V1.2), drawn over map and imagery alike so a line keeps its width as it passes
/// through a window. Each turn showing as a window gets a white chevron just past it, pointing the
/// way on.
struct RouteLines: View {
    let leg: RouteLeg
    let nav: NavState
    let projection: MapProjection
    /// The turns showing as windows, with their window's radius.
    let turns: [(id: String, radius: CGFloat)]

    var body: some View {
        let _ = projection.version
        let path = leg.path(nav.activePath) ?? leg.main
        let alternatives = leg.alternatives.filter { nav.alternativeMinutes[$0.id] != nil }.map { line($0.line.points) }
        let route = line(path.points)
        ZStack {
            ForEach(alternatives.indices, id: \.self) { i in
                alternatives[i].stroke(.white.opacity(0.85), style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round))
                alternatives[i].stroke(Palette.alternative, style: StrokeStyle(lineWidth: 5, lineCap: .butt, lineJoin: .round, dash: [8, 6]))
            }
            route.stroke(.white.opacity(0.9), style: StrokeStyle(lineWidth: 11, lineCap: .round, lineJoin: .round))
            route.stroke(Palette.route, style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
            if let end = path.end, let a = projection.point(end), let b = projection.point(leg.destination) {
                LastStretch(from: a, to: b)
            }
            chevrons(path).stroke(.white, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
        }
    }

    /// The line on screen, broken where the map can't place a point.
    private func line(_ points: [LatLon]) -> Path {
        var p = Path()
        var drawing = false
        for c in points {
            guard let q = projection.point(c), !(q.x == -1 && q.y == -1) else {
                drawing = false
                continue
            }
            if drawing { p.addLine(to: q) } else { p.move(to: q) }
            drawing = true
        }
        return p
    }

    /// A chevron on the path halfway from each window's turn to its edge, pointing the way on.
    private func chevrons(_ path: Polyline) -> Path {
        var p = Path()
        let points = leg.decisionPoints(onPath: nav.activePath)
        for turn in turns {
            guard let along = points.first(where: { $0.point.name == turn.id })?.along,
                  let at = projection.point(path.point(at: along)) else { continue }
            var previous = at
            var s = along
            while s < min(along + 200, path.length) {
                s += 2
                guard let q = projection.point(path.point(at: s)) else { break }
                if hypot(q.x - at.x, q.y - at.y) >= turn.radius * 0.5 {
                    let angle = atan2(q.y - previous.y, q.x - previous.x)
                    let size: CGFloat = 4.5, spread = CGFloat.pi / 4
                    let tip = CGPoint(x: q.x + size * 0.5 * cos(angle), y: q.y + size * 0.5 * sin(angle))
                    p.move(to: CGPoint(x: tip.x - size * cos(angle - spread), y: tip.y - size * sin(angle - spread)))
                    p.addLine(to: tip)
                    p.addLine(to: CGPoint(x: tip.x - size * cos(angle + spread), y: tip.y - size * sin(angle + spread)))
                    break
                }
                previous = q
            }
        }
        return p
    }
}

/// The overview's imagery as the windows show it, and which bubbles are windows, so the
/// bubble-to-strip morph starts from what was on screen (T2).
struct OverviewLook {
    let image: UIImage
    /// Picture points to the screen's.
    let transform: ProjectionTransform
    let windows: Set<String>
}

/// A window's imagery as it grows into its strip (T2): the ground at the window's centre stays in
/// the middle and enlarges with it, while the strip's own picture fades in over it.
struct WindowMorphPicture: View {
    let look: OverviewLook
    /// The window on screen, and the frame it has grown to.
    let from: CGRect
    let to: CGRect

    var body: some View {
        let k = sqrt(max(to.width * to.height, 1) / max(from.width * from.height, 1))
        let place = CGAffineTransform(translationX: -from.midX, y: -from.midY)
            .concatenating(CGAffineTransform(scaleX: k, y: k))
            .concatenating(CGAffineTransform(translationX: to.width / 2, y: to.height / 2))
        Image(uiImage: look.image)
            .resizable()
            .frame(width: look.image.size.width, height: look.image.size.height)
            .projectionEffect(look.transform.concatenating(ProjectionTransform(place)))
            .frame(width: to.width, height: to.height, alignment: .topLeading)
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

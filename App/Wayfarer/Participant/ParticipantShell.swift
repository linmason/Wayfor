import ParticipantPlan
import SitePack
import SwiftUI

/// The participant's views and the changes between them (spec §4.5). During a change to or from
/// the next turns, a morph layer moves each piece between its two places (T2, T3).
struct ParticipantShell: View {
    @Environment(AppModel.self) private var app
    @Environment(StudyModel.self) private var study
    let model: ParticipantModel
    /// What the current drag does, decided on its first movement.
    @State private var drag: DragKind?
    /// Whether a drag is under way; it resets on its own when the system cancels one.
    @GestureState private var dragging = false

    enum DragKind { case swipeBack, pull, none }

    /// How far the finger pulls compass mode's sheet for the whole change, as a share of the screen's height.
    static let pullDistance: CGFloat = 0.55

    var body: some View {
        GeometryReader { geo in
            let full = CGSize(width: geo.size.width + geo.safeAreaInsets.leading + geo.safeAreaInsets.trailing,
                              height: geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom)
            ZStack {
                if let t = model.transition {
                    transitionLayer(t, full: full, safe: geo.safeAreaInsets)
                } else {
                    screen(model.view)
                }
                if model.runner.isSimulated {
                    // Test runs only: participants never see a simulated walk.
                    Text("Simulated ×\(Int(model.runner.speed))")
                        .font(.caption2).foregroundStyle(.secondary)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(.white.opacity(0.8)))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                        .padding(8)
                        .accessibilityIdentifier("leg.simulated")
                        .allowsHitTesting(false)
                }
                if app.launch.uiTestLog {
                    Text(model.viewLog.joined(separator: " "))
                        .font(.caption2.monospaced())
                        .padding(4)
                        .background(.yellow.opacity(0.8))
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .accessibilityIdentifier("debug.viewLog")
                        .allowsHitTesting(false)
                }
            }
        }
        // One drag recogniser for every change, on a view that stays put while the views swap (T1).
        .gesture(DragGesture(minimumDistance: 12, coordinateSpace: .global).updating($dragging) { _, active, _ in
            active = true
        }.onChanged { v in
            dragChanged(v)
        }.onEnded { v in
            switch drag {
            case .swipeBack: model.release(velocity: -v.velocity.height)
            case .pull: model.release(velocity: v.velocity.height)
            default: break
            }
            drag = nil
        })
        // SwiftUI doesn't call onEnded when the system cancels a drag, which would leave the change
        // where the finger last had it: let go of it here, as if lifted without a flick.
        .onChange(of: dragging) { _, active in
            guard !active, let kind = drag else { return }
            if kind == .pull || kind == .swipeBack { model.release(velocity: 0) }
            drag = nil
        }
        .onChange(of: model.runner.nav) { model.navChanged() }
        // Compass mode's turn pictures, asked for whichever view shows, so they're ready when it opens.
        .onChange(of: ringShots, initial: true) { _, shots in
            study.ringImagery.want(now: shots.first, soon: Array(shots.dropFirst()))
        }
        // A container, so the children keep their own identifiers.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("participant.\(model.view.rawValue)")
    }

    /// Compass mode's turn pictures: the discs on its inner ring, then the next two turns (`RingShots`).
    private var ringShots: [StageImagery.Shot] {
        guard let nav = model.nav else { return [] }
        return RingShots.wanted(leg: model.leg, state: nav, geometry: CompassGeometry(size: UIScreen.main.bounds.size),
                                settings: model.settings, first: study.snapshots.first, walker: model.walker)
    }

    private func dragChanged(_ v: DragGesture.Value) {
        let screen = UIScreen.main.bounds.size
        if drag == nil {
            if model.transition != nil && model.transition?.interactive == false {
                drag = DragKind.none
            } else if model.view == .nextTurns && v.translation.height < 0 {
                drag = .swipeBack
            } else if model.view == .compass && v.translation.height > 0,
                      v.startLocation.y < CompassGeometry(size: screen).sheetEdge(x: v.startLocation.x, flatten: 0) {
                drag = .pull
            } else {
                drag = DragKind.none
            }
        }
        switch drag {
        case .swipeBack:
            model.drag(to: model.nextTurnsOrigin, via: .swipe, progress: DragRule.progress(translation: -v.translation.height, distance: screen.height * 0.5))
        case .pull:
            model.drag(to: .nextTurns, via: .pull, progress: DragRule.progress(translation: v.translation.height, distance: screen.height * Self.pullDistance))
        default:
            break
        }
    }

    @ViewBuilder private func screen(_ view: ParticipantView) -> some View {
        switch view {
        case .overview: OverviewView(model: model)
        case .nextTurns: NextTurnsView(model: model)
        case .compass: CompassView(model: model)
        }
    }

    @ViewBuilder private func transitionLayer(_ t: ParticipantModel.Transition, full: CGSize, safe: EdgeInsets) -> some View {
        if t.from == .nextTurns || t.to == .nextTurns {
            // s: how far towards the next turns.
            let s = t.to == .nextTurns ? t.progress : 1 - t.progress
            let other = t.to == .nextTurns ? t.from : t.to
            ZStack {
                screen(other)
                Color(.systemGroupedBackground).opacity(s).ignoresSafeArea().allowsHitTesting(false)
                MorphLayer(model: model, other: other, s: s, full: full, safe: safe).allowsHitTesting(false)
            }
        } else {
            // Overview and compass mode crossfade.
            ZStack {
                screen(t.from).opacity(1 - t.progress)
                screen(t.to).opacity(t.progress)
            }
            .allowsHitTesting(false)
        }
    }
}

/// Moves each of the next turns between its overview bubble (or compass ring / sheet) and its
/// strip: frame, corner radius and image all follow `s` (T2, T3).
struct MorphLayer: View {
    @Environment(StudyModel.self) private var study
    let model: ParticipantModel
    let other: ParticipantView
    let s: Double
    let full: CGSize
    let safe: EdgeInsets

    var body: some View {
        let strips = model.nav.map { NextTurnsPlan.strips(leg: model.leg, state: $0, settings: model.settings) } ?? []
        let targets = NextTurnsLayout.frames(count: strips.count, size: full, safe: safe)
        let ringFirst = model.nav.map { CompassPlan.nextIsInsideRing(leg: model.leg, state: $0, settings: model.settings, walker: model.walker) } ?? false
        if other == .compass {
            compassPull(strips: strips, targets: targets, ringFirst: ringFirst)
        } else {
            bubbleMorph(strips: strips, targets: targets, ringFirst: ringFirst)
        }
    }

    /// Compass mode to the next turns (T3, Mason 2 and 4 Dec): one continuous change, all of it
    /// following the finger from the start. The preview's picture zooms out and moves to where its
    /// strip goes while the sheet's edge comes down and straightens, uncovering the rest of the
    /// picture (it never zooms in), and the strips above it slide down from the top of the screen.
    /// If the next turn is inside the ring, the ring becomes the first strip.
    @ViewBuilder private func compassPull(strips: [NextTurnsPlan.Strip], targets: [CGRect], ringFirst: Bool) -> some View {
        let g = CompassGeometry(size: full)
        let preview = model.nav.flatMap { CompassPlan.previewTurn(leg: model.leg, state: $0, settings: model.settings, walker: model.walker) }
        let k = preview.flatMap { p in strips.firstIndex { $0.id == p.point.name } }
        let s = CGFloat(self.s)
        let reach = previewReach(g, key: k.map { strips[$0].imageKey } ?? nil)
        // The section the preview shows: the whole picture's box at rest, less what the arched
        // edge hides, going to the strip's place. Picture and box move together, so the box
        // never runs past the picture's edges.
        let previewFrame: CGRect? = k.map { k in lerp(CGRect(x: 0, y: 0, width: full.width, height: reach), targets[k], Double(s)) }
        ZStack {
            ForEach(Array(zip(strips, targets).enumerated()), id: \.offset) { i, pair in
                let (strip, target) = pair
                if i == k, let frame = previewFrame {
                    // From the sheet's place and scale to the strip's, in step with the box.
                    let scale = g.previewScale(settings: model.settings), end = stripScale(target)
                    let junction = CGPoint(x: g.previewJunction.x + (target.midX - g.previewJunction.x) * s,
                                           y: g.previewJunction.y + (target.midY - g.previewJunction.y) * s)
                    PreviewPicture(key: strip.imageKey, sha: model.runner.packSHA,
                                   junction: CGPoint(x: junction.x - frame.minX, y: junction.y - frame.minY),
                                   // The strip, the sheet picture's top, takes over only at the end,
                                   // where nothing of the sheet picture below it still shows.
                                   scale: scale + (end - scale) * s, strip: smoothstep(0.8, 1, s))
                        .frame(width: frame.width, height: max(frame.height, 1))
                        .clipShape(PullSheetShape(geometry: g, origin: frame.origin, arch: 1 - s, radius: NextTurnsLayout.cornerRadius * s))
                        .overlay(alignment: .bottom) {
                            // The sheet's grab bar, on the edge's middle, fading as the edge straightens.
                            Capsule().fill(.white.opacity(0.9)).frame(width: 40, height: 5)
                                .offset(y: -16 - (frame.maxY - g.sheetEdge(x: g.center.x, flatten: 0)) * (1 - s))
                                .opacity(1 - smoothstep(0, 0.3, s))
                        }
                        .shadow(color: .black.opacity(0.25 * (1 - s)), radius: 8, y: 4)
                        .position(x: frame.midX, y: frame.midY)
                } else if i == 0, ringFirst, let pull = ringPull(g) {
                    // The ring becomes the first strip (T3): the turn's disc, as the ring shows it,
                    // carried to the strip's place (`RingPull`; Mason, 11 Dec).
                    RingPull(model: model, point: pull.point, picture: pull.picture, geometry: g, target: target,
                             stripScale: stripScale(target), imageKey: strip.imageKey, s: s)
                } else if i == 0, ringFirst {
                    // Before the disc's picture is ready: from the inner ring's circle to the
                    // strip's place, fading in as it goes, so the pull starts from the ring as it
                    // is and the pointer shrinks under it. (It used to start as the turn's bubble
                    // picture over the pointer, at full strength, hiding the arrow at once.)
                    let ring = CGRect(x: g.center.x - g.innerRadius, y: g.center.y - g.innerRadius,
                                      width: g.innerRadius * 2, height: g.innerRadius * 2)
                    let frame = lerp(ring, target, Double(s))
                    KeyedJunctionImage(key: strip.imageKey, variant: .strip, sha: model.runner.packSHA)
                        .frame(width: max(frame.width, 1), height: max(frame.height, 1))
                        .clipShape(RoundedRectangle(cornerRadius: g.innerRadius + (NextTurnsLayout.cornerRadius - g.innerRadius) * s))
                        .opacity(smoothstep(0, 0.5, s))
                        .position(x: frame.midX, y: frame.midY)
                } else {
                    // Above the preview: stacked on it, sliding down from the top edge as it zooms out.
                    // Below it (the next turns inside the ring): rising from the bottom edge.
                    let dy: CGFloat = {
                        guard let k, let frame = previewFrame else { return -(1 - smoothstep(0, 1, s)) * target.maxY }
                        return i > k ? frame.minY - targets[k].minY : (1 - s) * (full.height - target.minY)
                    }()
                    KeyedJunctionImage(key: strip.imageKey, variant: .strip, sha: model.runner.packSHA)
                        .frame(width: target.width, height: target.height)
                        .clipShape(RoundedRectangle(cornerRadius: NextTurnsLayout.cornerRadius))
                        .position(x: target.midX, y: target.midY + dy)
                }
            }
        }
        .ignoresSafeArea()
    }

    /// The turn inside the ring and its disc's picture, as the ring shows it, if it is ready.
    private func ringPull(_ g: CompassGeometry) -> (point: DecisionPoint, picture: StageImagery.Picture)? {
        guard let nav = model.nav,
              let point = CompassPlan.ringTurn(leg: model.leg, state: nav, settings: model.settings, walker: model.walker) else { return nil }
        let shot = RingShots.shot(point, geometry: g, settings: model.settings, first: study.snapshots.first)
        return study.ringImagery.picture(shot.key).map { (point, $0) }
    }

    /// Where the preview's picture ends at rest, under the ring. Without a sheet picture (a pack
    /// rendered before 4 Dec), the strip stands in and ends at the sheet's sides.
    private func previewReach(_ g: CompassGeometry, key: String?) -> CGFloat {
        let sheet = key.flatMap { study.images.image(key: $0, variant: .sheet, sha: model.runner.packSHA) } != nil
        return sheet ? g.previewReach(settings: model.settings) : g.sheetBottom
    }

    /// The points per picture pixel at which a strip fills its place in the next turns.
    private func stripScale(_ target: CGRect) -> CGFloat {
        let size = JunctionImageStore.size(.strip, settings: model.settings)
        return max(target.width / size.width, target.height / size.height)
    }

    private func smoothstep(_ a: CGFloat, _ b: CGFloat, _ x: CGFloat) -> CGFloat {
        let t = min(max((x - a) / (b - a), 0), 1)
        return t * t * (3 - 2 * t)
    }

    /// The overview's bubbles growing into their strips (T2).
    @ViewBuilder private func bubbleMorph(strips: [NextTurnsPlan.Strip], targets: [CGRect], ringFirst: Bool) -> some View {
        ZStack {
            ForEach(Array(zip(strips, targets).enumerated()), id: \.offset) { i, pair in
                let (strip, target) = pair
                let source = sourceFrame(strip: strip, index: i, target: target, ringFirst: ringFirst)
                let frame = lerp(source.rect, target, s)
                let radius = source.radius + (NextTurnsLayout.cornerRadius - source.radius) * s
                ZStack {
                    // From what the overview's window showed (or the junction's own bubble picture), growing with it.
                    if other == .overview, let look = model.overviewLook, look.windows.contains(strip.id), !source.fades {
                        WindowMorphPicture(look: look, from: source.rect, to: frame).opacity(1 - s)
                    } else {
                        KeyedJunctionImage(key: strip.imageKey, variant: .bubble, sha: model.runner.packSHA).opacity(1 - s)
                    }
                    KeyedJunctionImage(key: strip.imageKey, variant: .strip, sha: model.runner.packSHA).opacity(s)
                }
                .frame(width: max(frame.width, 1), height: max(frame.height, 1))
                .clipShape(RoundedRectangle(cornerRadius: radius))
                .opacity(source.fades ? s : 1)
                .position(x: frame.midX, y: frame.midY)
            }
        }
        .ignoresSafeArea()
    }

    private func sourceFrame(strip: NextTurnsPlan.Strip, index: Int, target: CGRect, ringFirst: Bool)
        -> (rect: CGRect, radius: CGFloat, fades: Bool) {
        switch other {
        case .overview:
            // Each bubble slides to its strip's place and its circle grows into it (T2).
            if let bubble = model.bubbleFrames[strip.id] { return (bubble, bubble.width / 2, false) }
            return (CGRect(x: target.midX - 20, y: full.height, width: 40, height: 40), 20, true)
        case .compass:
            // The ring becomes the first strip when the next turn is inside it; otherwise the
            // sheet's edge slides down and the strips fill in (T3).
            if index == 0, ringFirst { return (model.ringFrame, model.ringFrame.width / 2, false) }
            let sheet = model.sheetFrame
            return (CGRect(x: target.minX, y: min(target.minY, sheet.maxY - target.height), width: target.width, height: target.height),
                    NextTurnsLayout.cornerRadius, true)
        case .nextTurns:
            return (target, NextTurnsLayout.cornerRadius, false)
        }
    }

    private func lerp(_ a: CGRect, _ b: CGRect, _ t: Double) -> CGRect {
        let t = CGFloat(t)
        return CGRect(x: a.minX + (b.minX - a.minX) * t, y: a.minY + (b.minY - a.minY) * t,
                      width: a.width + (b.width - a.width) * t, height: a.height + (b.height - a.height) * t)
    }
}

/// The preview's outline during the pull: a rectangle whose lower edge still follows the ring's
/// arc by `arch` (1 at rest, 0 once straight), with corners rounding to a strip's. In the
/// frame's own coordinates; `origin` is where the frame starts on screen.
nonisolated struct PullSheetShape: Shape {
    let geometry: CompassGeometry
    let origin: CGPoint
    let arch: CGFloat
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let r = min(radius, rect.width / 2, rect.height / 2)
        // How far the edge stands above the frame's bottom at x: where the ring's arc is, by `arch`.
        func rise(_ x: CGFloat) -> CGFloat {
            max(origin.y + rect.height - geometry.sheetEdge(x: origin.x + x, flatten: 0), 0) * arch
        }
        var p = Path()
        p.move(to: CGPoint(x: r, y: 0))
        p.addLine(to: CGPoint(x: rect.width - r, y: 0))
        p.addArc(center: CGPoint(x: rect.width - r, y: r), radius: r, startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
        p.addLine(to: CGPoint(x: rect.width, y: rect.height - r - rise(rect.width)))
        p.addArc(center: CGPoint(x: rect.width - r, y: rect.height - r - rise(rect.width)), radius: r,
                 startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        for x in stride(from: rect.width - r, through: r, by: -4) {
            p.addLine(to: CGPoint(x: x, y: rect.height - rise(x)))
        }
        p.addLine(to: CGPoint(x: r, y: rect.height - rise(r)))
        p.addArc(center: CGPoint(x: r, y: rect.height - r - rise(0)), radius: r, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        p.addLine(to: CGPoint(x: 0, y: r))
        p.addArc(center: CGPoint(x: r, y: r), radius: r, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        p.closeSubpath()
        return p
    }
}

import ParticipantPlan
import SitePack
import SwiftUI

/// The participant's views and the changes between them (spec §4.5). During a change to or from
/// the next turns, a morph layer moves each piece between its two places (T2, T3).
struct ParticipantShell: View {
    @Environment(AppModel.self) private var app
    let model: ParticipantModel
    /// What the current drag does, decided on its first movement.
    @State private var drag: DragKind?

    enum DragKind { case swipeBack, pull, none }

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
        .gesture(DragGesture(minimumDistance: 12, coordinateSpace: .global).onChanged { v in
            dragChanged(v)
        }.onEnded { v in
            switch drag {
            case .swipeBack: model.release(velocity: -v.velocity.height)
            case .pull: model.release(velocity: v.velocity.height)
            default: break
            }
            drag = nil
        })
        .onChange(of: model.runner.nav) { model.navChanged() }
        // A container, so the children keep their own identifiers.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("participant.\(model.view.rawValue)")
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
            model.drag(to: .nextTurns, via: .pull, progress: DragRule.progress(translation: v.translation.height, distance: screen.height * 0.55))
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

    /// Compass mode to the next turns (T3, Mason 2 Dec). The sheet's preview fills the section
    /// above the descending edge, its arc straightening; then it settles into its strip while the
    /// strips above it slide down from the top of the screen. If the next turn is inside the ring,
    /// the ring becomes the first strip.
    @ViewBuilder private func compassPull(strips: [NextTurnsPlan.Strip], targets: [CGRect], ringFirst: Bool) -> some View {
        let g = CompassGeometry(size: full)
        let preview = model.nav.flatMap { CompassPlan.previewTurn(leg: model.leg, state: $0, settings: model.settings, walker: model.walker) }
        let k = preview.flatMap { p in strips.firstIndex { $0.id == p.point.name } }
        let s = CGFloat(self.s)
        // First the edge comes down with the finger; from a third of the way the preview settles.
        let settle = smoothstep(0.35, 1, s), arch = 1 - smoothstep(0, 0.35, s)
        let previewFrame: CGRect? = k.map { k in
            let t = targets[k]
            let bottom = g.sheetBottom + (t.maxY - g.sheetBottom) * s
            let top = t.minY * settle
            return CGRect(x: t.minX * settle, y: top, width: full.width + (t.width - full.width) * settle, height: max(bottom - top, 1))
        }
        ZStack {
            ForEach(Array(zip(strips, targets).enumerated()), id: \.offset) { i, pair in
                let (strip, target) = pair
                if i == k, let frame = previewFrame {
                    let radius = NextTurnsLayout.cornerRadius * settle
                    KeyedJunctionImage(key: strip.imageKey, variant: .strip, sha: model.runner.packSHA)
                        .frame(width: frame.width, height: frame.height)
                        .clipShape(PullSheetShape(geometry: g, originX: frame.minX, arch: arch, radius: radius))
                        .overlay(alignment: .bottom) {
                            // The sheet's grab bar, fading as the edge straightens.
                            Capsule().fill(.white.opacity(0.9)).frame(width: 40, height: 5)
                                .offset(y: -16 - (g.sheetBottom - g.sheetEdge(x: g.center.x, flatten: 0)) * arch)
                                .opacity(arch)
                        }
                        .shadow(color: .black.opacity(0.25 * (1 - settle)), radius: 8, y: 4)
                        .position(x: frame.midX, y: frame.midY)
                } else if i == 0, ringFirst {
                    // The ring becomes the first strip (T3).
                    let frame = lerp(model.ringFrame, target, Double(s))
                    ZStack {
                        KeyedJunctionImage(key: strip.imageKey, variant: .bubble, sha: model.runner.packSHA).opacity(1 - s)
                        KeyedJunctionImage(key: strip.imageKey, variant: .strip, sha: model.runner.packSHA).opacity(s)
                    }
                    .frame(width: max(frame.width, 1), height: max(frame.height, 1))
                    .clipShape(RoundedRectangle(cornerRadius: model.ringFrame.width / 2 + (NextTurnsLayout.cornerRadius - model.ringFrame.width / 2) * s))
                    .position(x: frame.midX, y: frame.midY)
                } else {
                    // Above the preview: stacked on it, sliding down from the top edge as it settles.
                    // Below it (the next turns inside the ring): rising from the bottom edge.
                    let dy: CGFloat = {
                        guard let k, let frame = previewFrame else { return -(1 - smoothstep(0, 1, s)) * target.maxY }
                        return i > k ? frame.minY - targets[k].minY : (1 - settle) * (full.height - target.minY)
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

/// The preview's outline during the pull: the sheet's shape at first, its lower edge arched up
/// around the ring, straightening as `arch` goes to 0, with corners rounding to a strip's.
/// In the frame's own coordinates; `originX` is where the frame starts on screen.
nonisolated struct PullSheetShape: Shape {
    let geometry: CompassGeometry
    let originX: CGFloat
    let arch: CGFloat
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let r = min(radius, rect.width / 2, rect.height / 2)
        // How far the edge rises at screen x: none at the sides, most in the middle.
        func rise(_ x: CGFloat) -> CGFloat {
            (geometry.sheetBottom - geometry.sheetEdge(x: originX + x, flatten: 0)) * arch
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

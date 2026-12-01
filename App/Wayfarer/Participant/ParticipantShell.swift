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
        let ringFirst = model.nav.map { CompassPlan.nextIsInsideRing(leg: model.leg, state: $0, settings: model.settings) } ?? false
        ZStack {
            ForEach(Array(zip(strips, targets).enumerated()), id: \.offset) { i, pair in
                let (strip, target) = pair
                let source = sourceFrame(strip: strip, index: i, target: target, ringFirst: ringFirst)
                let frame = lerp(source.rect, target, s)
                let radius = source.radius + (NextTurnsLayout.cornerRadius - source.radius) * s
                ZStack {
                    // From the overview's bent picture (or the plain bubble from compass mode), straightening as it grows.
                    if other == .overview, let look = model.bubbleLooks[strip.id] {
                        BubblePicture(look: look, sha: model.runner.packSHA, straighten: CGFloat(s)).opacity(1 - s)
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

import ParticipantPlan
import SitePack
import SwiftUI

/// Where the strips sit, bottom to top with the next turn at the bottom (V2.1), in full-screen
/// coordinates. The bubble and ring morphs (T2, T3) end exactly here.
enum NextTurnsLayout {
    static let margin: CGFloat = 10
    static let gap: CGFloat = 10
    static let cornerRadius: CGFloat = 24

    static func frames(count: Int, size: CGSize, safe: EdgeInsets) -> [CGRect] {
        guard count > 0 else { return [] }
        let top = safe.top + 4, bottom = size.height - safe.bottom - margin
        // Never taller than a third of the screen, so one or two left don't become giant.
        let slots = CGFloat(max(count, 3))
        let height = (bottom - top - gap * (slots - 1)) / slots
        return (0 ..< count).map { i in
            CGRect(x: margin, y: bottom - CGFloat(i + 1) * height - CGFloat(i) * gap, width: size.width - 2 * margin, height: height)
        }
    }
}

/// One strip (V2.2): the junction from above as the walker will approach it, with its minutes.
/// The last can be the destination's, with its flag.
struct StripView: View {
    let strip: NextTurnsPlan.Strip
    let sha: String
    /// The top strip's pill sits below the back button (canvas screen 2).
    var underBackButton = false

    var body: some View {
        // The image fills the strip and is clipped to it, not the other way round.
        Color.clear
            .overlay { KeyedJunctionImage(key: strip.imageKey, variant: .strip, sha: sha) }
            .clipShape(RoundedRectangle(cornerRadius: NextTurnsLayout.cornerRadius))
            .overlay(alignment: .topLeading) {
                MinutesPill(minutes: strip.minutes, turn: strip.turn, destination: strip.destination)
                    .padding(.leading, 14).padding(.top, underBackButton ? 74 : 14)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(strip.accessibilityLabel)
            .accessibilityIdentifier("strip.\(strip.id)")
    }
}

/// The next turns (spec §4.2, canvas screen 2). Back or a swipe up returns to the view that opened it.
struct NextTurnsView: View {
    let model: ParticipantModel

    var body: some View {
        GeometryReader { geo in
            let full = CGSize(width: geo.size.width + geo.safeAreaInsets.leading + geo.safeAreaInsets.trailing,
                              height: geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom)
            let strips = model.nav.map { NextTurnsPlan.strips(leg: model.leg, state: $0, settings: model.settings) } ?? []
            let frames = NextTurnsLayout.frames(count: strips.count, size: full, safe: geo.safeAreaInsets)
            ZStack(alignment: .topLeading) {
                Color(.systemGroupedBackground)
                ForEach(Array(zip(strips, frames).enumerated()), id: \.element.0.id) { i, pair in
                    let (strip, frame) = pair
                    StripView(strip: strip, sha: model.runner.packSHA, underBackButton: i == strips.count - 1)
                        .frame(width: frame.width, height: frame.height)
                        .position(x: frame.midX, y: frame.midY)
                }
                if strips.isEmpty {
                    Label("No more turns", systemImage: "flag.checkered").font(.title2.bold())
                        .position(x: full.width / 2, y: full.height / 2)
                }
            }
            .ignoresSafeArea()
            .overlay(alignment: .topLeading) {
                RoundButton(systemImage: "chevron.left", label: "Back", id: "back-btn") {
                    model.tap("back-btn")
                    model.begin(to: model.nextTurnsOrigin, via: .back)
                }
                .padding(.leading, 22).padding(.top, 14)
            }
            // The swipe up is handled by ParticipantShell, which stays put while the view changes.
        }
    }
}

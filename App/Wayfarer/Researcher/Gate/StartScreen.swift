import SwiftUI

/// The first screen. Participants see only this until the researcher starts a leg.
/// A 3 s long-press on the logo opens the passcode (spec §8).
struct StartScreen: View {
    @Environment(AppModel.self) private var model
    @State private var showPasscode = false

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            WayfarerLogo()
                .frame(width: 132, height: 132)
                .contentShape(Circle())
                .onLongPressGesture(minimumDuration: 3) {
                    showPasscode = true
                }
                .accessibilityElement()
                .accessibilityLabel("Wayfarer")
                .accessibilityAddTraits(.isImage)
                .accessibilityIdentifier("start.logo")
            Text("Wayfarer")
                .font(.largeTitle.weight(.semibold))
                .accessibilityHidden(true)
            Spacer()
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
        .fullScreenCover(isPresented: $showPasscode) {
            PasscodeView(mode: model.passcodes.isSet ? .verify : .set) { unlocked in
                showPasscode = false
                if unlocked { model.unlockResearcher() }
            }
        }
    }
}

/// The logo: a route that forks, one branch solid and one dashed, as the overview draws the
/// route and an alternative.
struct WayfarerLogo: View {
    var body: some View {
        Canvas { context, size in
            let s = min(size.width, size.height)
            let rect = CGRect(x: (size.width - s) / 2, y: (size.height - s) / 2, width: s, height: s)
            context.fill(Path(ellipseIn: rect), with: .color(.accentColor))

            let fork = CGPoint(x: rect.midX, y: rect.midY + s * 0.06)
            var stem = Path()
            stem.move(to: CGPoint(x: rect.midX, y: rect.maxY - s * 0.24))
            stem.addLine(to: fork)
            stem.addQuadCurve(to: CGPoint(x: rect.midX + s * 0.17, y: rect.minY + s * 0.22),
                              control: CGPoint(x: rect.midX + s * 0.01, y: rect.midY - s * 0.16))
            context.stroke(stem, with: .color(.white), style: StrokeStyle(lineWidth: s * 0.075, lineCap: .round, lineJoin: .round))

            var alternative = Path()
            alternative.move(to: fork)
            alternative.addQuadCurve(to: CGPoint(x: rect.midX - s * 0.2, y: rect.minY + s * 0.27),
                                     control: CGPoint(x: rect.midX - s * 0.01, y: rect.midY - s * 0.16))
            context.stroke(alternative, with: .color(.white.opacity(0.85)),
                           style: StrokeStyle(lineWidth: s * 0.05, lineCap: .round, dash: [s * 0.055, s * 0.05]))

            let dot = CGRect(x: rect.midX - s * 0.065, y: rect.maxY - s * 0.3, width: s * 0.13, height: s * 0.13)
            context.fill(Path(ellipseIn: dot), with: .color(.white))
        }
    }
}

#Preview {
    StartScreen().environment(AppModel())
}

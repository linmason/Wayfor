import ParticipantPlan
import SitePack
import SwiftUI

/// Shared look for the participant views (design canvas, screens 1–3).
enum Palette {
    static let route = Color(red: 0.17, green: 0.44, blue: 0.90)
    static let alternative = Color(red: 0.56, green: 0.77, blue: 1.0)
    static let navy = Color(red: 0.11, green: 0.17, blue: 0.42)
    static let park = Color(red: 0.62, green: 0.82, blue: 0.55)
    static let water = Color(red: 0.55, green: 0.74, blue: 0.92)
    static let busy = Color(red: 0.96, green: 0.80, blue: 0.62)
    static let destination = Color(red: 0.89, green: 0.24, blue: 0.21)
    static let place = Color(red: 0.93, green: 0.56, blue: 0.16)

    static func area(_ kind: AreaSet.Kind) -> Color {
        switch kind {
        case .park: park
        case .water: water
        case .busy: busy
        }
    }

    static func areaText(_ kind: AreaSet.Kind) -> Color {
        switch kind {
        case .park: Color(red: 0.20, green: 0.42, blue: 0.16)
        case .water: Color(red: 0.13, green: 0.32, blue: 0.60)
        case .busy: Color(red: 0.55, green: 0.33, blue: 0.08)
        }
    }
}

func turnSymbol(_ turn: Turn) -> String {
    switch turn {
    case .left: "arrow.turn.up.left"
    case .right: "arrow.turn.up.right"
    case .straight: "arrow.up"
    }
}

/// The white pill with minutes, as on every bubble and strip (V1.3, V2.2).
struct MinutesPill: View {
    /// The pill's size for a text, with or without its leading symbol: the same font and padding
    /// as `body`, measured before it is drawn so it can be placed (`PillPlacement`).
    static func size(text: String, icon: Bool) -> (width: Double, height: Double) {
        let base = UIFont.preferredFont(forTextStyle: .subheadline)
        let font = UIFont.monospacedDigitSystemFont(ofSize: base.pointSize, weight: .semibold)
        let textWidth = (text as NSString).size(withAttributes: [.font: font]).width
        let iconWidth = icon ? font.pointSize * 1.25 + 6 : 0
        return (Double(ceil(textWidth + iconWidth + 24 + 2)), Double(ceil(font.lineHeight + 10)))
    }

    var minutes: Int?
    var extra: Int? = nil
    var turn: Turn? = nil
    var destination = false

    var body: some View {
        HStack(spacing: 6) {
            if destination {
                Image(systemName: "smallcircle.filled.circle.fill").foregroundStyle(Palette.destination)
            } else if let turn {
                Image(systemName: turnSymbol(turn)).foregroundStyle(Palette.route)
            }
            if let extra {
                Text("+\(extra) min")
            } else if let minutes {
                Text("\(minutes) min")
            }
        }
        .font(.subheadline.weight(.semibold))
        .monospacedDigit()
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(Capsule().fill(.white).shadow(color: .black.opacity(0.15), radius: 3, y: 1))
        .foregroundStyle(.black)
        .accessibilityHidden(true)
    }
}

/// A round button in the right column, or the back button.
struct RoundButton: View {
    let systemImage: String
    var active = false
    let label: String
    let id: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.title3.weight(.semibold))
                .frame(width: 48, height: 48)
                .foregroundStyle(active ? .white : Palette.route)
                .background(Circle().fill(active ? Palette.route : .white).shadow(color: .black.opacity(0.18), radius: 4, y: 2))
        }
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }
}

/// A junction image by key, or a solid colour while it isn't rendered.
struct KeyedJunctionImage: View {
    @Environment(StudyModel.self) private var study
    let key: String?
    let variant: ImageVariant
    let sha: String

    var body: some View {
        if let key, let image = study.images.image(key: key, variant: variant, sha: sha) {
            Image(uiImage: image).resizable().scaledToFill()
        } else {
            // Turns beyond the next four are solid-colour bubbles (V1.3).
            Rectangle().fill(Palette.alternative)
        }
    }
}

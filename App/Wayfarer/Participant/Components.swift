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

/// The destination's mark wherever it appears: a red disc with a white centre, a shape of its own
/// as well as the colour (V0.2), as compass mode's ring has always shown it (Mason, 9 Dec).
struct DestinationDot: View {
    let size: CGFloat

    var body: some View {
        Circle().fill(Palette.destination)
            .overlay(Circle().fill(.white).frame(width: size * 0.375, height: size * 0.375))
            .frame(width: size, height: size)
    }
}

/// The white pill with a turn arrow (or the destination's dot) and minutes, or an alternative's
/// extra minutes: on the overview's next turn and alternatives, each strip and the compass
/// preview (V1.3, V2.2, V3.5).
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
    /// The destination's pill: its dot in place of the turn arrow.
    var destination = false
    @ScaledMetric(relativeTo: .subheadline) private var dot: CGFloat = 15

    var body: some View {
        HStack(spacing: 6) {
            if destination {
                DestinationDot(size: dot)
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

/// Compass mode's preview picture, placed by its junction: the sheet picture, which carries the
/// strip on downwards at the same scale (`JunctionImageStore.sheetJunction`), with the strip
/// fading in over it at the end of the pull. Before a pack has sheet pictures, the strip stands
/// in alone. Positions are in this view's own space.
struct PreviewPicture: View {
    @Environment(StudyModel.self) private var study
    let key: String?
    let sha: String
    /// Where the junction goes, and points per picture pixel (the strip's and the sheet's are equal).
    let junction: CGPoint
    let scale: CGFloat
    /// How far the strip has faded in over the sheet picture.
    var strip: CGFloat = 0

    var body: some View {
        let sheetImage = key.flatMap { study.images.image(key: $0, variant: .sheet, sha: sha) }
        let stripImage = key.flatMap { study.images.image(key: $0, variant: .strip, sha: sha) }
        ZStack {
            if sheetImage == nil, stripImage == nil {
                Rectangle().fill(Palette.alternative)
            }
            if let sheetImage {
                placed(sheetImage, junctionAt: JunctionImageStore.sheetJunction)
            }
            if let stripImage, sheetImage == nil || strip > 0 {
                placed(stripImage, junctionAt: CGPoint(x: 0.5, y: 0.5)).opacity(sheetImage == nil ? 1 : strip)
            }
        }
    }

    private func placed(_ image: UIImage, junctionAt share: CGPoint) -> some View {
        let w = image.size.width * scale, h = image.size.height * scale
        return Image(uiImage: image).resizable()
            .frame(width: w, height: h)
            .position(x: junction.x + (0.5 - share.x) * w, y: junction.y + (0.5 - share.y) * h)
    }
}

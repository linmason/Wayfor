import ActivityKit
import ImageIO
import SwiftUI
import UIKit
import WidgetKit

@main
struct WayfarerWidgetsBundle: WidgetBundle {
    var body: some Widget {
        WayfarerLiveActivity()
    }
}

/// The lock-screen Live Activity (spec §4.4). This is the week-1 spike layout; Phase 5 builds the
/// canvas design. Left: minutes to the next turn and progress since the last one. Right: the next
/// junction image. The Dynamic Island shows only minutes and the turn glyph.
struct WayfarerLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WayfarerActivityAttributes.self) { context in
            LockScreenView(state: context.state)
                .activityBackgroundTint(Color(.systemBackground).opacity(0.85))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: context.state.glyph)
                        .font(.title2)
                        .accessibilityLabel(TurnGlyph.label(context.state.glyph))
                }
                DynamicIslandExpandedRegion(.trailing) {
                    MinutesText(minutes: context.state.minToTurn, arrived: context.state.arrived)
                }
            } compactLeading: {
                Image(systemName: context.state.glyph)
                    .accessibilityLabel(TurnGlyph.label(context.state.glyph))
            } compactTrailing: {
                MinutesText(minutes: context.state.minToTurn, arrived: context.state.arrived, compact: true)
            } minimal: {
                MinutesText(minutes: context.state.minToTurn, arrived: context.state.arrived, compact: true)
            }
        }
    }
}

private struct LockScreenView: View {
    let state: WayfarerActivityAttributes.ContentState

    var body: some View {
        let image = JunctionImage.load(state.imageName)
        // Spike #2: record that this update was rendered, and whether its image loaded.
        let _ = LiveActivityProbe.record(.init(seq: state.seq, renderedAt: Date(), image: state.imageName,
                                               imageLoaded: image != nil, imagePixels: JunctionImage.pixels(state.imageName)))
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                if state.arrived {
                    Text("Arrived").font(.title.weight(.semibold))
                } else {
                    HStack(spacing: 6) {
                        Image(systemName: state.glyph).font(.title2)
                            .accessibilityLabel(TurnGlyph.label(state.glyph))
                        MinutesText(minutes: state.minToTurn, arrived: false)
                    }
                    ProgressView(value: state.progress)
                        .tint(.blue)
                        .accessibilityLabel("Progress to the next turn")
                    Text("\(state.minLeft) min left · \(state.arrival, style: .time)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            ZStack(alignment: .bottomTrailing) {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 96, height: 96)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .accessibilityLabel("Next junction from above")
                } else {
                    RoundedRectangle(cornerRadius: 14)
                        .fill(Color.secondary.opacity(0.25))
                        .frame(width: 96, height: 96)
                        .overlay(Text("No image").font(.caption2))
                }
                if let extra = state.altExtraMin {
                    Text("+\(extra) min")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(Color(red: 0.1, green: 0.2, blue: 0.45)))
                        .foregroundStyle(.white)
                        .padding(4)
                        .accessibilityLabel("Alternative, \(extra) extra minutes")
                }
            }
        }
        .padding(14)
    }
}

private struct MinutesText: View {
    let minutes: Int
    let arrived: Bool
    var compact = false

    var body: some View {
        Group {
            if arrived {
                Text(compact ? "✓" : "Arrived")
            } else {
                Text(compact ? "\(minutes)′" : "\(minutes) min")
            }
        }
        .font(compact ? .caption.weight(.semibold) : .title2.weight(.semibold))
        .monospacedDigit()
        .accessibilityLabel(arrived ? "Arrived" : "\(minutes) minutes to the next turn")
    }
}

enum TurnGlyph {
    static func label(_ glyph: String) -> String {
        if glyph.contains("left") { return "Turn left" }
        if glyph.contains("right") { return "Turn right" }
        return "Straight on"
    }
}

/// Loads a junction image from the App Group container.
enum JunctionImage {
    static func url(_ relativePath: String?) -> URL? {
        guard let relativePath, let root = AppGroup.containerURL else { return nil }
        return root.appending(path: relativePath)
    }

    static func load(_ relativePath: String?) -> UIImage? {
        guard let url = url(relativePath) else { return nil }
        return UIImage(contentsOfFile: url.path)
    }

    /// The image's width in pixels, read from the file even if it can't be displayed.
    static func pixels(_ relativePath: String?) -> Int? {
        guard let url = url(relativePath), let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return nil }
        return properties[kCGImagePropertyPixelWidth] as? Int
    }
}

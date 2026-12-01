import SwiftUI
import WidgetKit

private let levelConnectURL = URL(string: "obdlevel://connect")!

/// A watch-face complication that is intentionally a launcher, not a live
/// gauge. Widget extensions must not open the BLE adapter in the background;
/// tapping opens the app, which then connects in the foreground.
struct LevelComplication: Widget {
    private let kind = "LevelComplication"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: LevelProvider()) { _ in
            LevelComplicationView()
        }
        .configurationDisplayName("Level")
        .description("Öppnar Level och ansluter till bilen.")
        .supportedFamilies([
            .accessoryCircular,
            .accessoryCorner,
            .accessoryRectangular,
            .accessoryInline
        ])
    }
}

struct LevelEntry: TimelineEntry {
    let date: Date
}

struct LevelProvider: TimelineProvider {
    func placeholder(in context: Context) -> LevelEntry {
        LevelEntry(date: Date())
    }

    func getSnapshot(in context: Context, completion: @escaping (LevelEntry) -> Void) {
        completion(LevelEntry(date: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LevelEntry>) -> Void) {
        completion(Timeline(entries: [LevelEntry(date: Date())], policy: .never))
    }
}

struct LevelComplicationView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        content
            .widgetURL(levelConnectURL)
            .containerBackground(for: .widget) {
                if family == .accessoryCircular || family == .accessoryCorner {
                    AccessoryWidgetBackground()
                } else {
                    Color.clear
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .accessoryCircular:
            VStack(spacing: 0) {
                Image(systemName: "car.fill")
                    .font(.system(size: 15, weight: .semibold))
                Text("LEVEL")
                    .font(.system(size: 7, weight: .bold))
                    .tracking(0.4)
            }

        case .accessoryCorner:
            Image(systemName: "car.fill")
                .font(.system(size: 16, weight: .semibold))
                .widgetLabel {
                    Text("Level")
                }

        case .accessoryRectangular:
            HStack(spacing: 6) {
                Image(systemName: "car.fill")
                    .font(.system(size: 18, weight: .semibold))

                VStack(alignment: .leading, spacing: 1) {
                    Text("Level")
                        .font(.headline)
                    Text("Öppna och anslut")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

        case .accessoryInline:
            Label("Level – anslut", systemImage: "car.fill")

        default:
            Label("Level", systemImage: "car.fill")
        }
    }
}

@main
struct OBDLevelWatchWidgets: WidgetBundle {
    var body: some Widget {
        LevelComplication()
    }
}

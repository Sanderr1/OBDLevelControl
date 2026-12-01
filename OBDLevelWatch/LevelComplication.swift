import ClockKit
import Foundation
import SwiftUI

/// ClockKit launcher complication that lives inside the watch app itself.
///
/// It deliberately shows no live height: a complication must never open the BLE
/// adapter in the background. Tapping launches the app, which connects in the
/// foreground and reads the car.
final class LevelComplicationDataSource: NSObject, CLKComplicationDataSource {
    private let identifier = "Level"
    private let connectActivity = "com.dot.obdlevel.connect"

    func getComplicationDescriptors(handler: @escaping ([CLKComplicationDescriptor]) -> Void) {
        let activity = NSUserActivity(activityType: connectActivity)
        activity.title = "Anslut Level"

        let descriptor = CLKComplicationDescriptor(
            identifier: identifier,
            displayName: "Level",
            supportedFamilies: [
                .graphicCircular,
                .graphicCorner,
                .graphicRectangular,
                .graphicExtraLarge
            ],
            userActivity: activity
        )
        handler([descriptor])
    }

    func getCurrentTimelineEntry(for complication: CLKComplication,
                                 withHandler handler: @escaping (CLKComplicationTimelineEntry?) -> Void) {
        guard let template = template(for: complication.family) else {
            handler(nil)
            return
        }
        handler(CLKComplicationTimelineEntry(date: Date(),
                                             complicationTemplate: template))
    }

    func getTimelineEndDate(for complication: CLKComplication,
                            withHandler handler: @escaping (Date?) -> Void) {
        // The face is a launcher, not a live gauge, so there is nothing to
        // extend into the future.
        handler(nil)
    }

    func getLocalizableSampleTemplate(for complication: CLKComplication,
                                      withHandler handler: @escaping (CLKComplicationTemplate?) -> Void) {
        handler(template(for: complication.family))
    }

    private func template(for family: CLKComplicationFamily) -> CLKComplicationTemplate? {
        switch family {
        case .graphicCircular:
            return CLKComplicationTemplateGraphicCircularView(
                LevelCircularComplicationView(compact: true)
            )
        case .graphicCorner:
            return CLKComplicationTemplateGraphicCornerCircularView(
                LevelCircularComplicationView(compact: true)
            )
        case .graphicRectangular:
            return CLKComplicationTemplateGraphicRectangularFullView(
                LevelRectangularComplicationView()
            )
        case .graphicExtraLarge:
            return CLKComplicationTemplateGraphicExtraLargeCircularView(
                LevelCircularComplicationView(compact: false)
            )
        default:
            return nil
        }
    }
}

// MARK: - Views

private struct LevelCircularComplicationView: View {
    let compact: Bool

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.black.opacity(0.88))

            VStack(spacing: compact ? 0 : 3) {
                Image(systemName: "arrow.up.and.down")
                    .font(.system(size: compact ? 15 : 42, weight: .bold))
                Text("NIVÅ")
                    .font(.system(size: compact ? 7 : 16, weight: .heavy))
                    .tracking(compact ? 0.5 : 1.2)
            }
            .complicationForeground()
        }
    }
}

private struct LevelRectangularComplicationView: View {
    var body: some View {
        HStack(spacing: 9) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.white.opacity(0.14))
                    .frame(width: 34, height: 34)
                Image(systemName: "arrow.up.and.down")
                    .font(.system(size: 17, weight: .bold))
                    .complicationForeground()
            }

            VStack(alignment: .leading, spacing: 1) {
                Text("Level")
                    .font(.system(size: 15, weight: .bold))
                Text("Öppna och anslut")
                    .font(.system(size: 10, weight: .medium))
                    .opacity(0.78)
            }

            Spacer(minLength: 0)

            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .bold))
                .opacity(0.6)
        }
        .padding(.horizontal, 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Color.black.opacity(0.88))
    }
}

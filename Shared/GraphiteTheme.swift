import Foundation
import SwiftUI

#if canImport(UIKit)
import UIKit
#endif

/// Graphite is the single source of truth for the phone and watch appearance.
/// Every colour, radius and spacing value used by the redesigned screens lives
/// here so the two apps cannot drift apart.
enum Graphite {
    // MARK: - Palette (dark values are the Graphite specification)

    static let background = adaptive(dark: 0x090A0C, light: 0xF3F4F6)
    static let card = adaptive(dark: 0x151619, light: 0xFFFFFF)
    static let border = adaptive(dark: 0x282A30, light: 0xD9DCE2)
    static let textPrimary = adaptive(dark: 0xF7F7FA, light: 0x101114)
    static let textSecondary = adaptive(dark: 0x92959F, light: 0x5B5F68)
    static let accent = adaptive(dark: 0xB7C6D9, light: 0x3F5C7A)
    static let button = adaptive(dark: 0x202226, light: 0xE8EAEE)
    static let connected = adaptive(dark: 0x7CCAA3, light: 0x2F7D57)
    static let warning = adaptive(dark: 0xF0A5A5, light: 0xB23A3A)
    static let destructiveBackground = adaptive(dark: 0x272225, light: 0xF8E9EC)
    static let surfaceAlt = adaptive(dark: 0x101114, light: 0xEFF1F4)
    static let mutedFill = adaptive(dark: 0x1A1C20, light: 0xF5F6F8)

    // MARK: - Metrics

    static let cardRadius: CGFloat = 15
    static let controlRadius: CGFloat = 12
    static let tileRadius: CGFloat = 15
    static let gutter: CGFloat = 12
    static let tight: CGFloat = 8
    static let sectionGap: CGFloat = 18
    static let cardInset: CGFloat = 14

    // MARK: - Helpers

    static func adaptive(dark: UInt32, light: UInt32) -> Color {
        #if canImport(UIKit)
        return Color(uiColor: UIColor { traits in
            uiColor(traits.userInterfaceStyle == .light ? light : dark)
        })
        #else
        return Color(graphiteHex: dark)
        #endif
    }

    #if canImport(UIKit)
    private static func uiColor(_ hex: UInt32) -> UIColor {
        UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255.0,
                green: CGFloat((hex >> 8) & 0xFF) / 255.0,
                blue: CGFloat(hex & 0xFF) / 255.0,
                alpha: 1)
    }
    #endif
}

extension Color {
    init(graphiteHex hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255.0,
                  green: Double((hex >> 8) & 0xFF) / 255.0,
                  blue: Double(hex & 0xFF) / 255.0,
                  opacity: 1.0)
    }
}

// MARK: - Reusable surfaces

struct GraphiteCard<Content: View>: View {
    private let padding: CGFloat?
    private let content: Content

    init(padding: CGFloat? = nil, @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.content = content()
    }

    var body: some View {
        Group {
            if let padding {
                content.padding(padding)
            } else {
                content
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Graphite.card)
        .clipShape(RoundedRectangle(cornerRadius: Graphite.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Graphite.cardRadius, style: .continuous)
                .strokeBorder(Graphite.border, lineWidth: 1)
        )
    }
}

struct GraphiteSectionHeader: View {
    let title: String
    var trailing: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Graphite.textPrimary)
            Spacer(minLength: 8)
            if let trailing {
                Text(trailing)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Graphite.textSecondary)
                    .lineLimit(1)
            }
        }
    }
}

struct GraphiteDivider: View {
    var body: some View {
        Rectangle()
            .fill(Graphite.border)
            .frame(height: 1)
    }
}

// MARK: - Controls

struct GraphitePrimaryButton: View {
    let title: String
    let subtitle: String
    let icon: String
    var destructive: Bool = false
    var running: Bool = false
    var enabled: Bool = true
    let action: () -> Void

    private var fill: Color {
        guard enabled else { return Graphite.surfaceAlt }
        return destructive ? Graphite.destructiveBackground : Graphite.button
    }

    private var ink: Color {
        guard enabled else { return Graphite.textSecondary }
        return destructive ? Graphite.warning : Graphite.textPrimary
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 9) {
                Image(systemName: icon)
                    .font(.system(size: 21, weight: .light))
                VStack(spacing: 2) {
                    Text(title)
                        .font(.system(size: 17, weight: .semibold))
                    Text(subtitle)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(enabled ? Graphite.textSecondary : Graphite.textSecondary.opacity(0.7))
                }
            }
            .frame(maxWidth: .infinity, minHeight: 88)
            .foregroundStyle(ink)
            .background(fill)
            .clipShape(RoundedRectangle(cornerRadius: Graphite.controlRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Graphite.controlRadius, style: .continuous)
                    .strokeBorder(running ? Graphite.accent : Graphite.border, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel("\(title), \(subtitle)")
    }
}

struct GraphiteActionButton: View {
    let title: String
    var running: Bool = false
    var enabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.72)
                .frame(maxWidth: .infinity, minHeight: 42)
                .foregroundStyle(enabled ? Graphite.textPrimary : Graphite.textSecondary)
                .background(enabled ? Graphite.button : Graphite.surfaceAlt)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(running ? Graphite.accent : Graphite.border, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(title)
    }
}

// MARK: - Data display

struct GraphiteWheelTile: View {
    let title: String
    let value: String
    var unit: String = "mm"
    var stale: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(stale ? Graphite.warning : Graphite.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if stale {
                    Text("GAMMAL")
                        .font(.system(size: 8, weight: .semibold))
                        .tracking(0.4)
                        .foregroundStyle(Graphite.warning)
                }
                Spacer(minLength: 0)
            }

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.system(size: 36, weight: .semibold).monospacedDigit())
                    .foregroundStyle(stale ? Graphite.warning : Graphite.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                Text(unit)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Graphite.textSecondary)
            }
        }
        .padding(.horizontal, Graphite.cardInset)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity, minHeight: 102, alignment: .leading)
        .background(Graphite.card)
        .clipShape(RoundedRectangle(cornerRadius: Graphite.tileRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Graphite.tileRadius, style: .continuous)
                .strokeBorder(stale ? Graphite.warning.opacity(0.45) : Graphite.border,
                              lineWidth: 1)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue("\(value) \(unit)\(stale ? ", gammalt värde" : "")")
    }
}

struct GraphiteStatusDot: View {
    let color: Color
    var size: CGFloat = 7

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
    }
}

/// Live vent clock. The view only formats a start date; the timing itself is
/// measured by the screen that owns the routine observation.
struct GraphiteVentClock: View {
    let startedAt: Date
    let name: String

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            Text("\(name) · \(GraphiteClock.text(context.date.timeIntervalSince(startedAt)))")
                .font(.system(size: 12, weight: .medium).monospacedDigit())
                .foregroundStyle(Graphite.textPrimary)
        }
    }
}

enum GraphiteClock {
    static func text(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

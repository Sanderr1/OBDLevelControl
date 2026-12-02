import SwiftUI

/// The watch keeps its own appearance toggle, but every value comes from the
/// shared Graphite palette. watchOS has no dynamic UIColor initializer, so the
/// light/dark pair is resolved here from Graphite's raw values.
enum WatchAppearance: String, CaseIterable, Identifiable {
    case dark
    case light

    var id: String { rawValue }
    var title: String { self == .dark ? "Mörk" : "Ljus" }
}

struct WatchPalette {
    let isDark: Bool

    private func color(_ dark: UInt32, _ light: UInt32) -> Color {
        Color(graphiteHex: isDark ? dark : light)
    }

    var background: Color { color(Graphite.backgroundDark, Graphite.backgroundLight) }
    var card: Color { color(Graphite.cardDark, Graphite.cardLight) }
    var cardPressed: Color { color(Graphite.buttonDark, Graphite.buttonLight) }
    var button: Color { color(Graphite.buttonDark, Graphite.buttonLight) }
    var destructiveBackground: Color {
        color(Graphite.destructiveBackgroundDark, Graphite.destructiveBackgroundLight)
    }
    var separator: Color { color(Graphite.borderDark, Graphite.borderLight) }
    var text: Color { color(Graphite.textPrimaryDark, Graphite.textPrimaryLight) }
    var secondary: Color { color(Graphite.textSecondaryDark, Graphite.textSecondaryLight) }
    var tertiary: Color { secondary.opacity(0.62) }
    var blue: Color { color(Graphite.accentDark, Graphite.accentLight) }
    var green: Color { color(Graphite.connectedDark, Graphite.connectedLight) }
    var orange: Color { color(Graphite.warningDark, Graphite.warningLight) }
    var red: Color { orange }
    var yellow: Color { orange }

    static func make(_ appearance: WatchAppearance) -> WatchPalette {
        WatchPalette(isDark: appearance == .dark)
    }
}

extension Color {
    init(watchHex hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255.0,
                  green: Double((hex >> 8) & 0xFF) / 255.0,
                  blue: Double(hex & 0xFF) / 255.0,
                  opacity: 1.0)
    }
}

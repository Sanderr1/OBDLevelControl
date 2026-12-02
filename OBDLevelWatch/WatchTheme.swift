import SwiftUI

/// The watch keeps its own appearance toggle, but every value is resolved from
/// the shared Graphite palette so the phone and watch stay visually identical.
enum WatchAppearance: String, CaseIterable, Identifiable {
    case dark
    case light

    var id: String { rawValue }
    var title: String { self == .dark ? "Mörk" : "Ljus" }
}

struct WatchPalette {
    let isDark: Bool

    var background: Color { Graphite.background }
    var card: Color { Graphite.card }
    var cardPressed: Color { Graphite.button }
    var separator: Color { Graphite.border }
    var text: Color { Graphite.textPrimary }
    var secondary: Color { Graphite.textSecondary }
    var tertiary: Color { Graphite.textSecondary.opacity(0.62) }
    var blue: Color { Graphite.accent }
    var green: Color { Graphite.connected }
    var orange: Color { Graphite.warning }
    var red: Color { Graphite.warning }
    var yellow: Color { Graphite.warning }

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

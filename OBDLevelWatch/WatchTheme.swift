import SwiftUI

/// iOS-style appearance for the watch. It deliberately uses the same design
/// language as the phone app (SF Pro, flat surfaces, system colours) instead of
/// the earlier glass/neon look.
enum WatchAppearance: String, CaseIterable, Identifiable {
    case dark
    case light

    var id: String { rawValue }
    var title: String { self == .dark ? "Mörk" : "Ljus" }
}

struct WatchPalette {
    let isDark: Bool
    let background: Color
    let card: Color
    let cardPressed: Color
    let separator: Color
    let text: Color
    let secondary: Color
    let tertiary: Color
    let blue: Color
    let green: Color
    let orange: Color
    let red: Color
    let yellow: Color

    static func make(_ appearance: WatchAppearance) -> WatchPalette {
        appearance == .light ? .light : .dark
    }

    static let dark = WatchPalette(
        isDark: true,
        background: Color(watchHex: 0x000000),
        card: Color(watchHex: 0x1C1C1E),
        cardPressed: Color(watchHex: 0x2C2C2E),
        separator: Color(watchHex: 0x38383A),
        text: Color(watchHex: 0xFFFFFF),
        secondary: Color(watchHex: 0x8E8E93),
        tertiary: Color(watchHex: 0x636366),
        blue: Color(watchHex: 0x0A84FF),
        green: Color(watchHex: 0x30D158),
        orange: Color(watchHex: 0xFF9F0A),
        red: Color(watchHex: 0xFF453A),
        yellow: Color(watchHex: 0xFFD60A)
    )

    static let light = WatchPalette(
        isDark: false,
        background: Color(watchHex: 0xF2F2F7),
        card: Color(watchHex: 0xFFFFFF),
        cardPressed: Color(watchHex: 0xE5E5EA),
        separator: Color(watchHex: 0xC6C6C8),
        text: Color(watchHex: 0x000000),
        secondary: Color(watchHex: 0x6C6C70),
        tertiary: Color(watchHex: 0x8E8E93),
        blue: Color(watchHex: 0x007AFF),
        green: Color(watchHex: 0x248A3D),
        orange: Color(watchHex: 0xB25000),
        red: Color(watchHex: 0xD70015),
        yellow: Color(watchHex: 0x9A6A00)
    )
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

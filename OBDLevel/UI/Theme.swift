import SwiftUI
import UIKit

// MARK: - Appearance

/// Phone appearance. Graphite is dark by default; Light and System are kept
/// because the existing settings screen exposes them.
enum AppAppearance: String, CaseIterable, Identifiable {
    case dark
    case light
    case system

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dark: return "Mörk"
        case .light: return "Ljus"
        case .system: return "System"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .dark: return .dark
        case .light: return .light
        case .system: return nil
        }
    }
}

// MARK: - Palette

/// Backwards-compatible names used across the existing screens. The actual
/// values come from `Graphite` so every view shares one palette.
enum Palette {
    static let bg = Graphite.background
    static let surface = Graphite.card
    static let surfaceAlt = Graphite.surfaceAlt
    static let line = Graphite.border
    static let muted = Graphite.textSecondary
    static let ink = Graphite.textPrimary
    static let blue = Graphite.accent
    static let accent = Graphite.accent
    static let amber = Graphite.warning
    static let warning = Graphite.warning
    static let tabActive = Graphite.button
    static let button = Graphite.button
    static let buttonLine = Graphite.border
    static let buttonInk = Graphite.textPrimary
    static let switchOn = Graphite.accent
    static let green = Graphite.connected
    static let danger = Graphite.destructiveBackground
    static let dangerLine = Graphite.warning.opacity(0.45)
    static let dangerInk = Graphite.warning
}

extension Color {
    init(rgb: UInt32) {
        self.init(.sRGB,
                  red: Double((rgb >> 16) & 0xFF) / 255.0,
                  green: Double((rgb >> 8) & 0xFF) / 255.0,
                  blue: Double(rgb & 0xFF) / 255.0,
                  opacity: 1.0)
    }
}

// MARK: - Formatting

func formatValue(_ value: Double?, decimals: Int) -> String {
    guard let value else { return "–" }
    let text = String(format: "%.\(decimals)f", value)
    return text.replacingOccurrences(of: ".", with: ",")
}

// MARK: - Primitives

struct HairLine: View {
    var body: some View {
        GraphiteDivider()
    }
}

struct SectionHeading: View {
    let title: String
    var trailing: String? = nil

    var body: some View {
        GraphiteSectionHeader(title: title, trailing: trailing)
    }
}

struct Card<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 0) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Graphite.card)
            .clipShape(RoundedRectangle(cornerRadius: Graphite.cardRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Graphite.cardRadius, style: .continuous)
                    .strokeBorder(Graphite.border, lineWidth: 1)
            )
    }
}

struct ValueRow: View {
    let title: String
    var value: String = ""
    var valueColor: Color = Graphite.textPrimary

    var body: some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(Graphite.textSecondary)
            Spacer(minLength: 8)
            Text(value)
                .font(.system(size: 13, weight: .medium).monospacedDigit())
                .foregroundStyle(valueColor)
                .multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, Graphite.cardInset)
        .padding(.vertical, 12)
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}

struct SwitchRow: View {
    let title: String
    var detail: String? = nil
    var enabled: Bool = true
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(enabled ? Graphite.textPrimary : Graphite.textSecondary)
                if let detail {
                    Text(detail)
                        .font(.system(size: 11))
                        .foregroundStyle(Graphite.textSecondary)
                }
            }
            Spacer(minLength: 8)
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .tint(Graphite.accent)
                .disabled(!enabled)
                .accessibilityLabel(title)
                .accessibilityHint(detail ?? "")
        }
        .padding(.horizontal, Graphite.cardInset)
        .padding(.vertical, 10)
        .frame(minHeight: 58)
    }
}

/// Compact metric tile used by the secondary System screen. The overview uses
/// `GraphiteWheelTile` with the larger 36 pt height value.
struct WheelCard: View {
    let title: String
    let text: String
    var unit: String = ""
    var stale: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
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
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(text)
                    .font(.system(size: 28, weight: .semibold).monospacedDigit())
                    .foregroundStyle(stale ? Graphite.warning : Graphite.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if !unit.isEmpty {
                    Text(unit)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Graphite.textSecondary)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 82, alignment: .leading)
        .padding(.horizontal, Graphite.cardInset)
        .padding(.vertical, 12)
        .background(Graphite.card)
        .clipShape(RoundedRectangle(cornerRadius: Graphite.tileRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Graphite.tileRadius, style: .continuous)
                .strokeBorder(stale ? Graphite.warning.opacity(0.45) : Graphite.border,
                              lineWidth: 1)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue("\(text) \(unit)\(stale ? ", gammalt värde" : "")")
    }
}

struct ActionButton: View {
    let title: String
    var running: Bool = false
    var enabled: Bool = true
    let action: () -> Void

    var body: some View {
        GraphiteActionButton(title: title, running: running, enabled: enabled, action: action)
    }
}

/// Legacy two-line primary button kept for any screen that has not moved to
/// `GraphitePrimaryButton` yet.
struct BigActionButton: View {
    let title: String
    let subtitle: String
    var destructive: Bool = false
    var running: Bool = false
    var enabled: Bool = true
    let action: () -> Void

    var body: some View {
        GraphitePrimaryButton(title: title,
                              subtitle: subtitle,
                              icon: destructive ? "arrow.down" : "arrow.up",
                              destructive: destructive,
                              running: running,
                              enabled: enabled,
                              action: action)
    }
}

struct FieldCaption: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 9, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(Graphite.textSecondary)
    }
}

struct FieldBox<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Graphite.surfaceAlt)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Graphite.border, lineWidth: 1)
            )
    }
}

struct HexField: View {
    let label: String
    @Binding var value: UInt32
    var digits: Int = 4

    @State private var text = ""
    @State private var seeded = false

    var body: some View {
        FieldBox {
            VStack(alignment: .leading, spacing: 2) {
                FieldCaption(text: label)
                TextField("", text: $text)
                    .font(.system(size: 14, design: .monospaced))
                    .foregroundStyle(Graphite.textPrimary)
                    .textFieldStyle(.plain)
                    .keyboardType(.asciiCapable)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .onAppear {
                        if !seeded {
                            text = formatted(value)
                            seeded = true
                        }
                    }
                    .onChange(of: text) { _, newValue in
                        let clean = String(newValue.uppercased().filter { $0.isHexDigit }.prefix(digits))
                        if clean != newValue { text = clean }
                        if clean.count == digits, let parsed = UInt32(clean, radix: 16) {
                            value = parsed
                        }
                    }
                    .onChange(of: value) { _, newValue in
                        if UInt32(text, radix: 16) != newValue {
                            text = formatted(newValue)
                        }
                    }
            }
        }
    }

    private func formatted(_ v: UInt32) -> String {
        String(format: "%0\(digits)X", v)
    }
}

extension Binding {
    /// Adapts a binding to another value type, e.g. UInt16 <-> UInt32 for hex fields.
    func adapted<T>(get: @escaping (Value) -> T, set: @escaping (T) -> Value) -> Binding<T> {
        let base = self
        return Binding<T>(get: { get(base.wrappedValue) }, set: { base.wrappedValue = set($0) })
    }
}

import Foundation
import SwiftUI

/// iOS-style settings sheet. It is deliberately a plain grouped list rather
/// than a Form so the light and dark appearances stay consistent on watchOS.
struct WatchSettingsView: View {
    @EnvironmentObject private var session: WatchSession
    @EnvironmentObject private var transport: OBDelevenTransport
    @EnvironmentObject private var service: LevelControlService
    @Environment(\.dismiss) private var dismiss

    @Binding var appearance: WatchAppearance
    @Binding var remoteMode: Bool

    @AppStorage("watch.largeUI") private var largeUI = true

    @State private var confirmSaveNormal = false
    @State private var confirmClearDiagnostics = false

    private var palette: WatchPalette { .make(appearance) }

    var body: some View {
        ZStack {
            palette.background.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 8) {
                    titleBar

                    sectionTitle("Anslutning")
                    connectionCard

                    sectionTitle("Visning")
                    displayCard

                    sectionTitle("Normalhöjd")
                    normalCard

                    sectionTitle("Fjärr")
                    remoteCard

                    sectionTitle("Utseende")
                    appearanceCard

                    sectionTitle("Diagnostik")
                    diagnosticsCard

                    sectionTitle("Om")
                    aboutCard

                    Button("Stäng") {
                        dismiss()
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.secondary)
                    .padding(.top, 2)
                    .padding(.bottom, 4)
                }
                .padding(.horizontal, 3)
                .padding(.top, 2)
            }
            .scrollIndicators(.hidden)
        }
        .preferredColorScheme(appearance == .dark ? .dark : .light)
        .alert("Spara normalhöjd?", isPresented: $confirmSaveNormal) {
            Button("Spara") {
                Task { await session.saveNormalHeight() }
            }
            Button("Avbryt", role: .cancel) {}
        } message: {
            Text("Bilen måste stå på normalhöjd nu. Höjden blir målet som HÖJ strävar mot.")
        }
        .alert("Rensa diagnostiken?", isPresented: $confirmClearDiagnostics) {
            Button("Rensa", role: .destructive) {
                session.clearDiagnostics()
            }
            Button("Avbryt", role: .cancel) {}
        } message: {
            Text("Händelseloggen och varningen om föregående session tas bort.")
        }
    }

    // MARK: - Chrome

    private var titleBar: some View {
        HStack(spacing: 6) {
            Text("Inställningar")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(palette.text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            Spacer(minLength: 2)

            Button("Klar") {
                dismiss()
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(palette.blue)
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 5)
        .frame(height: 28)
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.system(size: 9, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(palette.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6)
            .padding(.top, 2)
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0) { content() }
            .background(palette.card,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(palette.separator, lineWidth: 0.5)
            }
    }

    private var divider: some View {
        Rectangle()
            .fill(palette.separator)
            .frame(height: 0.5)
            .padding(.leading, 10)
    }

    // MARK: - Connection

    private var connectionCard: some View {
        card {
            adapterRow
            divider
            toggleRow("Auto-anslut",
                      detail: "Söker adaptern när appen öppnas",
                      isOn: $session.autoConnect)
            divider
            toggleRow("Kom ihåg adapter",
                      detail: session.lastAdapterName.isEmpty
                        ? "Ingen sparad ännu"
                        : session.lastAdapterName,
                      isOn: $session.rememberAdapter)

            if service.ecuOpen {
                divider
                actionRow("Läs höjder nu",
                          icon: "arrow.clockwise",
                          enabled: !service.busy && !session.levelSwitching) {
                    session.readNow()
                }
            }
        }
    }

    private var adapterRow: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(transport.ready
                      ? palette.green
                      : (session.isConnectionAllowed ? palette.orange : palette.tertiary))
                .frame(width: 7, height: 7)

            VStack(alignment: .leading, spacing: 1) {
                Text(adapterName)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.text)
                    .lineLimit(1)
                Text(connectionDetail)
                    .font(.system(size: 9))
                    .foregroundStyle(palette.secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 2)

            Button(transport.ready ? "Koppla från" : "Anslut") {
                if transport.ready {
                    session.disconnect()
                } else {
                    session.connectNow()
                }
            }
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(transport.ready ? palette.red : palette.blue)
            .buttonStyle(.plain)
            .disabled(service.busy)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(minHeight: 46)
    }

    private var adapterName: String {
        if transport.ready, !transport.connectedName.isEmpty {
            return transport.connectedName
        }
        if !session.lastAdapterName.isEmpty {
            return session.lastAdapterName
        }
        return "OBDeleven"
    }

    private var connectionDetail: String {
        if transport.ready {
            return service.ecuOpen ? "Ansluten · modul 34" : "Ansluten · öppnar modul 34"
        }
        if session.paused {
            return "Frånkopplad"
        }
        if session.isConnectionAllowed {
            return "Söker – stäng telefonappen"
        }
        return "Auto-anslut av"
    }

    // MARK: - Display

    private var displayCard: some View {
        card {
            toggleRow("Stora rutor",
                      detail: "Större siffror, etiketter och knappar",
                      isOn: $largeUI)
            divider
            toggleRow("Uppdatera höjder",
                      detail: session.heightUpdates
                        ? "Läser de fyra hjulen var 2 s"
                        : "Av – spara batteri, läs manuellt",
                      isOn: $session.heightUpdates)
        }
    }

    // MARK: - Normal height

    private var normalCard: some View {
        card {
            VStack(alignment: .leading, spacing: 2) {
                Text("Sparad normalhöjd")
                    .font(.system(size: 9))
                    .foregroundStyle(palette.secondary)
                Text(service.normalBaselineSummary)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(palette.text)
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)

            divider
            actionRow("Spara normalhöjd",
                      icon: "square.and.arrow.down",
                      enabled: service.ecuOpen && !service.busy) {
                confirmSaveNormal = true
            }
        }
    }

    // MARK: - Remote

    private var remoteCard: some View {
        card {
            toggleRow("Öppna Kontroll först",
                      detail: "Startar på sidan med SÄNK och HÖJ",
                      isOn: $remoteMode)
            divider
            toggleRow("Haptik",
                      detail: "Klick när en rörelse är klar eller felar",
                      isOn: $session.hapticsEnabled)
        }
    }

    // MARK: - Appearance

    private var appearanceCard: some View {
        HStack(spacing: 6) {
            ForEach(WatchAppearance.allCases) { mode in
                appearanceButton(mode)
            }
        }
        .padding(6)
        .background(palette.card,
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(palette.separator, lineWidth: 0.5)
        }
    }

    private func appearanceButton(_ mode: WatchAppearance) -> some View {
        let selected = appearance == mode
        let swatch = mode == .dark ? Color(watchHex: 0x000000) : Color(watchHex: 0xFFFFFF)

        return Button {
            appearance = mode
        } label: {
            HStack(spacing: 4) {
                Circle()
                    .fill(swatch)
                    .overlay {
                        Circle().strokeBorder(palette.separator, lineWidth: 0.7)
                    }
                    .frame(width: 11, height: 11)

                Text(mode.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.text)

                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(palette.blue)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 34)
            .background(selected ? palette.blue.opacity(0.16) : palette.cardPressed.opacity(0.55),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(selected ? palette.blue : palette.separator,
                                  lineWidth: selected ? 1.1 : 0.5)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Utseende \(mode.title)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: - Diagnostics

    private var diagnosticsCard: some View {
        card {
            if session.previousSessionUnexpected {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(palette.orange)
                    Text("Förra sessionen avslutades oväntat. Om en rörelse pågick, kontrollera bilen innan du kör.")
                        .font(.system(size: 9))
                        .foregroundStyle(palette.orange)
                        .lineLimit(3)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                divider
            }

            diagnosticRow("Senaste läsning", value: lastReadText)
            divider
            diagnosticRow("Misslyckade försök", value: "\(service.readFailureStreak)")
            divider
            diagnosticRow("Nivåreglering", value: levelStateText)
            divider
            diagnosticRow("Rörelse", value: service.busy ? "pågår" : "ingen")

            divider
            VStack(alignment: .leading, spacing: 2) {
                Text("HÄNDELSER")
                    .font(.system(size: 8, weight: .semibold))
                    .tracking(0.5)
                    .foregroundStyle(palette.secondary)

                if session.diagnostics.isEmpty {
                    Text("Inga händelser sparade.")
                        .font(.system(size: 9))
                        .foregroundStyle(palette.tertiary)
                } else {
                    ForEach(Array(session.diagnostics.suffix(6).indices), id: \.self) { index in
                        Text(session.diagnostics[index])
                            .font(.system(size: 8, design: .monospaced))
                            .foregroundStyle(palette.secondary)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)

            if session.previousSessionUnexpected || !session.diagnostics.isEmpty {
                divider
                actionRow("Rensa diagnostik",
                          icon: "trash",
                          enabled: !service.busy) {
                    confirmClearDiagnostics = true
                }
            }
        }
    }

    private var lastReadText: String {
        guard let date = service.lastGoodReadAt else { return "aldrig" }
        return date.formatted(date: .omitted, time: .standard)
    }

    private var levelStateText: String {
        switch service.levelControlState {
        case .on: return "på · bekräftad"
        case .off: return "av"
        case .unknown: return "okänt – kör inte"
        }
    }

    private func diagnosticRow(_ title: String, value: String) -> some View {
        HStack(spacing: 4) {
            Text(title)
                .font(.system(size: 10))
                .foregroundStyle(palette.secondary)
            Spacer(minLength: 4)
            Text(value)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(palette.text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 10)
        .frame(minHeight: 32)
    }

    // MARK: - About

    private var aboutCard: some View {
        card {
            HStack {
                Text("Version")
                    .font(.system(size: 11))
                    .foregroundStyle(palette.secondary)
                Spacer(minLength: 4)
                Text(AppInfo.stamp)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(palette.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 38)

            if !session.lastAdapterName.isEmpty {
                divider
                HStack {
                    Text("Senast")
                        .font(.system(size: 11))
                        .foregroundStyle(palette.secondary)
                    Spacer(minLength: 4)
                    Text(session.lastAdapterName)
                        .font(.system(size: 10.5))
                        .foregroundStyle(palette.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .padding(.horizontal, 10)
                .frame(minHeight: 38)
            }
        }
    }

    // MARK: - Rows

    private func toggleRow(_ title: String,
                           detail: String?,
                           isOn: Binding<Bool>) -> some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.text)
                if let detail {
                    Text(detail)
                        .font(.system(size: 9))
                        .foregroundStyle(palette.secondary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                }
            }

            Spacer(minLength: 2)

            Toggle("", isOn: isOn)
                .labelsHidden()
                .tint(palette.green)
                .scaleEffect(0.8)
                .frame(width: 38)
                .accessibilityLabel(title)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(minHeight: 42)
    }

    private func actionRow(_ title: String,
                           icon: String,
                           enabled: Bool = true,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.blue)
                    .frame(width: 16)

                Text(title)
                    .font(.system(size: 12))
                    .foregroundStyle(palette.text)

                Spacer(minLength: 2)

                Image(systemName: "chevron.right")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(palette.tertiary)
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .accessibilityLabel(title)
    }
}

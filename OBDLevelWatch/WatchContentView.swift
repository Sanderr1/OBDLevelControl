import Foundation
import SwiftUI

struct WatchContentView: View {
    @EnvironmentObject private var session: WatchSession
    @EnvironmentObject private var transport: OBDelevenTransport
    @EnvironmentObject private var service: LevelControlService
    @Environment(\.scenePhase) private var scenePhase

    @AppStorage("watch.appearance") private var appearanceRaw = WatchAppearance.dark.rawValue
    @AppStorage("watch.remoteMode") private var remoteMode = false
    @AppStorage("watch.largeUI") private var largeUI = true

    @State private var pendingMove: Move?
    @State private var showSettings = false
    @State private var page = 0

    private enum Move: String, Identifiable {
        case slam
        case normal

        var id: String { rawValue }
    }

    private var appearance: WatchAppearance {
        WatchAppearance(rawValue: appearanceRaw) ?? .dark
    }

    private var palette: WatchPalette {
        .make(appearance)
    }

    // B29 display metrics. Large is the default because the 30 pt tiles were
    // hard to read at a glance; the toggle keeps the compact layout available.
    private var labelSize: CGFloat { largeUI ? 10.5 : 9.5 }
    private var valueSize: CGFloat { largeUI ? 36 : 30 }
    private var unitSize: CGFloat { largeUI ? 10 : 9 }
    private var tileInset: CGFloat { largeUI ? 7 : 9 }
    private var actionTitleSize: CGFloat { largeUI ? 18 : 16 }
    private var actionSubtitleSize: CGFloat { largeUI ? 10 : 9 }
    private var actionIconSize: CGFloat { largeUI ? 17 : 15 }
    private var actionHeight: CGFloat { largeUI ? 78 : (remoteMode ? 68 : 60) }

    private var appearanceBinding: Binding<WatchAppearance> {
        Binding(
            get: { appearance },
            set: { appearanceRaw = $0.rawValue }
        )
    }

    var body: some View {
        ZStack {
            palette.background.ignoresSafeArea()
            layout
        }
        .onAppear {
            session.start()
            if remoteMode { page = 1 }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                session.start()
            } else {
                session.stop()
            }
        }
        .onChange(of: remoteMode) { _, on in
            if on { page = 1 }
        }
        .onOpenURL { url in
            handleOpenURL(url)
        }
        .onContinueUserActivity("com.dot.obdlevel.connect") { _ in
            if remoteMode { page = 1 }
            session.connectNow()
        }
        .alert(item: $pendingMove) { move in
            switch move {
            case .slam:
                return Alert(
                    title: Text("Sänk bilen?"),
                    message: Text("Nivåregleringen stängs av och bilen sänks. Kör inte medan den sänks."),
                    primaryButton: .destructive(Text("SÄNK")) {
                        Task { await session.slam() }
                    },
                    secondaryButton: .cancel(Text("Avbryt"))
                )
            case .normal:
                return Alert(
                    title: Text("Höj bilen?"),
                    message: Text("Nivåregleringen sätts på och bilen höjs mot sparad normalhöjd."),
                    primaryButton: .default(Text("HÖJ")) {
                        Task { await session.normal() }
                    },
                    secondaryButton: .cancel(Text("Avbryt"))
                )
            }
        }
        .sheet(isPresented: $showSettings) {
            WatchSettingsView(appearance: appearanceBinding, remoteMode: $remoteMode)
                .environmentObject(session)
                .environmentObject(transport)
                .environmentObject(service)
        }
    }

    // MARK: - Layout

    private var layout: some View {
        VStack(spacing: 5) {
            TimelineView(.periodic(from: .now, by: 2)) { context in
                header(now: context.date)
            }

            TabView(selection: $page) {
                heightsPage()
                    .tag(0)
                controlsPage()
                    .tag(1)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            pageBar
        }
        .padding(.horizontal, 4)
        .padding(.top, 2)
        .padding(.bottom, 1)
    }

    // MARK: - Header

    private func header(now: Date) -> some View {
        let age = session.lastGoodRead.map { now.timeIntervalSince($0) }
        let color = statusColor(now: now)

        return HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)

            Text(statusTitle(now: now))
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(color)

            Text(ageText(age))
                .font(.system(size: 10.5, weight: .regular))
                .monospacedDigit()
                .foregroundStyle(palette.secondary)

            Spacer(minLength: 0)

            if service.canStop {
                Button {
                    session.stopMove()
                } label: {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 9, weight: .bold))
                        .frame(width: 24, height: 24)
                        .foregroundStyle(.white)
                        .background(palette.red, in: Circle())
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.secondary)
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 2)
        .frame(height: 27)
    }

    private func statusTitle(now: Date) -> String {
        if session.paused { return "FRÅNKOPPLAD" }
        if !transport.ready {
            return session.isConnectionAllowed ? "SÖKER" : "MANUELL"
        }
        if !service.ecuOpen { return "ANSLUTER" }
        if service.busy { return "ARBETAR" }
        if !session.heightUpdates { return "MANUELL" }
        guard let last = session.lastGoodRead else { return "VÄNTAR" }
        if now.timeIntervalSince(last) > 8 { return "FÖRÅLDRAT" }
        return "LIVE"
    }

    private func statusColor(now: Date) -> Color {
        if session.paused { return palette.tertiary }
        if !transport.ready {
            return session.isConnectionAllowed ? palette.orange : palette.tertiary
        }
        if !service.ecuOpen { return palette.orange }
        if service.busy { return palette.blue }
        if !session.heightUpdates { return palette.blue }
        guard let last = session.lastGoodRead else { return palette.yellow }
        if now.timeIntervalSince(last) > 8 { return palette.orange }
        return palette.green
    }

    private func ageText(_ age: TimeInterval?) -> String {
        guard let age else { return "–" }
        if age < 2 { return "nu" }
        if age < 60 { return "\(Int(age)) s" }
        return "\(Int(age / 60)) min"
    }

    private var pageBar: some View {
        HStack(spacing: 5) {
            Text(page == 0 ? "Höjder" : "Kontroll")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(palette.secondary)

            Spacer(minLength: 2)

            HStack(spacing: 5) {
                Circle()
                    .fill(page == 0 ? palette.text : palette.tertiary)
                    .frame(width: 5, height: 5)
                Circle()
                    .fill(page == 1 ? palette.text : palette.tertiary)
                    .frame(width: 5, height: 5)
            }
            .animation(.easeInOut(duration: 0.18), value: page)
        }
        .padding(.horizontal, 8)
        .frame(height: 12)
    }

    // MARK: - Heights page

    private func heightsPage() -> some View {
        TimelineView(.periodic(from: .now, by: 2)) { context in
            // Manual mode keeps the last values visible without flashing the
            // orange stale warning every time the age passes eight seconds.
            let stale = session.heightUpdates
                && (session.lastGoodRead
                    .map { context.date.timeIntervalSince($0) > 8 } ?? true)

            GeometryReader { geo in
                let gap: CGFloat = 6
                let row = max(0, (geo.size.height - gap) / 2)

                VStack(spacing: gap) {
                    HStack(spacing: gap) {
                        heightTile(index: 0, stale: stale)
                        heightTile(index: 1, stale: stale)
                    }
                    .frame(height: row)

                    HStack(spacing: gap) {
                        heightTile(index: 2, stale: stale)
                        heightTile(index: 3, stale: stale)
                    }
                    .frame(height: row)
                }
            }
        }
    }

    private func heightTile(index: Int, stale: Bool) -> some View {
        let slot = WheelSlot.allCases[index]
        let value = index < service.readings.count ? service.readings[index].value : nil

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 3) {
                Text(slot.title)
                    .font(.system(size: labelSize, weight: .medium))
                    .foregroundStyle(palette.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)

                Spacer(minLength: 0)

                if stale, value != nil {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(palette.orange)
                }
            }

            Spacer(minLength: 0)

            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value.map { String(format: "%.0f", $0) } ?? "–")
                    .font(.system(size: valueSize, weight: .semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                    .foregroundStyle(value == nil
                                     ? palette.tertiary
                                     : (stale ? palette.orange : palette.text))

                Text("mm")
                    .font(.system(size: unitSize, weight: .medium))
                    .foregroundStyle(palette.secondary)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, tileInset)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(palette.card,
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(palette.separator, lineWidth: 0.5)
        }
    }

    // MARK: - Controls page

    private func controlsPage() -> some View {
        let canMove = transport.ready && service.ecuOpen && !service.busy

        return ScrollView {
            VStack(spacing: 7) {
                if !transport.ready {
                    connectButton
                }

                if service.canStop {
                    stopButton
                } else {
                    HStack(spacing: 7) {
                        actionButton(title: "SÄNK",
                                     subtitle: "Slam",
                                     icon: "arrow.down",
                                     tint: palette.red,
                                     enabled: canMove) {
                            pendingMove = .slam
                        }

                        actionButton(title: "HÖJ",
                                     subtitle: "Normal",
                                     icon: "arrow.up",
                                     tint: palette.green,
                                     enabled: canMove) {
                            pendingMove = .normal
                        }
                    }
                }

                levelRow(enabled: canMove)

                if transport.ready && !service.canStop {
                    disconnectButton
                }

                TimelineView(.periodic(from: .now, by: 2)) { context in
                    Text(statusLine(now: context.date))
                        .font(.system(size: 10, weight: .regular))
                        .foregroundStyle(service.busy ? palette.text : palette.secondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.75)
                        .frame(maxWidth: .infinity, minHeight: 22)
                }
            }
            .padding(.horizontal, 1)
            .padding(.vertical, 1)
        }
        .scrollIndicators(.hidden)
    }

    private var connectButton: some View {
        Button {
            session.connectNow()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .font(.system(size: 12, weight: .semibold))
                Text("Anslut adapter")
                    .font(.system(size: 13, weight: .semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 38)
            .foregroundStyle(.white)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(palette.blue,
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var disconnectButton: some View {
        Button {
            session.disconnect()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "antenna.radiowaves.left.and.right.slash")
                    .font(.system(size: 10, weight: .semibold))
                Text("Koppla från")
                    .font(.system(size: 10.5, weight: .semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 30)
            .foregroundStyle(palette.red)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(palette.card,
                    in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(palette.separator, lineWidth: 0.5)
        }
        .disabled(service.busy)
    }

    private func handleOpenURL(_ url: URL) {
        guard url.scheme?.lowercased() == "obdlevel",
              url.host?.lowercased() == "connect" else { return }

        if remoteMode { page = 1 }
        session.connectNow()
    }

    private func actionButton(title: String,
                              subtitle: String,
                              icon: String,
                              tint: Color,
                              enabled: Bool,
                              action: @escaping () -> Void) -> some View {
        let fill = enabled ? tint : palette.card
        let ink = enabled ? Color.white : palette.tertiary

        return Button(action: action) {
            VStack(spacing: 1) {
                Image(systemName: icon)
                    .font(.system(size: actionIconSize, weight: .bold))
                Text(title)
                    .font(.system(size: actionTitleSize, weight: .bold))
                Text(subtitle)
                    .font(.system(size: actionSubtitleSize, weight: .regular))
                    .opacity(0.82)
            }
            .frame(maxWidth: .infinity, minHeight: actionHeight)
            .foregroundStyle(ink)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(fill,
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(enabled ? Color.clear : palette.separator,
                              lineWidth: 0.5)
        }
        .disabled(!enabled)
    }

    private var stopButton: some View {
        Button {
            session.stopMove()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "stop.fill")
                    .font(.system(size: 13, weight: .bold))
                Text("STOPPA")
                    .font(.system(size: actionTitleSize, weight: .bold))
            }
            .frame(maxWidth: .infinity, minHeight: actionHeight)
            .foregroundStyle(.white)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(palette.red,
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func levelRow(enabled: Bool) -> some View {
        let on = service.levelControlEnabled
        let tint: Color = on ? palette.green : palette.orange

        return HStack(spacing: 8) {
            ZStack {
                Circle()
                    .fill(tint.opacity(0.15))
                    .frame(width: 30, height: 30)
                Image(systemName: "car.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(tint)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text("Nivåreglering")
                    .font(.system(size: largeUI ? 13 : 12, weight: .semibold))
                    .foregroundStyle(palette.text)
                Text(on ? "På" : "Av – kör inte")
                    .font(.system(size: largeUI ? 10.5 : 9.5, weight: .regular))
                    .foregroundStyle(on ? palette.secondary : palette.orange)
            }

            Spacer(minLength: 2)

            Toggle("Nivåreglering", isOn: levelControlBinding)
                .labelsHidden()
                .tint(palette.green)
                .scaleEffect(0.85)
                .frame(width: 40)
                .disabled(!enabled)
        }
        .padding(.horizontal, 10)
        .frame(height: largeUI ? 56 : (remoteMode ? 50 : 46))
        .background(palette.card,
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(palette.separator, lineWidth: 0.5)
        }
        .opacity(enabled ? 1 : 0.5)
    }

    private var levelControlBinding: Binding<Bool> {
        Binding(
            get: { service.levelControlEnabled },
            set: { on in
                Task { await session.setLevelControl(on) }
            }
        )
    }

    private func statusLine(now: Date) -> String {
        if session.paused {
            return "Frånkopplad – anslut i Inställningar"
        }
        if !transport.ready {
            return session.isConnectionAllowed
                ? "Söker adapter – stäng telefonappen"
                : "Auto-anslut av – öppna Inställningar"
        }
        if !service.ecuOpen {
            return service.statusLine.isEmpty ? "Öppnar modul 34…" : service.statusLine
        }
        if service.busy {
            return service.statusLine.isEmpty ? "Arbetar…" : service.statusLine
        }
        if let error = session.lastError, !error.isEmpty {
            return error
        }
        if let notice = session.notice, !notice.isEmpty {
            return notice
        }
        if !session.heightUpdates {
            return "Höjduppdatering av – tryck Läs höjder nu"
        }
        if let last = session.lastGoodRead,
           now.timeIntervalSince(last) > 8 {
            return "Ingen färsk läsning – öppna appen igen"
        }
        if service.normalBaseline == nil {
            return "Spara normalhöjd i Inställningar innan HÖJ"
        }
        return "Redo"
    }
}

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

    // Vent timing is a display-only observation of the published routine state.
    @State private var ventPhaseStart: Date?
    @State private var ventPhaseName: String?
    @State private var lastVentDuration: TimeInterval?
    @State private var lastVentName: String?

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

    // Graphite metrics. The height value is deliberately around 28 pt so the
    // 2×2 grid stays readable at a glance without crowding the watch face.
    private var labelSize: CGFloat { largeUI ? 10.5 : 9.5 }
    private var valueSize: CGFloat { largeUI ? 28 : 26 }
    private var unitSize: CGFloat { largeUI ? 10 : 9 }
    private var tileInset: CGFloat { largeUI ? 8 : 9 }
    private var actionTitleSize: CGFloat { largeUI ? 17 : 15 }
    private var actionSubtitleSize: CGFloat { largeUI ? 10 : 9 }
    private var actionIconSize: CGFloat { largeUI ? 20 : 18 }
    private var actionHeight: CGFloat { largeUI ? 76 : (remoteMode ? 66 : 60) }

    private var appearanceBinding: Binding<WatchAppearance> {
        Binding(
            get: { appearance },
            set: { appearanceRaw = $0.rawValue }
        )
    }

    var body: some View {
        // One timeline for the whole screen so the header, tiles and stale
        // marker always agree on the current instant.
        TimelineView(.periodic(from: .now, by: 2)) { context in
            ZStack {
                palette.background.ignoresSafeArea()
                layout(now: context.date)
            }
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
        .onChange(of: service.busy) { _, _ in syncVentClock() }
        .onChange(of: service.lastAction?.id) { _, _ in syncVentClock() }
        .onOpenURL { url in
            handleOpenURL(url)
        }
        .onContinueUserActivity("com.dot.obdlevel.connect") { _ in
            if remoteMode { page = 1 }
            session.connectNow()
        }
        .alert(item: $pendingMove) { move in
            alert(for: move)
        }
        .sheet(isPresented: $showSettings) {
            WatchSettingsView(appearance: appearanceBinding, remoteMode: $remoteMode)
                .environmentObject(session)
                .environmentObject(transport)
                .environmentObject(service)
        }
        .preferredColorScheme(appearance == .dark ? .dark : .light)
    }

    private func alert(for move: Move) -> Alert {
        switch move {
        case .slam:
            let needsBaseline = service.normalBaseline == nil
            let message = needsBaseline
                ? "Bilen måste stå på normalhöjd nu. Höjden sparas som referens för HÖJ. Nivåregleringen stängs av och bilen sänks. Kör inte medan den sänks."
                : "Nivåregleringen stängs av och bilen sänks. Kör inte medan den sänks."
            return Alert(
                title: Text(needsBaseline ? "Spara normalhöjd och sänk?" : "Sänk bilen?"),
                message: Text(message),
                primaryButton: .destructive(Text("SÄNK")) {
                    Task { await session.slam(confirmNormalHeight: needsBaseline) }
                },
                secondaryButton: .cancel(Text("Avbryt"))
            )
        case .normal:
            return Alert(
                title: Text("Höj bilen?"),
                message: Text("Nivåregleringen sätts på och bilen höjs mot sparad normalhöjd. Kör inte förrän höjden är nådd."),
                primaryButton: .default(Text("HÖJ")) {
                    Task { await session.normal() }
                },
                secondaryButton: .cancel(Text("Avbryt"))
            )
        }
    }

    // MARK: - Layout

    private func layout(now: Date) -> some View {
        VStack(spacing: 5) {
            header(now: now)

            TabView(selection: $page) {
                heightsPage(now: now)
                    .tag(0)
                controlsPage(now: now)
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
        let age = service.lastGoodReadAt.map { now.timeIntervalSince($0) }
        let color = statusColor(now: now)

        return HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)

            Text(statusTitle(now: now))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(color)

            Text(ageText(age))
                .font(.system(size: 10, weight: .regular))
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
                        .foregroundStyle(palette.background)
                        .background(palette.orange, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Stoppa rörelsen")
            } else {
                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.secondary)
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Inställningar")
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
        guard let last = service.lastGoodReadAt else { return "VÄNTAR" }
        if service.readFailureStreak >= 3 || now.timeIntervalSince(last) > 8 {
            return "FÖRÅLDRAT"
        }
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
        guard let last = service.lastGoodReadAt else { return palette.orange }
        if service.readFailureStreak >= 3 || now.timeIntervalSince(last) > 8 {
            return palette.orange
        }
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
        }
        .padding(.horizontal, 8)
        .frame(height: 12)
    }

    // MARK: - Heights page

    private func heightsPage(now: Date) -> some View {
        // Manual mode keeps the last values visible without flashing the stale
        // warning every time the age passes eight seconds.
        let stale = session.heightUpdates
            && (service.lastGoodReadAt
                .map { now.timeIntervalSince($0) > 8 } ?? true)

        return GeometryReader { geo in
            let gap: CGFloat = 7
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

    private func heightTile(index: Int, stale: Bool) -> some View {
        let slot = WheelSlot.allCases[index]
        let value = index < service.readings.count ? service.readings[index].value : nil
        let old = stale && value != nil
        let text = value.map { String(format: "%.0f", $0) } ?? "–"

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 3) {
                Text(slot.title)
                    .font(.system(size: labelSize, weight: .medium))
                    .foregroundStyle(palette.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)

                Spacer(minLength: 0)

                if old {
                    Text("GAMMAL")
                        .font(.system(size: 7, weight: .semibold))
                        .tracking(0.3)
                        .foregroundStyle(palette.orange)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }

            Spacer(minLength: 0)

            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(text)
                    .font(.system(size: valueSize, weight: .semibold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                    .foregroundStyle(value == nil
                                     ? palette.tertiary
                                     : (old ? palette.orange : palette.text))

                Text("mm")
                    .font(.system(size: unitSize, weight: .medium))
                    .foregroundStyle(palette.secondary)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, tileInset)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(palette.card,
                    in: RoundedRectangle(cornerRadius: Graphite.cardRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Graphite.cardRadius, style: .continuous)
                .strokeBorder(old ? palette.orange.opacity(0.55) : palette.separator,
                              lineWidth: 1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(slot.title)
        .accessibilityValue("\(text) millimeter\(old ? ", gammalt värde" : "")")
    }

    // MARK: - Controls page

    private func controlsPage(now: Date) -> some View {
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
                                     subtitle: service.normalBaseline == nil ? "Slam · normalhöjd?" : "Slam",
                                     icon: "arrow.down",
                                     destructive: true,
                                     enabled: canMove) {
                            pendingMove = .slam
                        }

                        actionButton(title: "HÖJ",
                                     subtitle: "Normal",
                                     icon: "arrow.up",
                                     destructive: false,
                                     enabled: canMove && service.normalBaseline != nil) {
                            pendingMove = .normal
                        }
                    }
                }

                levelRow(enabled: canMove)
                ventClockRow

                if transport.ready && !service.canStop {
                    disconnectButton
                }

                Text(statusLine(now: now))
                    .font(.system(size: 10, weight: .regular))
                    .foregroundStyle(service.busy ? palette.text : palette.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity, minHeight: 22)
            }
            .padding(.horizontal, 1)
            .padding(.vertical, 1)
        }
        .scrollIndicators(.hidden)
    }

    @ViewBuilder private var ventClockRow: some View {
        if let start = ventPhaseStart, let name = ventPhaseName {
            HStack(spacing: 6) {
                Image(systemName: "timer")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(palette.blue)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text("\(name) · \(GraphiteClock.text(context.date.timeIntervalSince(start)))")
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(palette.text)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: 18)
        } else if let duration = lastVentDuration {
            HStack(spacing: 6) {
                Image(systemName: "timer")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(palette.secondary)
                Text("Senaste \(lastVentName ?? "luftning") · \(GraphiteClock.text(duration))")
                    .font(.system(size: 10, weight: .medium).monospacedDigit())
                    .foregroundStyle(palette.secondary)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: 18)
        }
    }

    private func syncVentClock() {
        let role = service.lastAction?.role
        let isVent = role == .ventFront || role == .ventRear

        guard service.busy, isVent else {
            if let start = ventPhaseStart {
                lastVentDuration = Date().timeIntervalSince(start)
                lastVentName = ventPhaseName
            }
            ventPhaseStart = nil
            ventPhaseName = nil
            return
        }

        let name = role == .ventFront ? "Vent fram" : "Vent bak"
        guard ventPhaseStart == nil || ventPhaseName != name else { return }
        if let start = ventPhaseStart, let old = ventPhaseName {
            lastVentDuration = Date().timeIntervalSince(start)
            lastVentName = old
        }
        ventPhaseStart = Date()
        ventPhaseName = name
    }

    private var connectButton: some View {
        Button {
            session.connectNow()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .font(.system(size: 12, weight: .medium))
                Text("Anslut adapter")
                    .font(.system(size: 13, weight: .semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 38)
            .foregroundStyle(palette.blue)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(palette.card,
                    in: RoundedRectangle(cornerRadius: Graphite.controlRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Graphite.controlRadius, style: .continuous)
                .strokeBorder(palette.separator, lineWidth: 1)
        }
        .accessibilityLabel("Anslut adapter")
    }

    private var disconnectButton: some View {
        Button {
            session.disconnect()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "antenna.radiowaves.left.and.right.slash")
                    .font(.system(size: 10, weight: .medium))
                Text("Koppla från")
                    .font(.system(size: 10.5, weight: .semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 30)
            .foregroundStyle(palette.orange)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(palette.card,
                    in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(palette.separator, lineWidth: 1)
        }
        .disabled(service.busy)
        .accessibilityLabel("Koppla från adaptern")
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
                              destructive: Bool,
                              enabled: Bool,
                              action: @escaping () -> Void) -> some View {
        let fill = enabled
            ? (destructive ? Graphite.destructiveBackground : Graphite.button)
            : palette.card
        let ink = enabled
            ? (destructive ? palette.orange : palette.text)
            : palette.tertiary

        return Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: icon)
                    .font(.system(size: actionIconSize, weight: .light))
                Text(title)
                    .font(.system(size: actionTitleSize, weight: .semibold))
                Text(subtitle)
                    .font(.system(size: actionSubtitleSize, weight: .regular))
                    .foregroundStyle(enabled ? palette.secondary : palette.tertiary)
            }
            .frame(maxWidth: .infinity, minHeight: actionHeight)
            .foregroundStyle(ink)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(fill,
                    in: RoundedRectangle(cornerRadius: Graphite.controlRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Graphite.controlRadius, style: .continuous)
                .strokeBorder(enabled ? palette.separator : palette.separator.opacity(0.6),
                              lineWidth: 1)
        }
        .disabled(!enabled)
        .accessibilityLabel("\(title), \(subtitle)")
    }

    private var stopButton: some View {
        Button {
            session.stopMove()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "stop.fill")
                    .font(.system(size: 12, weight: .medium))
                Text("STOPPA")
                    .font(.system(size: actionTitleSize, weight: .semibold))
            }
            .frame(maxWidth: .infinity, minHeight: actionHeight)
            .foregroundStyle(palette.orange)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(Graphite.destructiveBackground,
                    in: RoundedRectangle(cornerRadius: Graphite.controlRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Graphite.controlRadius, style: .continuous)
                .strokeBorder(palette.orange.opacity(0.45), lineWidth: 1)
        }
        .accessibilityLabel("Stoppa rörelsen")
    }

    private func levelRow(enabled: Bool) -> some View {
        let on = service.levelControlState == .on
        let unknown = service.levelControlState == .unknown
        let pending = session.levelSwitching || service.levelControlPending
        let tint: Color = on ? palette.green : (unknown ? palette.orange : palette.orange)

        return HStack(spacing: 8) {
            ZStack {
                Circle()
                    .fill(tint.opacity(0.14))
                    .frame(width: 30, height: 30)
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(tint)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text("Nivåreglering")
                    .font(.system(size: largeUI ? 13 : 12, weight: .semibold))
                    .foregroundStyle(palette.text)
                Text(pending
                     ? (on ? "Slår av…" : "Slår på…")
                     : (on ? "På · bekräftad" : (unknown ? "Okänt – kör inte" : "Av – kör inte")))
                    .font(.system(size: largeUI ? 10.5 : 9.5, weight: .regular))
                    .foregroundStyle(on ? palette.secondary : tint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }

            Spacer(minLength: 2)

            if pending {
                ProgressView()
                    .scaleEffect(0.6)
                    .frame(width: 40)
            } else {
                Toggle("Nivåreglering", isOn: levelControlBinding)
                    .labelsHidden()
                    .tint(palette.green)
                    .scaleEffect(0.85)
                    .frame(width: 40)
                    .disabled(!enabled)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: largeUI ? 56 : (remoteMode ? 50 : 46))
        .background(palette.card,
                    in: RoundedRectangle(cornerRadius: Graphite.controlRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Graphite.controlRadius, style: .continuous)
                .strokeBorder(palette.separator, lineWidth: 1)
        }
        .opacity(enabled ? 1 : 0.5)
    }

    private var levelControlBinding: Binding<Bool> {
        Binding(
            get: { service.levelControlState == .on },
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
        if service.interruptedRoutine != nil {
            return "Föregående rörelse avbröts – kontrollera bilen och kör Normal"
        }
        if let error = session.lastError, !error.isEmpty {
            return error
        }

        let levelProblem: String?
        switch service.levelControlState {
        case .on:
            levelProblem = nil
        case .off:
            levelProblem = "Nivåregleringen är av – tryck Normal innan körning"
        case .unknown:
            levelProblem = "Nivåläget är okänt – tryck Normal innan körning"
        }

        if let notice = session.notice, !notice.isEmpty {
            if let levelProblem { return notice + " · " + levelProblem }
            return notice
        }
        if !session.heightUpdates {
            return "Höjduppdatering av – läs manuellt i Inställningar"
        }
        if let last = service.lastGoodReadAt,
           now.timeIntervalSince(last) > 8 {
            return "Ingen färsk läsning – öppna appen igen"
        }
        if service.normalBaseline == nil {
            return "Spara normalhöjd i Inställningar innan HÖJ"
        }
        if let levelProblem { return levelProblem }
        return "Redo"
    }
}

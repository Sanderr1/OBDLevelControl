import SwiftUI

struct OverviewView: View {
    @EnvironmentObject var transport: OBDelevenTransport
    @EnvironmentObject var service: LevelControlService
    @EnvironmentObject var demo: DemoModel
    @Environment(\.scenePhase) private var scenePhase

    @AppStorage("phone.heightUpdates") private var autoRefresh = true
    @State private var confirmAction: ConfirmAction?
    @State private var showMore = false

    // Vent timing is measured entirely in the view. It reads the published
    // routine state and never touches the BLE/UDS sequence itself.
    @State private var ventPhaseStart: Date?
    @State private var ventPhaseName: String?
    @State private var lastVentDuration: TimeInterval?
    @State private var lastVentName: String?

    private enum ConfirmAction: Identifiable {
        case slam
        case vent(VentTarget)
        case levelOff

        var id: String {
            switch self {
            case .slam: return "slam"
            case .vent(let target): return "vent-\(target.rawValue)"
            case .levelOff: return "level-off"
            }
        }
    }

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    var body: some View {
        VStack(spacing: Graphite.sectionGap) {
            rideSection
            heightsSection
            moreSection
        }
        .task(id: "\(autoRefresh)-\(scenePhase == .active)") {
            guard autoRefresh, scenePhase == .active else { return }
            while !Task.isCancelled {
                if !demo.enabled, transport.ready, service.ecuOpen, !service.busy {
                    await service.readWheelHeightsSilently()
                }
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
        .onChange(of: service.busy) { _, _ in syncVentClock() }
        .onChange(of: service.lastAction?.id) { _, _ in syncVentClock() }
        .confirmationDialog(confirmTitle,
                            isPresented: Binding(get: { confirmAction != nil },
                                                 set: { if !$0 { confirmAction = nil } }),
                            titleVisibility: .visible,
                            presenting: confirmAction) { action in
            switch action {
            case .slam:
                Button("Sänk", role: .destructive) { runSlam() }
            case .vent(let target):
                Button("Lufta nu", role: .destructive) {
                    Task { await service.vent(target) }
                    confirmAction = nil
                }
            case .levelOff:
                Button("Stäng av", role: .destructive) {
                    Task { await service.setLevelControl(false) }
                    confirmAction = nil
                }
            }
            Button("Avbryt", role: .cancel) { confirmAction = nil }
        } message: { action in
            Text(confirmMessage(action))
        }
    }

    private var confirmTitle: String {
        switch confirmAction {
        case .slam: return "Sänk bilen?"
        case .vent(let target): return "\(target.title)?"
        case .levelOff: return "Stäng av nivåregleringen?"
        case nil: return "Bekräfta"
        }
    }

    private func confirmMessage(_ action: ConfirmAction) -> String {
        switch action {
        case .slam:
            if service.normalBaseline == nil {
                return "Ingen normalhöjd är sparad. Om bilen står på normalhöjd nu sparas den som referens. Nivåregleringen stängs av och bilen sänks. Kör inte medan den sänks."
            }
            return "Bilen rör sig. Nivåregleringen stängs av och bilen sänks. Håll dig borta från hjulhusen."
        case .vent:
            return "Bilen rör sig. Håll dig borta från hjulhusen och ha batteriladdaren inkopplad."
        case .levelOff:
            return "Nivåregleringen stängs av. Bilen ska inte köras förrän Normal har slagits på igen."
        }
    }

    private func runSlam() {
        confirmAction = nil
        if demo.enabled {
            demo.slam()
        } else if service.normalBaseline == nil {
            Task { await service.slamConfirmingNormalHeight() }
        } else {
            Task { await service.slam() }
        }
    }

    // MARK: Slam / normal - the one thing this app is for

    private var rideSection: some View {
        VStack(spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Snabbkontroll")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Graphite.textPrimary)
                Spacer(minLength: 8)
                statusBadge
            }

            GraphiteCard {
                VStack(spacing: 12) {
                    HStack(spacing: 10) {
                        GraphitePrimaryButton(title: "Slam",
                                              subtitle: "Sänk bilen",
                                              icon: "arrow.down",
                                              destructive: true,
                                              running: slamRunning,
                                              enabled: slamEnabled) {
                            confirmAction = .slam
                        }
                        GraphitePrimaryButton(title: "Normal",
                                              subtitle: "Normalhöjd",
                                              icon: "arrow.up",
                                              running: normalRunning,
                                              enabled: normalEnabled) {
                            normal()
                        }
                    }

                    if service.canStop {
                        GraphiteActionButton(title: "Stoppa", running: true) {
                            service.requestStop()
                        }
                    }

                    GraphiteDivider()

                    VStack(alignment: .leading, spacing: 8) {
                        Text(rideStatus)
                            .font(.system(size: 12))
                            .foregroundStyle(Graphite.textSecondary)
                            .lineLimit(4)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        ventTimerRow
                    }

                    if !demo.enabled, transport.ready, let warning = levelWarning {
                        GraphiteDivider()
                        HStack(spacing: 7) {
                            Image(systemName: "exclamationmark.triangle")
                                .font(.system(size: 12, weight: .medium))
                            Text(warning)
                                .font(.system(size: 11, weight: .medium))
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(Graphite.warning)
                    }
                }
                .padding(12)
            }

            if !demo.enabled {
                Text("Slam stänger av nivåregleringen och ventilerar fram och bak i tur. Normal slår på nivåregleringen, väntar tills bilen är tillbaka på den sparade normalhöjden och höjer fram/bak vid behov. Kör inte förrän Normal säger att höjden är nådd.")
                    .font(.system(size: 11))
                    .foregroundStyle(Graphite.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 2)
            }
        }
    }

    private var statusBadge: some View {
        let color = demo.enabled
            ? Graphite.warning
            : (liveReady ? Graphite.connected : Graphite.warning)
        let text = demo.enabled ? "SIMULERING" : (liveReady ? "LIVE" : "OFFLINE")
        return HStack(spacing: 6) {
            GraphiteStatusDot(color: color, size: 6)
            Text(text)
                .font(.system(size: 9, weight: .semibold))
                .tracking(0.7)
                .foregroundStyle(color)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Graphite.surfaceAlt)
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(Graphite.border, lineWidth: 1))
    }

    /// A write is only allowed with a live adapter and a verified module 34.
    /// Otherwise the buttons are visibly dead instead of accepting a tap that
    /// `runAction` rejects silently.
    private var liveReady: Bool {
        transport.ready && service.ecuOpen
    }

    private var slamEnabled: Bool {
        if demo.enabled { return true }
        guard liveReady, !service.busy else { return false }
        return service.hasRoutine(.levelOff)
            && service.hasRoutine(.ventFront)
            && service.hasRoutine(.ventRear)
    }

    private var normalEnabled: Bool {
        if demo.enabled { return true }
        guard liveReady, !service.busy else { return false }
        return service.hasRoutine(.levelOn) && service.normalBaseline != nil
    }

    private var slamRunning: Bool {
        guard service.busy, let role = service.lastAction?.role else { return false }
        return role == .levelOff || role == .ventFront || role == .ventRear
    }

    private var normalRunning: Bool {
        guard service.busy, let role = service.lastAction?.role else { return false }
        return role == .levelOn || role == .raiseFront || role == .raiseRear
    }

    private var levelWarning: String? {
        if service.interruptedRoutine != nil {
            return "Föregående rörelse avbröts – kontrollera bilen och kör Normal."
        }
        switch service.levelControlState {
        case .on:
            return nil
        case .off:
            return "Nivåregleringen är av – tryck Normal innan du kör."
        case .unknown:
            return service.normalBaseline == nil
                ? "Nivåregleringens läge är okänt. Spara normalhöjd och tryck Normal innan du kör."
                : "Nivåregleringens läge är okänt – tryck Normal innan du kör."
        }
    }

    private func normal() {
        if demo.enabled {
            demo.normalLevel()
        } else {
            Task { await service.normalLevel() }
        }
    }

    private var rideStatus: String {
        if demo.enabled { return demo.ventStatus }
        return service.statusLine.isEmpty ? "Redo." : service.statusLine
    }

    // MARK: Vent timing (display only)

    @ViewBuilder private var ventTimerRow: some View {
        if let start = ventPhaseStart, let name = ventPhaseName {
            HStack(spacing: 8) {
                Image(systemName: "timer")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Graphite.accent)
                GraphiteVentClock(startedAt: start, name: name)
                Spacer(minLength: 0)
            }
        } else if let duration = lastVentDuration {
            HStack(spacing: 8) {
                Image(systemName: "timer")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Graphite.textSecondary)
                Text("Senaste \(lastVentName ?? "luftning") · \(GraphiteClock.text(duration))")
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(Graphite.textSecondary)
                Spacer(minLength: 0)
            }
        }
    }

    /// Starts, switches and freezes the clock when `lastAction` changes from
    /// vent front to vent rear (Slam) or when the whole routine ends.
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

    // MARK: Heights

    private var heightsSection: some View {
        VStack(spacing: 10) {
            GraphiteSectionHeader(title: "Hjulhöjd", trailing: heightsCaption)

            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(WheelSlot.allCases, id: \.self) { slot in
                    GraphiteWheelTile(title: slot.title,
                                      value: heightText(slot),
                                      unit: "mm",
                                      stale: isStale(slot))
                }
            }

            HStack(spacing: 8) {
                ActionButton(title: "Läs nu", enabled: canRead) {
                    Task { await service.readWheelHeights() }
                }
                ActionButton(title: autoRefresh ? "Auto 2 s · på" : "Auto 2 s · av",
                             running: autoRefresh,
                             enabled: !demo.enabled) {
                    autoRefresh.toggle()
                }
            }

            if !demo.enabled {
                GraphiteCard(padding: 12) {
                    HStack(alignment: .center, spacing: 8) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Normalhöjd")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Graphite.textSecondary)
                            Text(service.normalBaselineSummary)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(Graphite.textPrimary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        Spacer(minLength: 6)
                        Button {
                            Task { await service.saveNormalHeight() }
                        } label: {
                            Text(service.normalBaseline == nil ? "Spara nu" : "Uppdatera")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(canSaveBaseline ? Graphite.accent : Graphite.textSecondary)
                        }
                        .buttonStyle(.plain)
                        .disabled(!canSaveBaseline)
                    }
                }
            }
        }
    }

    private func heightText(_ slot: WheelSlot) -> String {
        if demo.enabled {
            return demo.showValues ? formatValue(demo.height(slot), decimals: 0) : "–"
        }
        return formatValue(liveValue(slot), decimals: 0)
    }

    private func liveValue(_ slot: WheelSlot) -> Double? {
        let index = slot.rawValue
        guard index < service.readings.count else { return nil }
        return service.readings[index].value
    }

    private func isStale(_ slot: WheelSlot) -> Bool {
        guard !demo.enabled, liveValue(slot) != nil else { return false }
        guard let last = service.lastGoodReadAt else { return true }
        return Date().timeIntervalSince(last) > 12
    }

    private var heightsCaption: String {
        if demo.enabled { return demo.showValues ? "Simulerade värden" : "Värden dolda" }
        if let last = service.lastGoodReadAt,
           Date().timeIntervalSince(last) <= 12,
           service.readings.contains(where: { $0.value != nil }) {
            return autoRefresh ? "Live" : "Manuell"
        }
        if service.readings.contains(where: { $0.value != nil }) {
            return "Föråldrat"
        }
        return autoRefresh ? "Ej avlästa" : "Manuell"
    }

    private var canRead: Bool {
        !demo.enabled && liveReady && !service.busy
    }

    /// Saving the normal target sends reads to module 34, so it needs the same
    /// identity proof as the routine buttons.
    private var canSaveBaseline: Bool {
        !demo.enabled && liveReady && !service.busy
    }

    // MARK: Everything else, folded away

    private var moreSection: some View {
        GraphiteCard {
            DisclosureGroup(isExpanded: $showMore) {
                VStack(spacing: 0) {
                    HairLine()

                    ForEach([Axle.front, Axle.rear], id: \.self) { axle in
                        if axle == .rear { HairLine() }
                        HStack(spacing: 8) {
                            Text(axle.heading)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Graphite.textPrimary)
                                .frame(width: 42, alignment: .leading)

                            ActionButton(title: "Höj", enabled: rideEnabled(axle, up: true)) {
                                ride(axle, up: true)
                            }
                            ActionButton(title: "Sänk", enabled: rideEnabled(axle, up: false)) {
                                ride(axle, up: false)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                    }

                    HairLine()
                    SwitchRow(title: "Nivåreglering",
                              detail: demo.enabled
                                ? (demo.levelOn ? "På" : "Av")
                                : service.levelControlDetail,
                              enabled: demo.enabled || liveReady,
                              isOn: Binding(get: { levelOn }, set: { setLevel($0) }))

                    HairLine()
                    HStack(spacing: 6) {
                        ForEach(VentTarget.allCases, id: \.self) { target in
                            ActionButton(title: target.buttonTitle,
                                         running: isVentRunning(target),
                                         enabled: ventEnabled(target)) {
                                triggerVent(target)
                            }
                        }
                    }
                    .padding(12)

                    HairLine()
                    Text(controlStatus)
                        .font(.system(size: 12))
                        .foregroundStyle(Graphite.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Graphite.accent)
                    Text("Fler kontroller")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Graphite.textPrimary)
                    Spacer(minLength: 8)
                    Text(levelOn ? "Nivåreglering på" : "Axel för axel · luftning")
                        .font(.system(size: 11))
                        .foregroundStyle(Graphite.textSecondary)
                        .lineLimit(1)
                }
            }
            .tint(Graphite.textSecondary)
            .padding(.horizontal, 13)
            .padding(.vertical, 12)
        }
    }

    private func rideRole(_ axle: Axle, up: Bool) -> ActionRole {
        switch (axle, up) {
        case (.front, true): return .raiseFront
        case (.front, false): return .lowerFront
        case (.rear, true): return .raiseRear
        case (.rear, false): return .lowerRear
        }
    }

    private func rideEnabled(_ axle: Axle, up: Bool) -> Bool {
        if demo.enabled { return demo.activeVent == nil && demo.activeReservoir == nil }
        return liveReady && !service.busy && service.hasRoutine(rideRole(axle, up: up))
    }

    private func ride(_ axle: Axle, up: Bool) {
        if demo.enabled {
            demo.lift(axle, up: up)
        } else if let action = service.action(for: rideRole(axle, up: up)) {
            Task { await service.runAction(action) }
        }
    }

    private var levelOn: Bool {
        demo.enabled ? demo.levelOn : service.levelControlEnabled
    }

    private var controlStatus: String {
        if demo.enabled { return demo.ventStatus }
        return service.statusLine.isEmpty ? "Redo." : service.statusLine
    }

    private func setLevel(_ on: Bool) {
        if demo.enabled {
            demo.setLevel(on)
        } else if on {
            Task { await service.setLevelControl(true) }
        } else {
            // Turning level control off is safety-relevant: the car must not
            // be driven afterwards until Normal has confirmed the height.
            confirmAction = .levelOff
        }
    }

    private func ventEnabled(_ target: VentTarget) -> Bool {
        if demo.enabled {
            return !demo.levelOn && demo.activeVent == nil
        }
        // Venting lowers the car. Only allow it when level control is known to
        // be off; "unknown" must never be treated as off.
        guard service.levelControlState == .off else { return false }
        return liveReady && !service.busy && service.canVent(target)
    }

    private func isVentRunning(_ target: VentTarget) -> Bool {
        demo.enabled && demo.activeVent == target
    }

    private func triggerVent(_ target: VentTarget) {
        if demo.enabled {
            demo.vent(target)
        } else {
            confirmAction = .vent(target)
        }
    }
}

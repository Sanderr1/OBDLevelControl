import SwiftUI

struct OverviewView: View {
    @EnvironmentObject var transport: OBDelevenTransport
    @EnvironmentObject var service: LevelControlService
    @EnvironmentObject var demo: DemoModel
    @Environment(\.scenePhase) private var scenePhase

    @AppStorage("phone.heightUpdates") private var autoRefresh = true
    @State private var confirmAction: ConfirmAction?
    @State private var showMore = false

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
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8)
    ]

    var body: some View {
        VStack(spacing: 18) {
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
            SectionHeading(title: "Snabbkontroll",
                           trailing: demo.enabled ? "Simulering" : (liveReady ? "Live" : "Offline"))

            Card {
                HStack(spacing: 10) {
                    BigActionButton(title: "Slam",
                                    subtitle: "Nivå av\nvent fram + bak",
                                    destructive: true,
                                    enabled: slamEnabled) {
                        confirmAction = .slam
                    }
                    BigActionButton(title: "Normal",
                                    subtitle: "Nivå på\nnormalhöjd",
                                    enabled: normalEnabled) {
                        normal()
                    }
                }
                .padding(11)

                if service.canStop {
                    HairLine()
                    HStack(spacing: 8) {
                        ActionButton(title: "Stoppa", running: true) {
                            service.requestStop()
                        }
                    }
                    .padding(11)
                }

                HairLine()
                Text(rideStatus)
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.muted)
                    .lineLimit(4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)

                if !demo.enabled, transport.ready, let warning = levelWarning {
                    HairLine()
                    HStack(spacing: 7) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11))
                        Text(warning)
                            .font(.system(size: 11, weight: .semibold))
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(Palette.amber)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                }
            }

            if !demo.enabled {
                Text("Slam stänger av nivåregleringen och ventilerar fram och bak i tur. Normal slår på nivåregleringen, väntar tills bilen är tillbaka på den sparade normalhöjden och höjer fram/bak vid behov. Kör inte förrän Normal säger att höjden är nådd.")
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 2)
            }
        }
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

    // MARK: Heights

    private var heightsSection: some View {
        VStack(spacing: 10) {
            SectionHeading(title: "Hjulhöjd", trailing: heightsCaption)

            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(WheelSlot.allCases, id: \.self) { slot in
                    WheelCard(title: slot.title,
                              text: heightText(slot),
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
                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Normalhöjd")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Palette.muted)
                        Text(service.normalBaselineSummary)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    Spacer(minLength: 6)
                    Button {
                        Task { await service.saveNormalHeight() }
                    } label: {
                        Text(service.normalBaseline == nil ? "Spara nu" : "Uppdatera")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(canSaveBaseline ? Palette.blue : Palette.muted)
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSaveBaseline)
                }
                .padding(.horizontal, 2)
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
        Card {
            DisclosureGroup(isExpanded: $showMore) {
                VStack(spacing: 0) {
                    HairLine()

                    ForEach([Axle.front, Axle.rear], id: \.self) { axle in
                        if axle == .rear { HairLine() }
                        HStack(spacing: 8) {
                            Text(axle.heading)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Palette.ink)
                                .frame(width: 46, alignment: .leading)

                            ActionButton(title: "Höj", enabled: rideEnabled(axle, up: true)) {
                                ride(axle, up: true)
                            }
                            ActionButton(title: "Sänk", enabled: rideEnabled(axle, up: false)) {
                                ride(axle, up: false)
                            }
                        }
                        .padding(11)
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
                    .padding(11)

                    HairLine()
                    Text(controlStatus)
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Palette.blue)
                    Text("Fler kontroller")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                    Spacer(minLength: 8)
                    Text(levelOn ? "Nivåreglering på" : "Axel för axel · luftning")
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.muted)
                        .lineLimit(1)
                }
            }
            .tint(Palette.blue)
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

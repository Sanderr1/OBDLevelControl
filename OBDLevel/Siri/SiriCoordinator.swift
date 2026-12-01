import SwiftUI

/// Runs commands queued by Siri after the app opens.
///
/// Siri never talks to the car itself. The intent stores a command, the app
/// opens the adapter, verifies module 34 (`22 258F` / `22 2B83` / `22 2B92`),
/// and only then runs the requested routine. Slam additionally waits for an
/// in-app confirmation before the car is allowed to move.
@MainActor
final class SiriCoordinator: ObservableObject {
    /// Latest progress/result shown above the tabs.
    @Published private(set) var banner: String?
    /// Bound to the Slam confirmation alert in ContentView.
    @Published var showSlamConfirmation = false

    private let transport: OBDelevenTransport
    private let service: LevelControlService
    private let demo: DemoModel

    private var task: Task<Void, Never>?
    private var pendingSlam = false
    private var lastScanAttempt: Date?
    private var lastConnectAttempt: Date?

    init(transport: OBDelevenTransport,
         service: LevelControlService,
         demo: DemoModel) {
        self.transport = transport
        self.service = service
        self.demo = demo
    }

    // MARK: - Entry points

    /// Called on launch, when the app becomes active, and when an intent posts
    /// its notification. The stored command is consumed immediately; a Slam is
    /// held in `pendingSlam` until the user confirms.
    func handlePendingIfNeeded() {
        guard task == nil, !showSlamConfirmation else { return }
        guard let command = SiriPendingCommand.load() else { return }
        SiriPendingCommand.clear()

        switch command {
        case .slam:
            pendingSlam = true
            showSlamConfirmation = true
            banner = "Siri: sänkning väntar på bekräftelse"
        case .levelOn:
            start(.levelOn)
        }
    }

    func confirmSlam() {
        guard pendingSlam else { return }
        pendingSlam = false
        showSlamConfirmation = false
        start(.slam)
    }

    func cancelSlam() {
        pendingSlam = false
        showSlamConfirmation = false
        banner = "Sänkning avbruten"
        handlePendingIfNeeded()
    }

    func dismissBanner() {
        banner = nil
    }

    // MARK: - Execution

    private func start(_ command: SiriCommand) {
        guard task == nil else {
            banner = "Väntar på att appen ska bli klar"
            return
        }
        banner = "Siri: \(command.displayText)…"
        task = Task { [weak self] in
            guard let self else { return }
            await self.execute(command)
            self.task = nil
            self.handlePendingIfNeeded()
        }
    }

    private func execute(_ command: SiriCommand) async {
        guard !demo.enabled else {
            banner = "Demoläge är på – Siri styr inte bilen."
            return
        }
        guard !service.busy, !service.canStop else {
            banner = "Upptagen – försök igen när appen är klar."
            return
        }

        banner = "Siri: ansluter och verifierar modul 34…"
        guard await ensureECU() else {
            banner = service.statusLine.isEmpty
                ? "Kunde inte verifiera modul 34. Stäng watch-appen och försök igen."
                : service.statusLine
            return
        }

        switch command {
        case .slam:
            banner = "Sänker bilen…"
            await service.slam()
        case .levelOn:
            banner = "Slår på nivåregleringen…"
            await service.setLevelControl(true)
        }
        banner = service.statusLine
    }

    /// Scan/connect/open the ECU with a bounded wait. Nothing is sent to the
    /// car until `service.ecuOpen` proves that module 34 answered its identity
    /// DIDs.
    private func ensureECU() async -> Bool {
        if service.ecuOpen { return true }

        if !transport.ready {
            banner = "Siri: söker adaptern…"
            let deadline = Date().addingTimeInterval(45)
            while !transport.ready, Date() < deadline {
                if transport.devices.isEmpty {
                    if Date().timeIntervalSince(lastScanAttempt ?? .distantPast) >= 5 {
                        lastScanAttempt = Date()
                        transport.startScan()
                    }
                } else if let device = candidateDevice,
                          Date().timeIntervalSince(lastConnectAttempt ?? .distantPast) >= 4,
                          transport.statusText != "connecting",
                          transport.statusText != "discovering" {
                    lastConnectAttempt = Date()
                    transport.connect(device.id)
                }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
        guard transport.ready else { return false }

        banner = "Siri: öppnar och verifierar modul 34…"
        let deadline = Date().addingTimeInterval(30)
        while !service.ecuOpen, Date() < deadline {
            if service.busy || service.canStop {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                continue
            }
            await service.connectECU()
            if service.ecuOpen { return true }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
        }
        return service.ecuOpen
    }

    private var candidateDevice: OBDelevenTransport.Discovered? {
        transport.devices.first {
            $0.name.localizedCaseInsensitiveContains("obdeleven")
        } ?? transport.devices.first
    }
}

// MARK: - Banner

struct SiriBanner: View {
    let text: String
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "waveform.circle.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Palette.blue)

            Text(text)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 6)

            Button(action: dismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Palette.muted)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Palette.surface)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Palette.line, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.35), radius: 12, y: 6)
    }
}

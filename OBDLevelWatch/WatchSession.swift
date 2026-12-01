import Combine
import Foundation

/// Owns the watch's BLE/ECU connection loop.
///
/// The loop is deliberately small: find the adapter, open module 34, then read
/// the four heights every two seconds. It never reads while Slam/Normal owns the
/// ECU, because a second UDS request in the middle of a basic setting would
/// corrupt the sequence.
@MainActor
final class WatchSession: ObservableObject {
    let transport: OBDelevenTransport
    let service: LevelControlService

    /// When all four corners last answered. Nil means there is nothing fresh to
    /// show, and the UI must say so instead of pretending the numbers are live.
    @Published private(set) var lastGoodRead: Date?
    /// Result of the last Slam/Normal, kept visible until the next move.
    @Published private(set) var notice: String?
    /// Last polling error. It is cleared by the next complete read.
    @Published private(set) var lastError: String?
    @Published private(set) var isReading = false

    private var loopTask: Task<Void, Never>?
    private var lastScanAt: Date?
    private var lastConnectAt: Date?
    private var lastECUAttemptAt: Date?
    private var lastAttemptedDevice: UUID?
    private var lastReadingsID: UUID?

    init(transport: OBDelevenTransport, service: LevelControlService) {
        self.transport = transport
        self.service = service
    }

    func start() {
        guard loopTask == nil else { return }
        loopTask = Task { [weak self] in
            guard let self else { return }
            await self.tick()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if Task.isCancelled { break }
                await self.tick()
            }
        }
    }

    func stop() {
        loopTask?.cancel()
        loopTask = nil
    }

    /// Header refresh button: read if connected, open the ECU if only BLE is up,
    /// otherwise start a fresh scan.
    func retry() {
        if transport.ready {
            if service.ecuOpen {
                Task { await self.readOnce() }
            } else {
                Task { await self.connectECU() }
            }
        } else {
            lastScanAt = nil
            transport.startScan()
        }
    }

    func slam() async {
        guard service.ecuOpen, !service.busy else { return }
        notice = nil
        lastError = nil
        await service.slam()
        notice = service.statusLine
        noteReadings()
    }

    func normal() async {
        guard service.ecuOpen, !service.busy else { return }
        notice = nil
        lastError = nil
        await service.normalLevel()
        notice = service.statusLine
        noteReadings()
    }

    func stopMove() {
        service.requestStop()
    }

    /// Explicit level-control switch. The ECU has no readable flag, so this
    /// follows the service's own belief and rolls back if the routine fails.
    func setLevelControl(_ on: Bool) async {
        guard service.ecuOpen, !service.busy else { return }
        notice = nil
        lastError = nil
        await service.setLevelControl(on)
        notice = service.statusLine
        noteReadings()
    }

    /// Saves the current four heights as the target Normal aims for. Needed on
    /// a fresh watch install, or after suspension work, before the first HÖJ.
    func saveNormalHeight() async {
        guard service.ecuOpen, !service.busy else { return }
        lastError = nil
        await service.saveNormalHeight()
        notice = service.statusLine
        noteReadings()
    }

    // MARK: - Connection loop

    private func tick() async {
        // Slam/Normal read the heights themselves every couple of seconds.
        // Pick those values up even while `busy` blocks our own polling.
        noteReadings()

        guard transport.ready else {
            if service.ecuOpen { service.handleDisconnect() }
            lastGoodRead = nil
            notice = nil
            lastError = nil
            connectWhenPossible()
            return
        }

        guard service.ecuOpen else {
            guard !service.busy else { return }
            let now = Date()
            if lastECUAttemptAt == nil || now.timeIntervalSince(lastECUAttemptAt!) > 10 {
                await connectECU()
            }
            return
        }

        guard !service.busy else { return }
        await readOnce()
    }

    private func connectWhenPossible() {
        guard !transport.ready else { return }

        if transport.devices.isEmpty {
            let now = Date()
            if lastScanAt == nil || now.timeIntervalSince(lastScanAt!) > 8 {
                lastScanAt = now
                transport.startScan()
            }
            return
        }

        let device = transport.devices.first {
            $0.name.localizedCaseInsensitiveContains("obdeleven")
        } ?? transport.devices[0]

        let now = Date()
        if lastAttemptedDevice == device.id,
           let lastConnectAt,
           now.timeIntervalSince(lastConnectAt) < 8 {
            return
        }
        lastAttemptedDevice = device.id
        lastConnectAt = now
        transport.connect(device.id)
    }

    private func connectECU() async {
        guard transport.ready, !service.busy else { return }
        lastECUAttemptAt = Date()
        await service.connectECU()
        noteReadings()
        if !service.ecuOpen {
            lastError = service.statusLine
        }
    }

    private func readOnce() async {
        guard transport.ready, service.ecuOpen, !service.busy, !isReading else { return }
        isReading = true
        lastError = nil
        await service.readWheelHeights()
        isReading = false
        noteReadings()

        let wheels = Array(service.readings.prefix(4))
        if wheels.count == 4, wheels.allSatisfy({ $0.value != nil }) {
            lastGoodRead = Date()
        } else {
            lastError = service.statusLine
        }
    }

    /// Every `fetch` creates new `HeightReading` values. A changed first id plus
    /// four non-nil values therefore proves that the module just answered a
    /// complete read, even when that read happened inside Slam/Normal.
    private func noteReadings() {
        guard let id = service.readings.first?.id else { return }
        guard id != lastReadingsID else { return }
        lastReadingsID = id

        let wheels = Array(service.readings.prefix(4))
        guard wheels.count == 4, wheels.allSatisfy({ $0.value != nil }) else { return }
        lastGoodRead = Date()
    }
}

import Combine
import Foundation
import WatchKit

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

    // MARK: Settings

    /// Scan automatically when the app opens. Off means the user starts the
    /// connection from the settings sheet (for example to save watch battery).
    @Published var autoConnect: Bool {
        didSet {
            UserDefaults.standard.set(autoConnect, forKey: DefaultsKey.autoConnect)
            if autoConnect {
                paused = false
            }
            if !autoConnect && !transport.ready {
                transport.stopScan()
                lastScanAt = nil
            }
        }
    }

    /// Try the adapter used last time before any other OBDeleven in range.
    @Published var rememberAdapter: Bool {
        didSet {
            UserDefaults.standard.set(rememberAdapter, forKey: DefaultsKey.rememberAdapter)
        }
    }

    /// Success/failure taps for moves and the level switch.
    @Published var hapticsEnabled: Bool {
        didSet {
            UserDefaults.standard.set(hapticsEnabled, forKey: DefaultsKey.haptics)
        }
    }

    /// Automatic 2 s height polling. Off keeps the last values on screen but
    /// stops all `22` traffic; "Läs höjder nu" still works.
    @Published var heightUpdates: Bool {
        didSet {
            UserDefaults.standard.set(heightUpdates, forKey: DefaultsKey.heightUpdates)
        }
    }

    @Published private(set) var lastAdapterName: String

    /// True after "Koppla från" until the user connects again, so auto-connect
    /// does not immediately grab the adapter back from the phone. Persisted so
    /// a suspended/relaunched watch app keeps respecting the disconnect.
    @Published private(set) var paused = false {
        didSet {
            UserDefaults.standard.set(paused, forKey: DefaultsKey.paused)
        }
    }

    /// True while the user has asked for a connection in this app session,
    /// even if automatic scanning is turned off.
    @Published private var manualConnectRequested = false

    private var loopTask: Task<Void, Never>?
    private var lastScanAt: Date?
    private var lastConnectAt: Date?
    private var lastECUAttemptAt: Date?
    private var lastAttemptedDevice: UUID?
    private var attemptingDeviceID: UUID?
    private var attemptingDeviceName: String?
    private var lastReadingsID: UUID?
    /// Scan radio is on for 8 s, then off for 12 s. Keeping the central scanning
    /// forever is a needless battery/heat load when no adapter is in range.
    private var scanStartedAt: Date?
    private var readInFlight = false

    private enum DefaultsKey {
        static let autoConnect = "watch.autoConnect"
        static let rememberAdapter = "watch.rememberAdapter"
        static let haptics = "watch.haptics"
        static let heightUpdates = "watch.heightUpdates"
        static let paused = "watch.paused"
        static let lastAdapterID = "watch.lastAdapterID"
        static let lastAdapterName = "watch.lastAdapterName"
    }

    init(transport: OBDelevenTransport, service: LevelControlService) {
        let defaults = UserDefaults.standard
        self.transport = transport
        self.service = service
        self.autoConnect = defaults.object(forKey: DefaultsKey.autoConnect) as? Bool ?? true
        self.rememberAdapter = defaults.object(forKey: DefaultsKey.rememberAdapter) as? Bool ?? true
        self.hapticsEnabled = defaults.object(forKey: DefaultsKey.haptics) as? Bool ?? true
        self.heightUpdates = defaults.object(forKey: DefaultsKey.heightUpdates) as? Bool ?? true
        self.lastAdapterName = defaults.string(forKey: DefaultsKey.lastAdapterName) ?? ""
        self.paused = defaults.bool(forKey: DefaultsKey.paused)
    }

    var isConnectionAllowed: Bool {
        !paused && (autoConnect || manualConnectRequested)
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
        scanStartedAt = nil
        transport.stopScan()
    }

    /// Header refresh button: read if connected, open the ECU if only BLE is up,
    /// otherwise start a fresh scan. A manual tap also works when automatic
    /// scanning is turned off.
    func retry() {
        paused = false
        manualConnectRequested = true
        if loopTask == nil { start() }
        if transport.ready {
            if service.ecuOpen {
                Task { await self.readOnce() }
            } else {
                Task { await self.connectECU() }
            }
        } else {
            lastScanAt = nil
            lastConnectAt = nil
            lastAttemptedDevice = nil
            scanStartedAt = nil
            transport.startScan()
            scanStartedAt = Date()
        }
    }

    /// Settings "Anslut": bypass the auto-connect setting once and retry now.
    func connectNow() {
        paused = false
        manualConnectRequested = true
        if loopTask == nil { start() }
        lastScanAt = nil
        lastConnectAt = nil
        lastECUAttemptAt = nil
        lastAttemptedDevice = nil
        scanStartedAt = nil
        lastError = nil
        notice = nil

        if transport.ready {
            if service.ecuOpen {
                Task { await self.readOnce() }
            } else {
                Task { await self.connectECU() }
            }
        } else {
            transport.startScan()
            scanStartedAt = Date()
        }
    }

    /// Settings "Koppla från": release the adapter so the phone app can use it.
    func disconnect() {
        guard !service.busy else { return }
        paused = true
        manualConnectRequested = false
        scanStartedAt = nil
        transport.stopScan()
        transport.disconnect()
        lastGoodRead = nil
        lastReadingsID = nil
        notice = nil
        lastError = nil
    }

    func slam() async {
        guard service.ecuOpen, !service.busy else { return }
        notice = nil
        lastError = nil
        await service.slam()
        notice = service.statusLine
        noteReadings()
        playHaptic(service.statusLine.contains("Slam klar") ? .success : .failure)
    }

    func normal() async {
        guard service.ecuOpen, !service.busy else { return }
        notice = nil
        lastError = nil
        await service.normalLevel()
        notice = service.statusLine
        noteReadings()

        if service.statusLine.contains("normalhöjd nådd") {
            playHaptic(.success)
        } else if service.statusLine.contains("INTE klar")
                    || service.statusLine.contains("kunde inte")
                    || service.statusLine.contains("nekades")
                    || service.statusLine.contains("saknar") {
            playHaptic(.failure)
        } else {
            playHaptic(.click)
        }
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
        playHaptic(service.levelControlEnabled == on ? .success : .failure)
    }

    /// Saves the current four heights as the target Normal aims for. Needed on
    /// a fresh watch install, or after suspension work, before the first HÖJ.
    func saveNormalHeight() async {
        guard service.ecuOpen, !service.busy else { return }
        lastError = nil
        await service.saveNormalHeight()
        notice = service.statusLine
        noteReadings()
        playHaptic(service.statusLine.contains("sparad") ? .success : .failure)
    }

    // MARK: - Connection loop

    private func tick() async {
        // Slam/Normal read the heights themselves every couple of seconds.
        // Pick those values up even while `busy` blocks our own polling.
        noteReadings()

        // Remember the adapter only once the connection actually came up.
        if transport.ready, let id = attemptingDeviceID {
            rememberConnectedAdapter(id: id,
                                    name: attemptingDeviceName ?? transport.connectedName)
            attemptingDeviceID = nil
            attemptingDeviceName = nil
        }

        guard transport.ready else {
            if service.ecuOpen { service.handleDisconnect() }
            if lastGoodRead != nil { lastGoodRead = nil }
            if notice != nil { notice = nil }
            if lastError != nil { lastError = nil }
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

        guard !service.busy, heightUpdates else { return }
        await readOnce()
    }

    private func connectWhenPossible() {
        guard !transport.ready else { return }
        guard !paused else { return }
        guard autoConnect || manualConnectRequested else { return }

        if transport.devices.isEmpty {
            let now = Date()
            if let scanStartedAt {
                if now.timeIntervalSince(scanStartedAt) >= 8 {
                    transport.stopScan()
                    self.scanStartedAt = nil
                    lastScanAt = now
                }
            } else if lastScanAt == nil || now.timeIntervalSince(lastScanAt!) >= 12 {
                lastScanAt = now
                self.scanStartedAt = now
                transport.startScan()
            }
            return
        }

        scanStartedAt = nil
        let preferred = preferredDeviceID
        let device = transport.devices.first(where: { $0.id == preferred })
            ?? transport.devices.first {
                $0.name.localizedCaseInsensitiveContains("obdeleven")
            }
            ?? transport.devices[0]

        let now = Date()
        if lastAttemptedDevice == device.id,
           let lastConnectAt,
           now.timeIntervalSince(lastConnectAt) < 8 {
            return
        }
        lastAttemptedDevice = device.id
        attemptingDeviceID = device.id
        attemptingDeviceName = device.name
        lastConnectAt = now
        transport.connect(device.id)
    }

    private var preferredDeviceID: UUID? {
        guard rememberAdapter,
              let raw = UserDefaults.standard.string(forKey: DefaultsKey.lastAdapterID) else {
            return nil
        }
        return UUID(uuidString: raw)
    }

    private func rememberConnectedAdapter(id: UUID, name: String) {
        let defaults = UserDefaults.standard
        defaults.set(id.uuidString, forKey: DefaultsKey.lastAdapterID)
        defaults.set(name, forKey: DefaultsKey.lastAdapterName)
        lastAdapterName = name
    }

    private func playHaptic(_ type: WKHapticType) {
        guard hapticsEnabled else { return }
        WKInterfaceDevice.current().play(type)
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
        guard transport.ready, service.ecuOpen, !service.busy, !readInFlight else { return }
        readInFlight = true
        let previousID = service.readings.first?.id
        await service.readWheelHeightsSilently()
        readInFlight = false

        // A skipped read (because a routine took the ECU) leaves the IDs alone.
        // Do not promote old numbers to "live" in that case.
        guard service.readings.first?.id != previousID else { return }

        let wheels = Array(service.readings.prefix(4))
        if wheels.count == 4, wheels.allSatisfy({ $0.value != nil }) {
            lastGoodRead = Date()
            if lastError != nil { lastError = nil }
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

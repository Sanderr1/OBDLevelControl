import Combine
import Foundation
import WatchKit

/// Owns the watch's BLE/ECU connection loop.
///
/// The loop is deliberately small: find the adapter, open module 34, then read
/// the four heights every two seconds. It never reads while Slam/Normal owns the
/// ECU, because a second UDS request in the middle of a basic setting would
/// corrupt the sequence.
///
/// B30 adds three things that matter on a battery-powered watch: the radio is
/// released after a grace period when the app is inactive, scan/poll intervals
/// back off while there is nothing to read, and a heartbeat makes it possible to
/// tell "watchOS suspended us" from "the watch lost power mid-routine".
@MainActor
final class WatchSession: ObservableObject {
    let transport: OBDelevenTransport
    let service: LevelControlService

    /// Result of the last Slam/Normal, kept visible until the next move.
    @Published private(set) var notice: String?
    /// Last polling error. It is cleared by the next complete read.
    @Published private(set) var lastError: String?
    /// True while a level on/off routine is on the wire. The toggle is disabled
    /// instead of showing the requested value as if it were confirmed.
    @Published private(set) var levelSwitching = false
    /// True when the previous watch session stopped writing heartbeats without
    /// a clean disconnect. This is the evidence needed to diagnose the watch
    /// powering itself off.
    @Published private(set) var previousSessionUnexpected = false
    /// Small persistent event log. The watch has no diagnostics screen; the most
    /// recent lines are shown in Settings and survive a restart.
    @Published private(set) var diagnostics: [String] = []

    // MARK: Settings

    /// Scan automatically when the app opens. Off means the user starts the
    /// connection from the settings sheet (for example to save watch battery).
    @Published var autoConnect: Bool {
        didSet {
            UserDefaults.standard.set(autoConnect, forKey: DefaultsKey.autoConnect)
            if autoConnect {
                paused = false
                if loopTask == nil { start() }
            }
            if !autoConnect && !transport.ready {
                transport.stopScan()
                scanStartedAt = nil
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
    private var heartbeatTask: Task<Void, Never>?
    private var idleTask: Task<Void, Never>?
    private var busyCancellable: AnyCancellable?
    private var lastScanAt: Date?
    private var lastConnectAt: Date?
    private var lastECUAttemptAt: Date?
    private var lastAttemptedDevice: UUID?
    private var attemptingDeviceID: UUID?
    private var attemptingDeviceName: String?
    /// Scan radio is on for 8 s, then off for a growing gap. Keeping the
    /// central scanning forever is a needless battery/heat load when no adapter
    /// is in range.
    private var scanStartedAt: Date?
    private var nextScanGap: TimeInterval = 12
    private var ecuFailures = 0
    private var readInFlight = false
    private var backgroundedAt: Date?
    private var lastHeartbeatAt: Date?

    private enum DefaultsKey {
        static let autoConnect = "watch.autoConnect"
        static let rememberAdapter = "watch.rememberAdapter"
        static let haptics = "watch.haptics"
        static let heightUpdates = "watch.heightUpdates"
        static let paused = "watch.paused"
        static let lastAdapterID = "watch.lastAdapterID"
        static let lastAdapterName = "watch.lastAdapterName"
        static let sessionActive = "watch.session.active.v1"
        static let heartbeat = "watch.session.heartbeat.v1"
        static let diagnostics = "watch.diagnostics.v1"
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
        self.diagnostics = Array((defaults.stringArray(forKey: DefaultsKey.diagnostics) ?? []).suffix(40))

        // If the previous process was still marked active and its last
        // heartbeat is old, it was killed, crashed or lost power instead of
        // finishing the session. A routine may therefore have been interrupted.
        let wasActive = defaults.bool(forKey: DefaultsKey.sessionActive)
        let beat = defaults.object(forKey: DefaultsKey.heartbeat) as? Date
        let stale = beat.map { Date().timeIntervalSince($0) > 60 } ?? true
        self.previousSessionUnexpected = wasActive && stale

        if previousSessionUnexpected {
            addDiagnostic("förra sessionen avslutades oväntat – kontrollera bilen om en rörelse pågick")
        }
        // Any routine journal left on disk is the phone's job; this only
        // records that the watch itself did not finish cleanly.
        defaults.set(false, forKey: DefaultsKey.sessionActive)

        // A routine started from the watch can finish after the wrist went
        // down. Release the adapter as soon as it does instead of keeping BLE
        // for the rest of the suspension.
        busyCancellable = service.$busy
            .removeDuplicates()
            .sink { [weak self] busy in
                guard let self, !busy, self.loopTask == nil else { return }
                self.scheduleIdleDisconnect()
            }
    }

    var isConnectionAllowed: Bool {
        !paused && (autoConnect || manualConnectRequested)
    }

    func start() {
        let leftBackgroundAt = backgroundedAt
        idleTask?.cancel()
        idleTask = nil
        backgroundedAt = nil
        beginHeartbeat()

        // If watchOS suspended the idle task, the connection is still open from
        // the previous foreground visit. Drop it before scanning again so the
        // phone can use the adapter while the watch was away.
        if let leftBackgroundAt,
           Date().timeIntervalSince(leftBackgroundAt) > 20,
           !service.busy, !service.canStop {
            transport.disconnect()
            service.handleDisconnect()
            addDiagnostic("BLE släppt efter inaktivitet")
        }

        guard loopTask == nil else { return }
        loopTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                await self.tick()
                if Task.isCancelled { break }
                try? await Task.sleep(nanoseconds: self.pollDelay())
            }
        }
    }

    func stop() {
        loopTask?.cancel()
        loopTask = nil
        scanStartedAt = nil
        transport.stopScan()
        backgroundedAt = Date()

        if service.busy || service.canStop {
            // Never cut the radio in the middle of a basic setting. The busy
            // observer schedules the disconnect as soon as the routine ends.
            addDiagnostic("inaktiv med rörelse igång – BLE hålls till den är klar")
            return
        }
        markSessionStopped()
        scheduleIdleDisconnect()
    }

    /// Header refresh button: read if connected, open the ECU if only BLE is up,
    /// otherwise start a fresh scan. A manual tap also works when automatic
    /// scanning is turned off.
    func retry() {
        paused = false
        manualConnectRequested = true
        if loopTask == nil { start() }
        lastError = nil
        if transport.ready {
            if service.ecuOpen {
                Task { await self.readOnce() }
            } else {
                Task { await self.connectECU() }
            }
        } else {
            lastScanAt = nil
            lastConnectAt = nil
            lastECUAttemptAt = nil
            lastAttemptedDevice = nil
            scanStartedAt = nil
            nextScanGap = 12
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
        nextScanGap = 12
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

    /// Settings "Läs höjder nu": one read without changing the connection.
    func readNow() {
        if !transport.ready {
            connectNow()
            return
        }
        if !service.ecuOpen {
            Task { await self.connectECU() }
            return
        }
        Task { await self.readOnce() }
    }

    /// Settings "Koppla från": release the adapter so the phone app can use it.
    func disconnect() {
        guard !service.busy else { return }
        paused = true
        manualConnectRequested = false
        scanStartedAt = nil
        transport.stopScan()
        transport.disconnect()
        service.handleDisconnect()
        notice = nil
        lastError = nil
        addDiagnostic("frånkopplad av användaren")
    }

    func slam(confirmNormalHeight: Bool) async {
        guard service.ecuOpen, !service.busy else { return }
        notice = nil
        lastError = nil
        if confirmNormalHeight {
            await service.slamConfirmingNormalHeight()
        } else {
            await service.slam()
        }
        notice = service.statusLine
        addDiagnostic("Slam: " + service.statusLine)
        playHaptic(service.statusLine.contains("Slam klar") ? .success : .failure)
    }

    func normal() async {
        guard service.ecuOpen, !service.busy else { return }
        notice = nil
        lastError = nil
        await service.normalLevel()
        notice = service.statusLine
        addDiagnostic("Normal: " + service.statusLine)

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
    /// follows the service's own belief and rolls back to unknown if the
    /// routine fails.
    func setLevelControl(_ on: Bool) async {
        guard service.ecuOpen, !service.busy, !levelSwitching else { return }
        levelSwitching = true
        defer { levelSwitching = false }
        notice = nil
        lastError = nil
        await service.setLevelControl(on)
        notice = service.statusLine
        addDiagnostic("nivåreglering \(on ? "på" : "av"): " + levelStateText)
        playHaptic(service.levelControlState == (on ? .on : .off) ? .success : .failure)
    }

    /// Saves the current four heights as the target Normal aims for. Needed on
    /// a fresh watch install, or after suspension work, before the first HÖJ.
    func saveNormalHeight() async {
        guard service.ecuOpen, !service.busy else { return }
        lastError = nil
        await service.saveNormalHeight()
        notice = service.statusLine
        addDiagnostic("normalhöjd: " + service.statusLine)
        playHaptic(service.statusLine.contains("sparad") ? .success : .failure)
    }

    func clearDiagnostics() {
        diagnostics = []
        previousSessionUnexpected = false
        UserDefaults.standard.removeObject(forKey: DefaultsKey.diagnostics)
    }

    // MARK: - Connection loop

    private func tick() async {
        // Remember the adapter only once the connection actually came up.
        if transport.ready, let id = attemptingDeviceID {
            rememberConnectedAdapter(id: id,
                                    name: attemptingDeviceName ?? transport.connectedName)
            attemptingDeviceID = nil
            attemptingDeviceName = nil
            ecuFailures = 0
            addDiagnostic("ansluten: " + (attemptingDeviceName ?? transport.connectedName))
        }

        guard transport.ready else {
            if service.ecuOpen { service.handleDisconnect() }
            if lastError != nil { lastError = nil }
            connectWhenPossible()
            return
        }

        guard service.ecuOpen else {
            guard !service.busy else { return }
            let now = Date()
            if lastECUAttemptAt == nil
                || now.timeIntervalSince(lastECUAttemptAt!) > ecuRetryInterval {
                await connectECU()
            }
            return
        }

        guard !service.busy, heightUpdates else { return }
        await readOnce()
    }

    /// 2 s normally, 4 s after three failed passes and 8 s after six. A missing
    /// module must not cost the same radio time as a working one.
    private func pollDelay() -> UInt64 {
        if transport.ready, service.ecuOpen, heightUpdates {
            if service.readFailureStreak >= 6 { return 8_000_000_000 }
            if service.readFailureStreak >= 3 { return 4_000_000_000 }
        }
        return 2_000_000_000
    }

    private var ecuRetryInterval: TimeInterval {
        switch ecuFailures {
        case 0: return 10
        case 1: return 15
        case 2: return 30
        default: return 60
        }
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
                    // 12 s -> 18 -> 27 -> 40 -> 60 s between windows.
                    nextScanGap = min(max(12, nextScanGap * 1.6), 60)
                }
            } else if lastScanAt == nil || now.timeIntervalSince(lastScanAt!) >= nextScanGap {
                lastScanAt = now
                self.scanStartedAt = now
                transport.startScan()
            }
            return
        }

        scanStartedAt = nil
        nextScanGap = 12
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
        if service.ecuOpen {
            ecuFailures = 0
            notice = nil
            lastError = nil
        } else {
            ecuFailures += 1
            lastError = service.statusLine
            if ecuFailures <= 3 {
                addDiagnostic("modul 34: " + service.statusLine)
            }
        }
    }

    private func readOnce() async {
        guard transport.ready, service.ecuOpen, !service.busy, !readInFlight else { return }
        readInFlight = true
        let before = service.lastGoodReadAt
        let ok = await service.readWheelHeightsSilently()
        readInFlight = false

        if ok, service.lastGoodReadAt != before {
            if service.readFailureStreak > 0 {
                addDiagnostic("höjder svarar igen")
            }
            if lastError != nil { lastError = nil }
        } else if !ok {
            let streak = service.readFailureStreak
            if streak == 3 || streak == 6 || streak == 12 {
                lastError = "Höjder svarar inte (\(streak) försök)"
                addDiagnostic(lastError ?? "höjder svarar inte")
            }
        }
    }

    // MARK: - Session health

    private func beginHeartbeat() {
        let defaults = UserDefaults.standard
        defaults.set(true, forKey: DefaultsKey.sessionActive)
        defaults.set(Date(), forKey: DefaultsKey.heartbeat)
        lastHeartbeatAt = Date()
        heartbeatTask?.cancel()
        heartbeatTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                if Task.isCancelled { break }
                UserDefaults.standard.set(Date(), forKey: DefaultsKey.heartbeat)
                self?.lastHeartbeatAt = Date()
            }
        }
    }

    private func markSessionStopped() {
        heartbeatTask?.cancel()
        heartbeatTask = nil
        UserDefaults.standard.set(false, forKey: DefaultsKey.sessionActive)
        UserDefaults.standard.set(Date(), forKey: DefaultsKey.heartbeat)
    }

    private func scheduleIdleDisconnect() {
        idleTask?.cancel()
        idleTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            guard !Task.isCancelled, let self else { return }
            self.idleDisconnectIfNeeded()
        }
    }

    private func idleDisconnectIfNeeded() {
        guard loopTask == nil, !service.busy, !service.canStop else { return }
        let wasConnected = transport.ready
        transport.disconnect()
        if service.ecuOpen { service.handleDisconnect() }
        if wasConnected { addDiagnostic("BLE släppt efter 20 s inaktivitet") }
        lastError = nil
    }

    private var levelStateText: String {
        switch service.levelControlState {
        case .on: return "på"
        case .off: return "av"
        case .unknown: return "okänt"
        }
    }

    private func addDiagnostic(_ text: String) {
        let parts = Calendar.current.dateComponents([.hour, .minute, .second], from: Date())
        let stamp = String(format: "%02d:%02d:%02d",
                           parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0)
        diagnostics.append("\(stamp) \(text)")
        if diagnostics.count > 40 {
            diagnostics.removeFirst(diagnostics.count - 40)
        }
        UserDefaults.standard.set(diagnostics, forKey: DefaultsKey.diagnostics)
    }
}

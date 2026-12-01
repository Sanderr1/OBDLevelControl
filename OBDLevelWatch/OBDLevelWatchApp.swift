import SwiftUI

/// The watch is its own controller: it talks directly to the OBDeleven
/// adapter over BLE and does not need the iPhone app to be running.
@main
@MainActor
struct OBDLevelWatchApp: App {
    @StateObject private var session: WatchSession

    init() {
        let transport = OBDelevenTransport()
        let service = LevelControlService(transport: transport)
        _session = StateObject(wrappedValue: WatchSession(transport: transport,
                                                          service: service))
    }

    var body: some Scene {
        WindowGroup {
            WatchContentView()
                .environmentObject(session)
                .environmentObject(session.transport)
                .environmentObject(session.service)
        }
    }
}

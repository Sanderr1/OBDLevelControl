import SwiftUI

@main
struct OBDLevelApp: App {
    @StateObject private var transport: OBDelevenTransport
    @StateObject private var service: LevelControlService
    @StateObject private var demo: DemoModel
    @StateObject private var siri: SiriCoordinator

    init() {
        let t = OBDelevenTransport()
        let s = LevelControlService(transport: t)
        let d = DemoModel()
        _transport = StateObject(wrappedValue: t)
        _service = StateObject(wrappedValue: s)
        _demo = StateObject(wrappedValue: d)
        _siri = StateObject(wrappedValue: SiriCoordinator(transport: t,
                                                          service: s,
                                                          demo: d))
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(transport)
                .environmentObject(service)
                .environmentObject(demo)
                .environmentObject(siri)
        }
    }
}

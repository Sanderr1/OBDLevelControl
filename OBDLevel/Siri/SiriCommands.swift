import AppIntents
import Foundation

/// A command Siri can queue for the iPhone app.
///
/// The intents only write this value. The ECU must be opened and module 34
/// verified in the foreground before anything is allowed to move the car.
enum SiriCommand: String {
    case slam
    case levelOn

    var displayText: String {
        switch self {
        case .slam: return "sänk bilen"
        case .levelOn: return "sätt på nivåregleringen"
        }
    }
}

enum SiriPendingCommand {
    /// Read by `SiriCoordinator` when the app becomes active. Kept in
    /// UserDefaults so a cold launch from Siri does not lose the command.
    static let key = "siri.pendingCommand"
    static let stampKey = "siri.pendingCommand.at"
    /// A command is an intent to act now, not a stored setting. An old "slam"
    /// must never fire when the app is opened hours later.
    static let maxAge: TimeInterval = 90

    static func store(_ command: SiriCommand) {
        UserDefaults.standard.set(command.rawValue, forKey: key)
        UserDefaults.standard.set(Date(), forKey: stampKey)
    }

    static func loadEntry() -> (command: SiriCommand, storedAt: Date)? {
        guard let raw = UserDefaults.standard.string(forKey: key),
              let command = SiriCommand(rawValue: raw) else { return nil }
        let storedAt = UserDefaults.standard.object(forKey: stampKey) as? Date ?? .distantPast
        return (command, storedAt)
    }

    static func load() -> SiriCommand? {
        loadEntry()?.command
    }

    static func isExpired(_ storedAt: Date) -> Bool {
        Date().timeIntervalSince(storedAt) > maxAge
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
        UserDefaults.standard.removeObject(forKey: stampKey)
    }
}

extension Notification.Name {
    /// Posted after an App Intent writes `siri.pendingCommand`, so an app that
    /// is already in the foreground reacts without being relaunched.
    static let siriCommandQueued = Notification.Name("siri.command.queued")
}

// MARK: - Intents

struct SlamCarIntent: AppIntent {
    static let title: LocalizedStringResource = "Sänk bilen"
    static let description = IntentDescription(
        "Öppnar Level och sänker bilen när du har bekräftat i appen."
    )
    static var openAppWhenRun: Bool { true }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        SiriPendingCommand.store(.slam)
        NotificationCenter.default.post(name: .siriCommandQueued, object: nil)
        return .result(dialog: "Öppnar Level. Bekräfta sänkningen i appen.")
    }
}

struct LevelControlOnIntent: AppIntent {
    static let title: LocalizedStringResource = "Sätt på nivåregleringen"
    static let description = IntentDescription(
        "Öppnar Level, verifierar modul 34 och slår på nivåregleringen."
    )
    static var openAppWhenRun: Bool { true }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        SiriPendingCommand.store(.levelOn)
        NotificationCenter.default.post(name: .siriCommandQueued, object: nil)
        return .result(dialog: "Öppnar Level och slår på nivåregleringen.")
    }
}

// MARK: - Shortcuts

/// App Shortcuts are discovered automatically; no Shortcuts app setup needed.
/// Every phrase must contain `\(.applicationName)`.
struct OBDLevelShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: SlamCarIntent(),
            phrases: [
                "Sänk bilen med \(.applicationName)",
                "Sänk bilen i \(.applicationName)",
                "Sänk bilen \(.applicationName)",
                "Lufta bilen med \(.applicationName)"
            ],
            shortTitle: "Sänk bilen",
            systemImageName: "arrow.down.circle"
        )
        AppShortcut(
            intent: LevelControlOnIntent(),
            phrases: [
                "Sätt på nivåregleringen med \(.applicationName)",
                "Slå på nivåreglering i \(.applicationName)",
                "Sätt på nivåregleringen i \(.applicationName)",
                "Aktivera nivåregleringen med \(.applicationName)"
            ],
            shortTitle: "Nivåreglering på",
            systemImageName: "car.circle"
        )
    }
}

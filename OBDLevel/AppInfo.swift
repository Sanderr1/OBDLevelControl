import Foundation

/// Stamp shown in Diagnostik and the watch settings. The point is to tell two
/// installs apart from one screenshot: it has happened that an old .ipa was
/// sideloaded, and the only visible difference was rows that were missing.
///
/// B30 reads the stamp from the bundle instead of a hand-bumped string. Bumping
/// `CURRENT_PROJECT_VERSION` in project.yml now updates the phone, the watch
/// and the exported diagnostics without another edit here.
enum AppInfo {
    static var build: String {
        let number = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        return "B" + ((number?.isEmpty == false) ? number! : "?")
    }

    /// Same build number on both targets, but the platform makes a screenshot
    /// unambiguous when the phone and watch apps are installed side by side.
    static var stamp: String {
        #if os(watchOS)
        return "\(build) · watchOS"
        #else
        return "\(build) · iOS"
        #endif
    }
}

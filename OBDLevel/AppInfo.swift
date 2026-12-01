import Foundation

/// Hand-bumped stamp shown in Diagnostik and the watch settings. The point is to
/// tell two installs apart from one screenshot: it has happened that an old .ipa
/// was sideloaded, and the only visible difference was rows that were missing.
enum AppInfo {
    static let build = "B29"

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

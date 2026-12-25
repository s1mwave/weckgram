import Foundation

/// Where the app keeps its data when its signature has no app group. An IPA signed again on installation often loses
/// `group.<bundle id>`: Telegram then has neither a shared directory nor a shared keychain group and cannot start.
/// The extensions do not reach the app's own directory, so without the group they take their existing early exit.
public enum WeckAppContainer {
    /// The app's own directory that replaces the group's, or nil when the group is available. Once it holds accounts it
    /// stays in use, so that a later signature with the group does not log the user out. Main app only.
    public static func privateUrl(baseAppBundleId: String) -> URL? {
        guard let supportUrl = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let url = supportUrl.appendingPathComponent("Weckgram", isDirectory: true)
        if FileManager.default.fileExists(atPath: url.appendingPathComponent("telegram-data/accounts-metadata").path) {
            return url
        }
        if FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.\(baseAppBundleId)") != nil {
            return nil
        }
        return url
    }
}

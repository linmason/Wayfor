import Foundation

/// Paths in the App Group container that the app and the widget extension share.
/// The group ID comes from `WFAppGroup` in each target's Info.plist, set from `WF_APP_GROUP`
/// in Config/Base.xcconfig.
nonisolated enum AppGroup {
    static var identifier: String {
        Bundle.main.object(forInfoDictionaryKey: "WFAppGroup") as? String ?? ""
    }

    /// The shared container, or nil when the App Group entitlement isn't in effect.
    static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
    }

    static var isAvailable: Bool { containerURL != nil }

    /// Junction images, `Images/<packSHA>/<leg>-<DP>-<variant>.png` (spec §6.3).
    static var imagesURL: URL? {
        containerURL?.appending(path: "Images", directoryHint: .isDirectory)
    }

    /// Images and probe files for the week-1 spike.
    static var spikeURL: URL? {
        containerURL?.appending(path: "Spike", directoryHint: .isDirectory)
    }
}

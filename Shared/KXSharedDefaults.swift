// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Preferences shared by the main app and the status bar monitor
/// (port of SharedPrefrenceManager / LemonSuiteUserDefaults).
/// Both processes read and write the main app's preference domain `org.koix.cleaner`.
enum KXSharedDefaults {
    static var store: UserDefaults {
        if Bundle.main.bundleIdentifier == KXConstants.mainBundleID { return .standard }
        return UserDefaults(suiteName: KXConstants.mainBundleID) ?? .standard
    }

    static func bool(_ key: String, default value: Bool = false) -> Bool {
        store.object(forKey: key) == nil ? value : store.bool(forKey: key)
    }
    static func set(_ value: Bool, _ key: String) { store.set(value, forKey: key) }

    static func integer(_ key: String, default value: Int = 0) -> Int {
        store.object(forKey: key) == nil ? value : store.integer(forKey: key)
    }
    static func set(_ value: Int, _ key: String) { store.set(value, forKey: key) }

    static func string(_ key: String) -> String? { store.string(forKey: key) }
    static func set(_ value: String?, _ key: String) { store.set(value, forKey: key) }

    static func object(_ key: String) -> Any? { store.object(forKey: key) }
    static func setObject(_ value: Any?, _ key: String) { store.set(value, forKey: key) }

    /// Post a distributed notification to the other process.
    static func post(_ name: String, userInfo: [String: Any]? = nil) {
        DistributedNotificationCenter.default().postNotificationName(
            Notification.Name(name), object: nil, userInfo: userInfo, deliverImmediately: true)
    }
}

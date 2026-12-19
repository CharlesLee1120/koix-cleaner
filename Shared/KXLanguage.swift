// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// App language handling (port of KXCoreFunction LanguageHelper).
///
/// The user may pick a language in Preferences ("zh-Hans" or "en"); otherwise
/// the system language decides. Strings live in per-module tables:
/// `KoiXCleaner/Resources/<lang>.lproj/<Table>.strings`.
enum KXLanguage {
    static let userDefaultsKey = "user_defaults_language_key"
    static let mainAppBundleID = "org.koix.cleaner"

    /// Language chosen by the user ("zh-Hans" / "en"), or nil to follow the system.
    /// The monitor reads the main app's preference domain so both stay in sync.
    static var userLanguage: String? {
        get {
            if Bundle.main.bundleIdentifier == mainAppBundleID {
                return UserDefaults.standard.string(forKey: userDefaultsKey)
            }
            CFPreferencesAppSynchronize(mainAppBundleID as CFString)
            return CFPreferencesCopyAppValue(userDefaultsKey as CFString, mainAppBundleID as CFString) as? String
        }
        set {
            if Bundle.main.bundleIdentifier == mainAppBundleID {
                UserDefaults.standard.set(newValue, forKey: userDefaultsKey)
            } else {
                CFPreferencesSetAppValue(userDefaultsKey as CFString, newValue as CFString?, mainAppBundleID as CFString)
                CFPreferencesAppSynchronize(mainAppBundleID as CFString)
            }
            cachedBundle = nil
        }
    }

    /// Resolved lproj name: "zh-Hans" or "en".
    static var current: String {
        if let lang = userLanguage, !lang.isEmpty {
            return lang.hasPrefix("zh") ? "zh-Hans" : "en"
        }
        let preferred = Locale.preferredLanguages.first ?? "en"
        return preferred.hasPrefix("zh") ? "zh-Hans" : "en"
    }

    static var isChinese: Bool { current == "zh-Hans" }

    private nonisolated(unsafe) static var cachedBundle: (String, Bundle)?

    /// Bundle for the resolved language's lproj (falls back to main bundle).
    static var bundle: Bundle {
        let lang = current
        if let cached = cachedBundle, cached.0 == lang { return cached.1 }
        let resolved = Bundle.main.path(forResource: lang, ofType: "lproj").flatMap(Bundle.init(path:)) ?? .main
        cachedBundle = (lang, resolved)
        return resolved
    }
}

/// Pick the Chinese or English text depending on the current app language.
func KXText(_ zh: String, _ en: String) -> String {
    KXLanguage.isChinese ? zh : en
}

/// Look up `key` in the given strings table for the current app language.
/// Most original keys are the Chinese text itself, so a missing entry still reads well.
func KXL(_ key: String, _ table: String = "Localizable") -> String {
    let value = KXLanguage.bundle.localizedString(forKey: key, value: "\u{1}", table: table)
    if value != "\u{1}" { return value }
    return Bundle.main.localizedString(forKey: key, value: key, table: table)
}

/// Same as `KXL` followed by `String(format:)`.
func KXLF(_ key: String, _ table: String = "Localizable", _ args: CVarArg...) -> String {
    String(format: KXL(key, table), arguments: args)
}

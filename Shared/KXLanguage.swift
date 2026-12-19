// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// App language handling.
///
/// The user may pick a language in Preferences ("zh-Hans", "zh-Hant" or "en");
/// otherwise the system language decides. Strings live in per-module tables:
/// `KoiXCleaner/Resources/<lang>.lproj/<Table>.strings`.
///
/// zh-Hant is Traditional Chinese as used in Taiwan. Text without a zh-Hant
/// entry falls back to the Simplified Chinese text converted by `KXHant`.
enum KXLanguage {
    static let userDefaultsKey = "user_defaults_language_key"
    static let mainAppBundleID = "org.koix.cleaner"

    static let simplifiedChinese = "zh-Hans"
    static let traditionalChinese = "zh-Hant"
    static let english = "en"

    /// Language chosen by the user ("zh-Hans" / "zh-Hant" / "en"), or nil to follow the system.
    /// The helper reads the main app's preference domain so both stay in sync.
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

    /// Resolved lproj name: "zh-Hans", "zh-Hant" or "en".
    static var current: String {
        if let lang = userLanguage, !lang.isEmpty { return resolve(lang) }
        return resolve(Locale.preferredLanguages.first ?? english)
    }

    /// Maps a language identifier such as "zh-Hant-TW", "zh-TW", "zh-HK" or "en-US" to a supported lproj name.
    static func resolve(_ language: String) -> String {
        let lower = language.lowercased()
        guard lower.hasPrefix("zh") else { return english }
        let traditionalMarkers = ["hant", "-tw", "-hk", "-mo"]
        return traditionalMarkers.contains(where: lower.contains) ? traditionalChinese : simplifiedChinese
    }

    /// True for both Simplified and Traditional Chinese (layout, images, rule files).
    static var isChinese: Bool { current != english }

    /// True for Traditional Chinese (Taiwan).
    static var isTraditionalChinese: Bool { current == traditionalChinese }

    /// Name of a per-language image: `base` plus "_ch", "_tw" or "_en" (e.g. the permission guides).
    static func imageName(_ base: String) -> String {
        switch current {
        case english: return base + "_en"
        case traditionalChinese: return base + "_tw"
        default: return base + "_ch"
        }
    }

    /// Locale for date and number formatting in the app language.
    static var locale: Locale {
        switch current {
        case simplifiedChinese: return Locale(identifier: "zh_CN")
        case traditionalChinese: return Locale(identifier: "zh_TW")
        default: return Locale(identifier: "en_US")
        }
    }

    private nonisolated(unsafe) static var cachedBundle: (String, Bundle)?

    /// Bundle for the resolved language's lproj (falls back to main bundle).
    static var bundle: Bundle {
        let lang = current
        if let cached = cachedBundle, cached.0 == lang { return cached.1 }
        let resolved = lprojBundle(lang) ?? .main
        cachedBundle = (lang, resolved)
        return resolved
    }

    /// The Simplified Chinese lproj, source of the zh-Hant fallback.
    static let simplifiedBundle: Bundle? = lprojBundle(simplifiedChinese)

    private static func lprojBundle(_ lang: String) -> Bundle? {
        Bundle.main.path(forResource: lang, ofType: "lproj").flatMap(Bundle.init(path:))
    }
}

/// Pick the Chinese or English text depending on the current app language.
/// For Traditional Chinese, `zh` is looked up in the zh-Hant `Inline` table
/// (corrections only) and otherwise converted by `KXHant`.
func KXText(_ zh: String, _ en: String) -> String {
    switch KXLanguage.current {
    case KXLanguage.english: return en
    case KXLanguage.traditionalChinese:
        let value = KXLanguage.bundle.localizedString(forKey: zh, value: "\u{1}", table: "Inline")
        return value != "\u{1}" ? value : KXHant.convert(zh)
    default: return zh
    }
}

/// Like `KXText` for text that only exists in Chinese: converted for Traditional Chinese, unchanged otherwise.
func KXZh(_ zh: String) -> String {
    KXLanguage.isTraditionalChinese ? KXText(zh, zh) : zh
}

/// Look up `key` in the given strings table for the current app language.
/// Most keys are the Chinese text itself, so a missing entry still reads well.
func KXL(_ key: String, _ table: String = "Localizable") -> String {
    let value = KXLanguage.bundle.localizedString(forKey: key, value: "\u{1}", table: table)
    if value != "\u{1}" { return value }
    if KXLanguage.isTraditionalChinese {
        let simplified = KXLanguage.simplifiedBundle?.localizedString(forKey: key, value: key, table: table) ?? key
        return KXHant.convert(simplified)
    }
    return Bundle.main.localizedString(forKey: key, value: key, table: table)
}

/// Same as `KXL` followed by `String(format:)`.
func KXLF(_ key: String, _ table: String = "Localizable", _ args: CVarArg...) -> String {
    String(format: KXL(key, table), arguments: args)
}

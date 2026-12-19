// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// App language handling.
///
/// The user may pick a language in Preferences; otherwise the system language
/// decides. Strings live in per-module tables:
/// `<target>/Resources/<lang>.lproj/<Table>.strings`.
///
/// Fallbacks when a table has no entry for a key:
/// - zh-Hans: the key itself (most keys are the Simplified Chinese text).
/// - zh-Hant: the Simplified Chinese text converted by `KXHant` (Taiwan usage).
/// - Any other language: the English table, then the key.
///
/// Inline `KXText(zh, en)` strings are looked up, keyed by `zh`, in the current
/// language's `Inline.strings`; without an entry they fall back the same way.
///
/// Adding a language: add it to `supported`, to the Preferences language menu and
/// to the project's knownRegions, then provide its `<lang>.lproj` tables
/// (translate from en.lproj, which is the most complete set) and an `Inline.strings`
/// generated with `swift Scripts/inline-strings.swift update <lang>`.
enum KXLanguage {
    static let userDefaultsKey = "user_defaults_language_key"
    static let mainAppBundleID = "org.koix.cleaner"

    static let simplifiedChinese = "zh-Hans"
    static let traditionalChinese = "zh-Hant"
    static let english = "en"

    /// lproj names the app ships, in no particular order.
    static let supported = [simplifiedChinese, traditionalChinese, english]

    /// Language chosen by the user (one of `supported`), or nil to follow the system.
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

    /// Resolved lproj name, one of `supported`.
    static var current: String {
        if let lang = userLanguage, !lang.isEmpty { return resolve(lang) }
        return resolve(Locale.preferredLanguages.first ?? english)
    }

    /// Maps a language identifier such as "zh-Hant-TW", "zh-TW", "zh-HK" or "en-US"
    /// to one of `supported`; unsupported languages get English.
    static func resolve(_ language: String) -> String {
        let lower = language.lowercased()
        if lower.hasPrefix("zh") {
            let traditionalMarkers = ["hant", "-tw", "-hk", "-mo"]
            return traditionalMarkers.contains(where: lower.contains) ? traditionalChinese : simplifiedChinese
        }
        let code = String(lower.prefix { $0 != "-" && $0 != "_" })
        return supported.first { $0.lowercased() == code } ?? english
    }

    /// True for both Simplified and Traditional Chinese (layout, images, rule files).
    static var isChinese: Bool { current == simplifiedChinese || current == traditionalChinese }

    /// True for Traditional Chinese (Taiwan).
    static var isTraditionalChinese: Bool { current == traditionalChinese }

    /// Name of a per-language image: `base` plus "_ch", "_tw" or "_en" (e.g. the permission guides).
    static func imageName(_ base: String) -> String {
        switch current {
        case simplifiedChinese: return base + "_ch"
        case traditionalChinese: return base + "_tw"
        default: return base + "_en"
        }
    }

    /// Locale for date and number formatting in the app language.
    static var locale: Locale {
        switch current {
        case simplifiedChinese: return Locale(identifier: "zh_CN")
        case traditionalChinese: return Locale(identifier: "zh_TW")
        case english: return Locale(identifier: "en_US")
        default: return Locale(identifier: current)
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

    /// The English lproj, fallback for every language other than Chinese.
    static let englishBundle: Bundle? = lprojBundle(english)

    private static func lprojBundle(_ lang: String) -> Bundle? {
        Bundle.main.path(forResource: lang, ofType: "lproj").flatMap(Bundle.init(path:))
    }
}

private let kxMissing = "\u{1}"

private extension Bundle {
    /// The table's value for `key`, or nil when the table has no entry.
    func kxString(_ key: String, _ table: String) -> String? {
        let value = localizedString(forKey: key, value: kxMissing, table: table)
        return value == kxMissing ? nil : value
    }
}

/// Text written inline as Simplified Chinese and English.
/// Other languages look up `zh` in their `Inline` table; without an entry,
/// Traditional Chinese converts `zh` and every other language uses `en`.
///
/// `context` tells apart uses of the same Chinese text that need different
/// translations (the English differs): the table key becomes "zh|context".
/// It never changes the Chinese or English text shown.
func KXText(_ zh: String, _ en: String, context: String? = nil) -> String {
    switch KXLanguage.current {
    case KXLanguage.simplifiedChinese: return zh
    case KXLanguage.english: return en
    case let language:
        let key = context.map { "\(zh)|\($0)" } ?? zh
        if let value = KXLanguage.bundle.kxString(key, "Inline") { return value }
        return language == KXLanguage.traditionalChinese ? KXHant.convert(zh) : en
    }
}

/// Like `KXText` for text that only exists in Chinese: converted for Traditional Chinese, unchanged otherwise.
func KXZh(_ zh: String) -> String {
    KXLanguage.isTraditionalChinese ? KXText(zh, zh) : zh // inline-strings: ignore
}

/// Look up `key` in the given strings table for the current app language,
/// falling back as described on `KXLanguage`. The result never depends on the
/// system language, only on the app language.
func KXL(_ key: String, _ table: String = "Localizable") -> String {
    if let value = KXLanguage.bundle.kxString(key, table) { return value }
    // Keys written in Chinese are the Simplified Chinese text; ID or English keys are not.
    let keyIsChinese = key.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
    func english() -> String { KXLanguage.englishBundle?.kxString(key, table) ?? key }
    switch KXLanguage.current {
    case KXLanguage.simplifiedChinese:
        return keyIsChinese ? key : english()
    case KXLanguage.traditionalChinese:
        let simplified = KXLanguage.simplifiedBundle?.kxString(key, table) ?? (keyIsChinese ? key : english())
        return KXHant.convert(simplified)
    default:
        return english()
    }
}

/// Same as `KXL` followed by `String(format:)`.
func KXLF(_ key: String, _ table: String = "Localizable", _ args: CVarArg...) -> String {
    String(format: KXL(key, table), arguments: args)
}

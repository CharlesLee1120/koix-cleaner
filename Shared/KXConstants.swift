// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

enum KXConstants {
    static let appName = "KoiX Cleaner"
    static let mainBundleID = "org.koix.cleaner"
    static let helperBundleID = "org.koix.cleaner.helper"
    static let homepageURL = URL(string: "https://github.com/CharlesLee1120/koix-cleaner")!
    static let feedbackURL = URL(string: "https://github.com/CharlesLee1120/koix-cleaner/issues")!
    /// Release list in the browser, the fallback when the app cannot update itself.
    static let releasesURL = URL(string: "https://github.com/CharlesLee1120/koix-cleaner/releases")!
    /// GitHub API: the latest published release (drafts and pre-releases are never returned).
    static let latestReleaseAPIURL = URL(string: "https://api.github.com/repos/CharlesLee1120/koix-cleaner/releases/latest")!
    /// Update archives are only ever downloaded from below this address.
    static let releaseDownloadPrefix = "https://github.com/CharlesLee1120/koix-cleaner/releases/download/"

    /// Distributed notifications shared by the main app and the status bar helper.
    enum Notification {
        static let needDiskSpace = "org.koix.cleaner.needDiskSpace"
        /// Helper asks the main app to show its window (userInfo["tool"] may name a tool to open).
        static let showMainWindow = "org.koix.cleaner.showMainWindow"
        /// Helper asks the main app to open a tool window by class name (userInfo["tool"]).
        static let openTool = "org.koix.cleaner.openTool"
        /// Main app asks the helper to reload its preferences (status bar items etc.).
        static let helperReloadPreferences = "org.koix.cleaner.helper.reloadPreferences"
        /// Main app asks the helper to quit.
        static let helperQuit = "org.koix.cleaner.helper.quit"
        /// Language changed in Preferences.
        static let languageChanged = "org.koix.cleaner.languageChanged"
        /// Smart clean finished (userInfo["size"] = cleaned bytes).
        static let cleanFinished = "org.koix.cleaner.cleanFinished"
    }
}

/// Preference keys shared by the main app, Preferences and the helper.
enum KXPrefKey {
    /// Bit mask of `KXStatusType` (main app domain).
    static let statusBarConfig = "kKoiXCleanerStatusBarConfig"
    /// Theme: 0 follow system, 1 light, 2 dark.
    static let themeMode = "theme_mode_setted"
    static let dockOnOffState = "dock_on_off_state"
    static let enableTrashWatch = "enable_trash_watch"
    static let enableTrashSizeWatch = "is_enable_trash_size_watch"
    static let isInitPreferenceConfiguration = "is_init_prefrence_configureration"
    static let isInitPreferenceTrashCheck = "is_init_prefrence_trash_check"
    static let showFullVersionSplashGuide = "koix_cleaner_show_full_version_splash_guide_bool"
    /// Check for updates once a day (on unless switched off).
    static let updateAutoCheck = "update_auto_check"
    /// Time of the last automatic check, seconds since 1970.
    static let updateLastCheck = "update_last_check"
    /// Version the user chose to skip; automatic checks stay quiet about it.
    static let updateSkippedVersion = "update_skipped_version"
}

/// The STATUS_TYPE_* bit flags.
enum KXStatusType {
    static let logo = 1 << 0
    static let mem = 1 << 1
    static let disk = 1 << 2
    static let temperature = 1 << 3
    static let fan = 1 << 4
    static let net = 1 << 5
    static let cpu = 1 << 6
    static let gpu = 1 << 7
    /// Show the status bar when KoiX Cleaner opens.
    static let global = 0x8000_0000
    /// Show the status bar at login.
    static let bootShow = 0x4000_0000
    /// Status bar enabled at all.
    static let use = 0x2000_0000
}

// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

enum KXConstants {
    static let appName = "KoiX Cleaner"
    static let mainBundleID = "org.koix.cleaner"
    static let monitorBundleID = "org.koix.cleaner.monitor"
    static let homepageURL = URL(string: "https://github.com/CharlesLee1120/koix-cleaner")!
    static let feedbackURL = URL(string: "https://github.com/CharlesLee1120/koix-cleaner/issues")!

    /// Distributed notifications shared by the main app and the status bar monitor.
    enum Notification {
        static let needDiskSpace = "org.koix.cleaner.needDiskSpace"
        /// Monitor asks the main app to show its window (userInfo["tool"] may name a tool to open).
        static let showMainWindow = "org.koix.cleaner.showMainWindow"
        /// Monitor asks the main app to open a tool window by class name (userInfo["tool"]).
        static let openTool = "org.koix.cleaner.openTool"
        /// Main app asks the monitor to reload its preferences (status bar items etc.).
        static let monitorReloadPreferences = "org.koix.cleaner.monitor.reloadPreferences"
        /// Main app asks the monitor to quit.
        static let monitorQuit = "org.koix.cleaner.monitor.quit"
        /// Language changed in Preferences.
        static let languageChanged = "org.koix.cleaner.languageChanged"
        /// Smart clean finished (userInfo["size"] = cleaned bytes).
        static let cleanFinished = "org.koix.cleaner.cleanFinished"
        /// Monitor asks the main app to show the privacy protection (Owl) window.
        static let showOwlWindow = "org.koix.cleaner.showOwlWindow"
    }
}

/// Preference keys shared by the main app, Preferences and the monitor.
enum KXPrefKey {
    /// Bit mask of `KXStatusType` (main app domain).
    static let showMonitorCfg = "kKoiXCleanerShowMonitorCfg"
    /// Theme: 0 follow system, 1 light, 2 dark. Port of K_THEME_MODE_SETTED.
    static let themeMode = "theme_mode_setted"
    static let dockOnOffState = "dock_on_off_state"
    static let enableTrashWatch = "enable_trash_watch"
    static let enableTrashSizeWatch = "is_enable_trash_size_watch"
    static let isInitPreferenceConfiguration = "is_init_prefrence_configureration"
    static let isInitPreferenceTrashCheck = "is_init_prefrence_trash_check"
    static let showFullVersionSplashGuide = "koix_cleaner_show_full_version_splash_guide_bool"
}

/// Port of the STATUS_TYPE_* bit flags.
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

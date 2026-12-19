// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Constants of the original monitor (LemonDaemonConst.h / McStatInfoConst.h / QMDataConst.h)
/// that are only used inside the status bar app.
enum MONConst {
    /// Strings table of the monitor (KoiXMonitor/Resources/<lang>.lproj/Monitor.strings).
    static let table = "Monitor"

    // In-process notifications (NSNotificationCenter).
    static let popoverDismiss = Notification.Name("PopoverDismiss")
    static let monitorDismiss = Notification.Name("QMMonitorDismiss")
    static let updateDiskInfo = Notification.Name("diskInfoNotification")
    static let killProcessAtMonitor = Notification.Name("kill_process_at_monitor")
    static let closeInfoBubbleDidShow = Notification.Name("kCloseInfoBubbleDidShowNotificaiton")
    static let cleanViewWillDisappear = Notification.Name("LMCleanViewWillDisappearNotificaiton")

    // Distributed notifications.
    static let showPreferenceWindow = "kShowPreferenceWindow"
    static let showOwlWindowFromMonitor = "kShowOwlWindowFromMonitor"
    static let needDiskSpace = "kLEMON_MONITOR_NEED_DISK_SPACE"
    /// Legacy STATUS reload sent by the original main app (userInfo["type"]).
    static let legacyStatusChanged = "StatusChangedNotification"
    static let appleInterfaceThemeChanged = "AppleInterfaceThemeChangedNotification"
    static let legacyUserLanguageChange = "user_language_change"
    static let openAbout = "open_about"

    // Preference keys (main app domain unless noted).
    static let oldTrashSize = "old_trash_size"
    static let trashSizeWatchStatus = "trash_size_watch_status"
    static let trashSizeWatchThreshold = "trash_size_watch_threshold"
    static let trashSizeWatchWhenDeleteFile = 1
    static let trashSizeWatchWhenOverSize = 2
    static let isWatchingVideo = "is_watching_vedio"
    static let isWatchingAudio = "is_watching_audio"
    static let isWatchingScreen = "is_watching_screen"
    static let isWatchingAutomatic = "is_watching_automatic"
    /// Monitor's own UserDefaults: "don't remind today" for the Trash size window.
    static let trashSizeNextRemindTime = "kTrashSizeNextRemindTime"
    static let kLemonNewVersion = "kLemonHasVersion"
    static let kIgnoreLemonNewVersion = "kIgnoreLemonNewVersion"
    static let kLemonNewVersionInfo = "kLemonNewVersionInfo"

    static let officialWebsite = "https://github.com/CharlesLee1120/koix-cleaner"
    static let privacyLicenseLink = "https://github.com/CharlesLee1120/koix-cleaner#readme"
    static let serviceLicenseLink = "https://github.com/CharlesLee1120/koix-cleaner/blob/master/LICENSE.txt"
}

/// `NSLocalizedString(key, nil)` of the original monitor.
func MONL(_ key: String) -> String { KXL(key, MONConst.table) }

/// Launches / talks to the main app "KoiX Cleaner".
enum MONMainApp {
    /// KoiX Cleaner.app/Contents/Library/LoginItems/KoiXMonitor.app → KoiX Cleaner.app (4 levels up),
    /// falling back to Launch Services.
    static var bundleURL: URL? {
        var url = Bundle.main.bundleURL
        for _ in 0..<4 { url.deleteLastPathComponent() }
        if Bundle(url: url)?.bundleIdentifier == KXConstants.mainBundleID { return url }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: KXConstants.mainBundleID)
    }

    static var runningApp: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: KXConstants.mainBundleID).first
    }

    static var isRunning: Bool { runningApp != nil }

    /// Launches (or activates) the main app with optional command line arguments.
    static func launch(arguments: [String] = [], completion: ((Bool) -> Void)? = nil) {
        guard let url = bundleURL else {
            NSLog("[KoiXMonitor] main app not found")
            completion?(false)
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.addsToRecentItems = false
        configuration.arguments = arguments
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
            if let error { NSLog("[KoiXMonitor] open main app failed: \(error)") }
            DispatchQueue.main.async { completion?(error == nil) }
        }
    }

    static func activate() {
        runningApp?.activate(options: [.activateAllWindows])
    }

    /// Activates the running main app and posts `name`; when it isn't running it is launched with
    /// `launchArguments` and, if `postAfterLaunch`, the notification is posted once it is up.
    static func post(_ name: String, userInfo: [String: Any]? = nil,
                     launchArguments: [String] = [], postAfterLaunch: Bool = true) {
        if isRunning {
            activate()
            KXSharedDefaults.post(name, userInfo: userInfo)
            return
        }
        launch(arguments: launchArguments) { ok in
            guard ok, postAfterLaunch else { return }
            // Give the app time to register its observers.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                KXSharedDefaults.post(name, userInfo: userInfo)
            }
        }
    }

    /// Opens the main window ("打开 KoiX Cleaner").
    static func showMainWindow() {
        post(KXConstants.Notification.showMainWindow, postAfterLaunch: false)
    }

    /// Opens a tool window by its original class name (e.g. "McSpaceAnalyseWndController").
    static func openTool(_ tool: String) {
        post(KXConstants.Notification.openTool, userInfo: ["tool": tool],
             launchArguments: ["--tool", tool], postAfterLaunch: false)
    }

    static func showPreferences() {
        post(MONConst.showPreferenceWindow, launchArguments: ["--preferences"], postAfterLaunch: false)
    }

    /// Opens the privacy protection (Owl) window. `userInfo` carries the switch the user clicked
    /// in the popover ("action": video/audio/screen/automatic/oneClick, "on": Bool).
    static func showOwl(userInfo: [String: Any]? = nil) {
        post(MONConst.showOwlWindowFromMonitor, userInfo: userInfo)
    }
}

extension NSScreen {
    /// Port of `+[NSScreen workScreen]`: the screen under the mouse.
    static var monWorkScreen: NSScreen? {
        let mouse = NSEvent.mouseLocation
        for screen in NSScreen.screens {
            var frame = screen.frame
            frame.size.height += 1
            if frame.contains(mouse) { return screen }
        }
        return NSScreen.main ?? NSScreen.screens.first
    }
}

/// Small Masonry-like helpers for programmatic constraints.
extension NSView {
    @discardableResult
    func monAdd(_ view: NSView) -> NSView {
        view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(view)
        return view
    }
}

/// Activates a batch of constraints (shorthand).
func MONActivate(_ constraints: [NSLayoutConstraint]) { NSLayoutConstraint.activate(constraints) }

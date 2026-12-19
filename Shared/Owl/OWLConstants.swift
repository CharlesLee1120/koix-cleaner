// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Port of OwlConstant.h / LemonDaemonConst.h (OWL_* keys) / consts.h (LMDeviceType).
enum OWLKey {
    // Process dictionary keys (LemonDaemonConst.h)
    static let procDelta = "OWL_PROC_DELTA"
    static let procID = "OWL_PROC_ID"
    static let procName = "OWL_PROC_NAME"
    static let procPath = "OWL_PROC_PATH"
    static let deviceType = "OWL_DEVICE_TYPE"
    static let deviceName = "OWL_DEVICE_NAME"
    static let bundleID = "OWL_BUNDLE_ID"
    /// For screen events: whether it was a screenshot.
    static let deviceExtra = "OWL_DEVICE_EXTRA"
    static let targetProcID = "OWL_TARGET_PROC_ID"
    static let targetProcName = "OWL_TARGET_PROC_NAME"
    static let targetProcPath = "OWL_TARGET_PROC_PATH"

    // Database tables
    static let versionTable = "version_info"
    static let appWhiteTable = "app_white"
    static let procLogTable = "proc_log"
    static let procLogTableNew = "proc_log_New"
    static let procProfileTable = "proc_profile"

    // Database / dictionary columns
    static let appName = "appName"
    static let executableName = "executableName"
    static let bubblePath = "bubblePath"
    static let identifier = "identifier"
    static let appIcon = "appIcon"
    static let appleApp = "appleApp"
    static let appIconPath = "appIconPath"

    static let watchCamera = "watchCamera"
    static let watchAudio = "watchAudio"
    static let watchSpeaker = "watchSpeaker"
    static let watchScreen = "watchScreen"
    static let watchAutomatic = "watchAutomatic"

    static let uuid = "uuid"
    static let time = "time"
    static let userAction = "userAction"
    static let appAction = "appAction"
    static let hardware = "hardware"

    static let appItemKey = "Owl2AppItemKey"
    static let parentAppItemKey = "Owl2ParentAppItemKey"

    static let appleIBookIdentifier = "com.apple.iBooksX"

    // Shared preference keys (K_IS_WATCHING_*), read by the status bar.
    static let isWatchingVideo = "is_watching_vedio"
    static let isWatchingAudio = "is_watching_audio"
    static let isWatchingScreen = "is_watching_screen"
    static let isWatchingAutomatic = "is_watching_automatic"
}

/// Port of OwlProtectType / Owl2LogHardware.
enum OWLLogHardware: Int {
    case video = 0
    case audio = 1
    case videoAndAudio = 2
    case systemAudio = 3
    case screen = 4
    case automation = 5
    case screenshotForReporter = 40
    case screenRecordingForReporter = 41
}

/// Port of Owl2LogUserAction.
enum OWLLogUserAction: Int {
    case none = 0
    case close
    case content
    case defaultAllow
    case allow
    case alwaysAllowed
    case prevent
}

/// Port of Owl2LogThirdAppAction.
enum OWLLogThirdAppAction: Int {
    case none = 0
    case start = 1
    case stop = 2
    case startForScreenshot = 10
    case startForScreenRecording = 11
    case stopForScreenshot = 20
    case stopForScreenRecording = 21
}

/// Port of LMDeviceType.
enum OWLDeviceType: Int {
    case camera = 0
    case microphone
    case audioAndVideo
    case systemAudio
    case screen
    case automatic
    case frontMostWindow = 100
}

/// Port of OWLShowGuideViewType (Owl2Manager+Guide).
enum OWLShowGuideViewType: Int {
    case none
    case normal
    case special
}

extension Notification.Name {
    /// In-process: allow list changed (original OwlWhiteListChangeNotication).
    static let owlWhiteListChange = Notification.Name("OwlWhiteListChangeNotication")
    /// In-process: log list changed (original OwlLogChangeNotication).
    static let owlLogChange = Notification.Name("OwlLogChangeNotication")
    /// In-process: one of the four protection switches changed.
    static let owlWatchStateChange = Notification.Name("OWLWatchStateChangeNotification")
}

/// Distributed notifications keeping the main app (UI) and the status bar monitor (engine) in sync.
enum OWLDistributed {
    /// Switches or allow list were written to the database by the sender (userInfo["pid"]).
    static let configChanged = "org.koix.cleaner.owl.configChanged"
    /// A log row was written by the sender (userInfo["pid"]).
    static let logChanged = "org.koix.cleaner.owl.logChanged"
    /// Asks the process running the watcher for its notification authorization.
    static let queryNotificationAuth = "org.koix.cleaner.owl.queryNotificationAuth"
    /// Reply to `queryNotificationAuth` (userInfo["authorized"]).
    static let notificationAuthReply = "org.koix.cleaner.owl.notificationAuthReply"
}

/// Strings table for the Owl module.
func OWLL(_ key: String) -> String { KXL(key, "Owl") }

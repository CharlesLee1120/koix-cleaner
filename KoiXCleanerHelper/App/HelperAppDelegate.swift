// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

enum HelperStartParams {
    static let appRunningNormal = 0
    static let appRunningFirstInstall = 1021
    static let helperRunningOSBoot = 1023
    static let helperRunningMenu = 1024

    /// First numeric argument, if any (the main app launches the helper without arguments).
    static let startParamsCmd: Int? = CommandLine.arguments.dropFirst().compactMap { Int($0) }.first
}

/// Another process asks the helper to restart (full disk access
/// granted, or the bundle on disk was updated).
/// Stateless, so it can be shared freely.
final class HelperDNCServer: Sendable {
    static let shared = HelperDNCServer()
    private static let restartName = "org.koix.cleaner.helper.restart"
    private static let typeHelper = 1
    private static let reasonFullDiskAccess = 1 << 0
    private static let reasonHelperHasUpdated = 1 << 1

    func addServer() {
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(restartNotification(_:)),
                                                            name: Notification.Name(Self.restartName), object: nil)
    }

    @objc private func restartNotification(_ note: Notification) {
        let type = (note.userInfo?["type"] as? NSNumber)?.intValue ?? 0
        let reason = (note.userInfo?["reason"] as? NSNumber)?.intValue ?? 0
        DispatchQueue.main.async {
            guard type == Self.typeHelper else { return }
            if reason & Self.reasonFullDiskAccess != 0,
               KXFullDiskAccessManager.getFullDiskAuthorationStatus() != .authorized {
                self.restart()
                return
            }
            if reason & Self.reasonHelperHasUpdated != 0, self.versionChangedOnDisk() {
                self.restart()
            }
        }
    }

    private func versionChangedOnDisk() -> Bool {
        let plist = Bundle.main.bundleURL.appendingPathComponent("Contents/Info.plist")
        guard let onDisk = NSDictionary(contentsOf: plist)?["CFBundleVersion"] as? String,
              let running = Bundle.main.infoDictionary?["CFBundleVersion"] as? String else { return false }
        return onDisk != running
    }

    /// Relaunch the helper through a detached shell.
    @MainActor
    private func restart() {
        let path = Bundle.main.bundlePath
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", path]
        try? process.run()
        NSApp.terminate(nil)
    }
}

/// The status bar helper's AppDelegate.
@MainActor
final class HelperAppDelegate: NSObject, NSApplicationDelegate {
    private var monitorController: MONMonitorController?
    private var trashSizeCheckWndController: MONTrashSizeCheckWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        HWDeviceMigration.check()

        // Sync with the main app's settings (guard against a helper that should not run).
        if needTerminateSelf() { return }

        UserDefaults.standard.set("WhenScrolling", forKey: "AppleShowScrollBars")

        // At login the menu bar / external screens may not be ready yet: delay the status item.
        if HelperStartParams.startParamsCmd == HelperStartParams.helperRunningOSBoot || launchedAtLogin() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.loadMonitor() }
        } else {
            loadMonitor()
        }

        // Uninstall leftovers when an app is dropped into the Trash (AppTrashDel / trashCheck).
        UNTrashWatch.shared.start()
        // Trash size reminder (trashSizeCheck).
        MONTrashSizeWatch.shared.onOverThreshold = { [weak self] size in self?.trashSizeOverThreshold(size) }
        MONTrashSizeWatch.shared.start()

        addObserver()
        updateTheme()
        startSmartAlerts()

        // Sample memory once so the first popover shows correct process memory.
        STATMemoryTop.shared.startStatMemory()
        STATMemoryTop.shared.stopStatMemory()

        HelperDNCServer.shared.addServer()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply { .terminateNow }

    func applicationWillTerminate(_ notification: Notification) {
        DistributedNotificationCenter.default().removeObserver(self)
        UNTrashWatch.shared.stop()
        MONTrashSizeWatch.shared.stop()
        MONSmartAlert.shared.stop()
    }

    private func loadMonitor() {
        let controller = MONMonitorController()
        controller.load()
        monitorController = controller
    }

    /// Launched by launchd as the login item (no main app yet, system just booted).
    private func launchedAtLogin() -> Bool {
        guard HelperStartParams.startParamsCmd == nil, !HelperMainApp.isRunning else { return false }
        return ProcessInfo.processInfo.systemUptime < 5 * 60
    }

    /// At boot, quit when "show at login" is off.
    private func needTerminateSelf() -> Bool {
        guard HelperStartParams.startParamsCmd == HelperStartParams.helperRunningOSBoot else { return false }
        CFPreferencesAppSynchronize(KXConstants.mainBundleID as CFString)
        let cfg = KXSharedDefaults.integer(KXPrefKey.statusBarConfig)
        guard cfg & KXStatusType.bootShow == 0 else { return false }
        NSLog("[KoiX Cleaner Helper] boot launch with show-at-login off: quit")
        NSApp.terminate(nil)
        return true
    }

    private func addObserver() {
        let center = DistributedNotificationCenter.default()
        center.addObserver(self, selector: #selector(updateThemeNotification(_:)),
                           name: Notification.Name(KXPrefKey.themeMode), object: nil)
        center.addObserver(self, selector: #selector(updateThemeNotification(_:)),
                           name: Notification.Name("theme_changed_notify"), object: nil)
        center.addObserver(self, selector: #selector(quitNotification(_:)),
                           name: Notification.Name(KXConstants.Notification.helperQuit), object: nil)
        center.addObserver(self, selector: #selector(trashSizeOverThresholdNotification(_:)),
                           name: Notification.Name("notification_trash_size_over_threshold"), object: nil)
    }

    private func startSmartAlerts() {
        // Smart alerts (low disk space, memory pressure, high temperature, large downloads).
        MONSmartAlert.shared.start()
    }

    @objc private func updateThemeNotification(_ note: Notification) {
        DispatchQueue.main.async { self.updateTheme() }
    }

    /// 0 follow system, 1 light, 2 dark (main app preference).
    private func updateTheme() {
        CFPreferencesAppSynchronize(KXConstants.mainBundleID as CFString)
        switch KXSharedDefaults.integer(KXPrefKey.themeMode) {
        case 1: NSApp.appearance = NSAppearance(named: .aqua)
        case 2: NSApp.appearance = NSAppearance(named: .darkAqua)
        case 0: NSApp.appearance = nil
        default: break
        }
    }

    @objc private func quitNotification(_ note: Notification) {
        DispatchQueue.main.async { NSApp.terminate(nil) }
    }

    @objc private func trashSizeOverThresholdNotification(_ note: Notification) {
        let size = (note.userInfo?["trashSize"] as? NSNumber)?.doubleValue ?? 0
        DispatchQueue.main.async { self.trashSizeOverThreshold(size) }
    }

    /// Shows the Trash size window, unless the user chose "暂不清理" today.
    private func trashSizeOverThreshold(_ size: Double) {
        let defaults = UserDefaults.standard
        let last = defaults.double(forKey: HelperConst.trashSizeNextRemindTime)
        if last != 0 {
            if Calendar.current.isDate(Date(), inSameDayAs: Date(timeIntervalSince1970: last)) { return }
            defaults.set(0.0, forKey: HelperConst.trashSizeNextRemindTime)
        }
        if trashSizeCheckWndController == nil { trashSizeCheckWndController = MONTrashSizeCheckWindowController() }
        trashSizeCheckWndController?.trashSize = size
        trashSizeCheckWndController?.show()
    }
}

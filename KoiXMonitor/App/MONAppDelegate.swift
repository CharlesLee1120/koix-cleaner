// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of LemonMonitroHelpParams' start command (LemonAppRunning* / LemonMonitorRunning*).
enum MONStartParams {
    static let appRunningNormal = 0
    static let appRunningFirstInstall = 1021
    static let monitorRunningOSBoot = 1023
    static let monitorRunningMenu = 1024

    /// First numeric argument, if any (the main app launches the monitor without arguments).
    static let startParamsCmd: Int? = CommandLine.arguments.dropFirst().compactMap { Int($0) }.first
}

/// Port of LemonMonitorDNCServer: another process asks the monitor to restart (full disk access
/// granted, or the bundle on disk was updated).
final class MONDNCServer {
    static let shared = MONDNCServer()
    private static let restartName = "LemonDNCRestartNotificationName"
    private static let typeMonitor = 1
    private static let reasonFullDiskAccess = 1 << 0
    private static let reasonMonitorHasUpdated = 1 << 1

    func addServer() {
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(restartNotification(_:)),
                                                            name: Notification.Name(Self.restartName), object: nil)
    }

    @objc private func restartNotification(_ note: Notification) {
        let type = (note.userInfo?["type"] as? NSNumber)?.intValue ?? 0
        let reason = (note.userInfo?["reason"] as? NSNumber)?.intValue ?? 0
        DispatchQueue.main.async {
            guard type == Self.typeMonitor else { return }
            if reason & Self.reasonFullDiskAccess != 0,
               QMFullDiskAccessManager.getFullDiskAuthorationStatus() != .authorized {
                self.restart()
                return
            }
            if reason & Self.reasonMonitorHasUpdated != 0, self.versionChangedOnDisk() {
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

    /// The original asked the main app to relaunch it (LemonDNCHelpStartNotificationName); the
    /// monitor relaunches itself through a detached shell instead.
    private func restart() {
        let path = Bundle.main.bundlePath
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", path]
        try? process.run()
        NSApp.terminate(nil)
    }
}

/// Port of the monitor's AppDelegate.
final class MONAppDelegate: NSObject, NSApplicationDelegate {
    private var monitorController: MONMonitorController?
    private var trashSizeCheckWndController: MONTrashSizeCheckWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        HWDeviceMigration.check()

        // Sync with the main app's settings (guard against a monitor that should not run).
        if needTerminateSelf() { return }

        UserDefaults.standard.set("WhenScrolling", forKey: "AppleShowScrollBars")

        // At login the menu bar / external screens may not be ready yet: delay the status item.
        if MONStartParams.startParamsCmd == MONStartParams.monitorRunningOSBoot || launchedAtLogin() {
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
        loadMonitorNotification()

        // Sample memory once so the first popover shows correct process memory.
        STATMemoryTop.shared.startStatMemory()
        STATMemoryTop.shared.stopStatMemory()

        MONDNCServer.shared.addServer()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply { .terminateNow }

    func applicationWillTerminate(_ notification: Notification) {
        DistributedNotificationCenter.default().removeObserver(self)
        UNTrashWatch.shared.stop()
        MONTrashSizeWatch.shared.stop()
        OWLWatcher.shared.stop()
    }

    private func loadMonitor() {
        let controller = MONMonitorController()
        controller.load()
        monitorController = controller
    }

    /// Launched by launchd as the login item (no main app yet, system just booted).
    private func launchedAtLogin() -> Bool {
        guard MONStartParams.startParamsCmd == nil, !MONMainApp.isRunning else { return false }
        return ProcessInfo.processInfo.systemUptime < 5 * 60
    }

    /// Port of needTeminateSelf: at boot, quit when "show at login" is off.
    private func needTerminateSelf() -> Bool {
        guard MONStartParams.startParamsCmd == MONStartParams.monitorRunningOSBoot else { return false }
        CFPreferencesAppSynchronize(KXConstants.mainBundleID as CFString)
        let cfg = KXSharedDefaults.integer(KXPrefKey.showMonitorCfg)
        guard cfg & KXStatusType.bootShow == 0 else { return false }
        NSLog("[KoiXMonitor] boot launch with show-at-login off: quit")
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
                           name: Notification.Name(KXConstants.Notification.monitorQuit), object: nil)
        // The original also listened to NOTIFICATION_TRASH_SIZE_OVER_THRESHOLD from its launchd helper.
        center.addObserver(self, selector: #selector(trashSizeOverThresholdNotification(_:)),
                           name: Notification.Name("notification_trash_size_over_threshold"), object: nil)
    }

    private func loadMonitorNotification() {
        // Device protection (Owl2Manager startOwlProtect).
        OWLWatcher.shared.start()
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
        let last = defaults.double(forKey: MONConst.trashSizeNextRemindTime)
        if last != 0 {
            if Calendar.current.isDate(Date(), inSameDayAs: Date(timeIntervalSince1970: last)) { return }
            defaults.set(0.0, forKey: MONConst.trashSizeNextRemindTime)
        }
        if trashSizeCheckWndController == nil { trashSizeCheckWndController = MONTrashSizeCheckWindowController() }
        trashSizeCheckWndController?.trashSize = size
        trashSizeCheckWndController?.show()
    }
}

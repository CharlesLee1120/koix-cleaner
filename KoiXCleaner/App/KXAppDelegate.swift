// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import ServiceManagement

/// Port of Lemon/AppDelegate (non-App-Store build), minus the root daemon installer.
final class KXAppDelegate: NSObject, NSApplicationDelegate {
    private var splash: NSWindowController?
    private var mainWC: KXMainWindowController { KXMainWindowController.shared }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = KXMainMenu.build(target: self)
        initData()
        updateTheme()
        UserDefaults.standard.set("WhenScrolling", forKey: "AppleShowScrollBars")
        keepMonitorAlive()
        showMainWindowByState()
        loadNotifications()
        handleLaunchArguments()
        // Port of [AppTrashDel enableTrashWatch:YES]: always watch the Trash; the
        // monitor shows the prompt when it is running, otherwise the main app does.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { UNTrashWatch.shared.start() }
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindowByState()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        DistributedNotificationCenter.default().removeObserver(self)
    }

    // MARK: - Startup

    private func initData() {
        if !KXSharedDefaults.bool(KXPrefKey.isInitPreferenceConfiguration) {
            KXSharedDefaults.set(true, KXPrefKey.dockOnOffState)
            KXSharedDefaults.set(true, KXPrefKey.isInitPreferenceConfiguration)
            KXSharedDefaults.set(true, KXPrefKey.enableTrashWatch)
        }
        if !KXSharedDefaults.bool(KXPrefKey.isInitPreferenceTrashCheck) {
            KXSharedDefaults.set(true, KXPrefKey.enableTrashSizeWatch)
            KXSharedDefaults.set(true, KXPrefKey.isInitPreferenceTrashCheck)
        }
    }

    /// Applies the theme chosen in Preferences (0 system, 1 light, 2 dark).
    @objc func updateTheme() {
        switch KXSharedDefaults.integer(KXPrefKey.themeMode) {
        case 1: NSApp.appearance = NSAppearance(named: .aqua)
        case 2: NSApp.appearance = NSAppearance(named: .darkAqua)
        default: NSApp.appearance = nil
        }
    }

    /// Port of getMonitorCoinfig: default config is logo + show on open + show at login + enabled.
    @discardableResult
    static func monitorConfig() -> Int {
        var type: Int
        if KXSharedDefaults.object(KXPrefKey.showMonitorCfg) == nil {
            type = KXStatusType.bootShow | KXStatusType.global | KXStatusType.use | KXStatusType.logo
        } else {
            type = KXSharedDefaults.integer(KXPrefKey.showMonitorCfg)
        }
        if type & KXStatusType.global != 0 || type & KXStatusType.bootShow != 0 { type |= KXStatusType.use }
        KXSharedDefaults.set(type, KXPrefKey.showMonitorCfg)
        return type
    }

    private func keepMonitorAlive() {
        let type = Self.monitorConfig()
        KXMonitorLauncher.syncLoginItem(enabled: type & KXStatusType.bootShow != 0)
        guard type & KXStatusType.global != 0 else { return }
        KXMonitorLauncher.launch()
    }

    private func showMainWindowByState() {
        if !UserDefaults.standard.bool(forKey: KXPrefKey.showFullVersionSplashGuide) {
            showSplash()
            return
        }
        showMainWindow()
    }

    @objc func showMainWindow() {
        mainWC.showWindow(nil)
        mainWC.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func showSplash() {
        if splash == nil {
            splash = SPLSplashWindowController { [weak self] in
                UserDefaults.standard.set(true, forKey: KXPrefKey.showFullVersionSplashGuide)
                self?.splash?.close()
                self?.splash = nil
                self?.showMainWindow()
            }
        }
        splash?.window?.center()
        splash?.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func loadNotifications() {
        let center = DistributedNotificationCenter.default()
        center.addObserver(self, selector: #selector(showOwlWindow(_:)), name: Notification.Name(KXConstants.Notification.showOwlWindow), object: nil)
        center.addObserver(self, selector: #selector(showOwlWindow(_:)), name: Notification.Name("kShowOwlWindowFromMonitor"), object: nil)
        center.addObserver(self, selector: #selector(liteScanRequest), name: Notification.Name("org.koix.cleaner.monitor.liteScanRequest"), object: nil)
        center.addObserver(self, selector: #selector(liteCleanRequest), name: Notification.Name("org.koix.cleaner.monitor.liteCleanRequest"), object: nil)
        center.addObserver(self, selector: #selector(showPreferences(_:)), name: Notification.Name("kShowPreferenceWindow"), object: nil)
        center.addObserver(self, selector: #selector(showSpaceAnalyse), name: Notification.Name("kLEMON_MONITOR_NEED_DISK_SPACE"), object: nil)
        center.addObserver(self, selector: #selector(showMainWindow), name: Notification.Name(KXConstants.Notification.showMainWindow), object: nil)
        center.addObserver(self, selector: #selector(openToolFromMonitor(_:)), name: Notification.Name(KXConstants.Notification.openTool), object: nil)
        center.addObserver(self, selector: #selector(updateTheme), name: Notification.Name(KXPrefKey.themeMode), object: nil)
    }

    /// The monitor launches the app with a command code (port of LemonStartUpParams).
    private func handleLaunchArguments() {
        let args = CommandLine.arguments
        if args.contains("1030") { showSpaceAnalyse(); mainWC.window?.orderOut(nil) }
        if args.contains("--preferences") { showPreferences(nil); mainWC.window?.orderOut(nil) }
        if let index = args.firstIndex(of: "--tool"), index + 1 < args.count { KXToolRouter.shared.openTool(args[index + 1]) }
    }

    /// The monitor's privacy cards send userInfo["action"] (video / audio / screen / automatic /
    /// oneClick) and userInfo["on"]; the original flipped the switch in-process.
    @objc private func showOwlWindow(_ notification: Notification) {
        NSApp.activate(ignoringOtherApps: true)
        let owl = OWLWindowController.shared
        owl.showWindow(nil)
        owl.window?.makeKeyAndOrderFront(nil)
        guard let action = notification.userInfo?["action"] as? String else { return }
        let on = (notification.userInfo?["on"] as? Bool) ?? true
        switch action {
        case "video": owl.onClickVideo(on)
        case "audio": owl.onClickAudio(on)
        case "screen": owl.onClickScreen(on)
        case "automatic": owl.onClickAutomatic(on)
        case "oneClick": owl.oneClick()
        default: break
        }
    }

    // MARK: - Status bar junk card
    // The original monitor ran a lite cleaner in-process. Here the monitor asks the main app:
    // a scan request is answered with the last review result; a clean request never deletes
    // silently — it opens the dashboard (starting a scan if idle) so the user reviews first.

    @objc private func liteScanRequest() {
        let center = SCCleanerDataCenter.shared
        guard center.status == .scanResult else { return }
        KXSharedDefaults.post("org.koix.cleaner.liteScanResult", userInfo: ["size": NSNumber(value: center.totalSize)])
    }

    @objc private func liteCleanRequest() {
        KXSharedDefaults.post("org.koix.cleaner.liteCleanResult", userInfo: ["size": NSNumber(value: 0)])
        showMainWindow()
        let status = SCCleanerDataCenter.shared.status
        if status == .first || status == .mainPage { mainWC.scanner.startScan() }
    }

    @objc private func showSpaceAnalyse() {
        NSApp.activate(ignoringOtherApps: true)
        KXToolRouter.shared.openTool(KXToolRouter.spaceAnalyse)
    }

    @objc private func openToolFromMonitor(_ notification: Notification) {
        guard let tool = notification.userInfo?["tool"] as? String else { return showMainWindow() }
        NSApp.activate(ignoringOtherApps: true)
        KXToolRouter.shared.openTool(tool)
    }

    // MARK: - Menu actions

    @objc func showAbout(_ sender: Any?) {
        KXAboutWindowController.show()
    }

    @objc func showPreferences(_ sender: Any?) {
        NSApp.activate(ignoringOtherApps: true)
        PREFWindowController.shared.showWindow(nil)
        PREFWindowController.shared.window?.makeKeyAndOrderFront(nil)
    }

    @objc func checkUpdate(_ sender: Any?) {
        NSWorkspace.shared.open(KXConstants.homepageURL.appendingPathComponent("releases"))
    }

    @objc func openTray(_ sender: Any?) {
        KXMonitorLauncher.launch()
    }

    @objc func feedback(_ sender: Any?) {
        NSWorkspace.shared.open(KXConstants.feedbackURL)
    }

    @objc func openPrivacyPolicy(_ sender: Any?) {
        NSWorkspace.shared.open(KXConstants.homepageURL)
    }

    /// Port of collectLemonLogInfoAction: gathers recent unified logs for both processes
    /// into ~/Library/Caches/org.koix.cleaner/koixLogInfoTemp and reveals it.
    @objc func collectLogs(_ sender: Any?) {
        let folder = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Caches/\(KXConstants.mainBundleID)/koixLogInfoTemp")
        DispatchQueue.global(qos: .userInitiated).async {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let output = folder.appendingPathComponent("koix.log")
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/log")
            process.arguments = ["show", "--last", "1h", "--style", "compact",
                                 "--predicate", "process == \"KoiX Cleaner\" OR process == \"KoiXMonitor\""]
            FileManager.default.createFile(atPath: output.path, contents: nil)
            process.standardOutput = try? FileHandle(forWritingTo: output)
            try? process.run()
            process.waitUntilExit()
            DispatchQueue.main.async { NSWorkspace.shared.activateFileViewerSelecting([output]) }
        }
    }
}

/// Launches / registers the embedded status bar monitor (Contents/Library/LoginItems/KoiXMonitor.app).
enum KXMonitorLauncher {
    static var monitorURL: URL {
        Bundle.main.bundleURL.appendingPathComponent("Contents/Library/LoginItems/KoiXMonitor.app")
    }

    static var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: KXConstants.monitorBundleID).isEmpty
    }

    static func launch(arguments: [String] = []) {
        guard !isRunning, FileManager.default.fileExists(atPath: monitorURL.path) else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        configuration.arguments = arguments
        NSWorkspace.shared.openApplication(at: monitorURL, configuration: configuration) { _, error in
            if let error { NSLog("open KoiXMonitor failed: \(error)") }
        }
    }

    static func quit() {
        KXSharedDefaults.post(KXConstants.Notification.monitorQuit)
    }

    /// Show the status bar at login (STATUS_TYPE_BOOTSHOW).
    static func syncLoginItem(enabled: Bool) {
        let service = SMAppService.loginItem(identifier: KXConstants.monitorBundleID)
        do {
            if enabled, service.status != .enabled { try service.register() }
            if !enabled, service.status == .enabled { try service.unregister() }
        } catch {
            NSLog("KoiXMonitor login item: \(error)")
        }
    }
}

/// Programmatic port of MainMenu.xib.
enum KXMainMenu {
    static func build(target: KXAppDelegate) -> NSMenu {
        let main = NSMenu(title: "Main Menu")
        let appName = KXConstants.appName

        let appItem = NSMenuItem(title: appName, action: nil, keyEquivalent: "")
        let appMenu = NSMenu(title: appName)
        appMenu.addItem(item(KXText("关于 \(appName)", "About \(appName)"), #selector(KXAppDelegate.showAbout(_:)), "", target))
        appMenu.addItem(.separator())
        appMenu.addItem(item(KXText("偏好设置", "Preferences"), #selector(KXAppDelegate.showPreferences(_:)), ",", target))
        appMenu.addItem(item(KXText("版本更新", "Check for Updates"), #selector(KXAppDelegate.checkUpdate(_:)), "", target))
        appMenu.addItem(item(KXText("打开状态栏", "Open Status Bar"), #selector(KXAppDelegate.openTray(_:)), "", target))
        appMenu.addItem(.separator())
        appMenu.addItem(item(KXText("隐藏 \(appName)", "Hide \(appName)"), #selector(NSApplication.hide(_:)), "h", nil))
        let hideOthers = item(KXText("隐藏其他", "Hide Others"), #selector(NSApplication.hideOtherApplications(_:)), "h", nil)
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(hideOthers)
        appMenu.addItem(.separator())
        appMenu.addItem(item(KXText("退出 \(appName)", "Quit \(appName)"), #selector(NSApplication.terminate(_:)), "q", nil))
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem(title: KXText("编辑", "Edit"), action: nil, keyEquivalent: "")
        let editMenu = NSMenu(title: KXText("编辑", "Edit"))
        editMenu.addItem(item(KXText("撤销", "Undo"), Selector(("undo:")), "z", nil))
        let redo = item(KXText("重做", "Redo"), Selector(("redo:")), "z", nil)
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redo)
        editMenu.addItem(.separator())
        editMenu.addItem(item(KXText("剪切", "Cut"), #selector(NSText.cut(_:)), "x", nil))
        editMenu.addItem(item(KXText("复制", "Copy"), #selector(NSText.copy(_:)), "c", nil))
        editMenu.addItem(item(KXText("粘贴", "Paste"), #selector(NSText.paste(_:)), "v", nil))
        editMenu.addItem(item(KXText("删除", "Delete"), #selector(NSText.delete(_:)), "", nil))
        editMenu.addItem(item(KXText("全选", "Select All"), #selector(NSText.selectAll(_:)), "a", nil))
        editItem.submenu = editMenu
        main.addItem(editItem)

        let windowItem = NSMenuItem(title: KXText("窗口", "Window"), action: nil, keyEquivalent: "")
        let windowMenu = NSMenu(title: KXText("窗口", "Window"))
        windowMenu.addItem(item(KXText("关闭", "Close"), #selector(NSWindow.performClose(_:)), "w", nil))
        windowMenu.addItem(item(KXText("最小化", "Minimize"), #selector(NSWindow.performMiniaturize(_:)), "m", nil))
        windowMenu.addItem(item(KXText("缩放", "Zoom"), #selector(NSWindow.performZoom(_:)), "", nil))
        windowMenu.addItem(.separator())
        windowMenu.addItem(item(KXText("前置全部窗口", "Bring All to Front"), #selector(NSApplication.arrangeInFront(_:)), "", nil))
        windowItem.submenu = windowMenu
        main.addItem(windowItem)
        NSApp.windowsMenu = windowMenu

        let helpItem = NSMenuItem(title: KXText("帮助", "Help"), action: nil, keyEquivalent: "")
        let helpMenu = NSMenu(title: KXText("帮助", "Help"))
        helpMenu.addItem(item(KXText("反馈建议", "Feedback"), #selector(KXAppDelegate.feedback(_:)), "", target))
        helpMenu.addItem(item(KXText("隐私协议", "Privacy Policy"), #selector(KXAppDelegate.openPrivacyPolicy(_:)), "", target))
        helpMenu.addItem(item(KXText("收集日志", "Collect Logs"), #selector(KXAppDelegate.collectLogs(_:)), "", target))
        helpItem.submenu = helpMenu
        main.addItem(helpItem)
        NSApp.helpMenu = helpMenu
        return main
    }

    private static func item(_ title: String, _ action: Selector, _ key: String, _ target: AnyObject?) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = target
        return item
    }
}

// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

func UNString(_ key: String) -> String { KXL(key, "Uninstaller") }

/// Port of McUninstallWindowController: hosts the app list (940×610) and the uninstall details (780×482).
final class UNWindowController: KXBaseWindowController {
    private var listViewController: UNListViewController?
    private var detailViewController: UNDetailViewController?

    init() {
        let window = KXBaseWindowController.makeToolWindow(size: NSSize(width: 940, height: 610))
        super.init(window: window)
        let list = UNListViewController()
        listViewController = list
        window.contentViewController = list
        window.setContentSize(NSSize(width: 940, height: 610))
        window.center()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func toolWindowWillClose() {
        UNLocalAppListManager.shared.stopScaning = true
    }

    /// Shows the list and selects the app at `path` once it is listed.
    func showApp(atPath path: String) {
        showUninstallListView()
        listViewController?.select(appAtPath: path)
    }

    // MARK: UninstallWindowProtocol

    func showUninstallListView() {
        if listViewController == nil { listViewController = UNListViewController() }
        guard let window, let list = listViewController else { return }
        if window.contentViewController !== list { window.contentViewController = list }
        window.setContentSize(NSSize(width: 940, height: 610))
    }

    func showUninstallDetailView(soft: UNLocalApp) {
        if detailViewController == nil { detailViewController = UNDetailViewController() }
        guard let window, let detail = detailViewController else { return }
        window.contentViewController = detail
        window.setContentSize(NSSize(width: 780, height: 482))
        detail.soft = soft
    }

    func uninstallSoft(_ soft: UNLocalApp) {
        showUninstallListView()
        listViewController?.uninstallSoft(soft)
    }
}

/// Port of McUninstallViewController (KoiX version built on KXToolBrowser).
final class UNListViewController: KXBaseViewController {
    private var browser: KXToolBrowser!
    private var isUninstalling = false
    private var refreshPending = false
    private var lastCustomUninstallerAppPath: String?
    private var pendingSelectPath: String?
    private var permissionGuideWndController: KXPermissionGuideWndController?
    private let manager = UNLocalAppListManager.shared

    /// Shown once: "turn on leftover detection when an app is dragged to the Trash".
    private static let hasOpenUninstallTrashCheckWindow = "has_open_uninstall_trash_check_window"

    override func loadView() {
        browser = KXToolBrowser(title: KXLocalized("应用卸载", "Uninstaller"),
                                segments: [KXLocalized("名称", "Name"), KXLocalized("大小", "Size"), KXLocalized("上次使用", "Last used")])
        view = browser
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(windowDidBecomeKey(_:)), name: NSWindow.didBecomeKeyNotification, object: nil)
        center.addObserver(self, selector: #selector(onAppListChanged(_:)), name: UNUninstallNotice.listChanged, object: nil)
        center.addObserver(self, selector: #selector(progress(_:)), name: UNUninstallNotice.scanProgress, object: nil)
        browser.filterChanged = { [weak self] in self?.refreshUI() }
        browser.selectionChanged = { [weak self] item in self?.selectedApp(item) }
        browser.primary.title = KXLocalized("查看卸载详情", "Review uninstall")
        browser.primary.target = self
        browser.primary.action = #selector(review(_:))
        browser.refresh.target = self
        browser.refresh.action = #selector(scan(_:))
        scan(nil)
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    @objc private func windowDidBecomeKey(_ note: Notification) {
        // Back from a vendor uninstaller: rescan when the app is gone.
        guard (note.object as AnyObject?) === view.window, let path = lastCustomUninstallerAppPath,
              !FileManager.default.fileExists(atPath: path) else { return }
        lastCustomUninstallerAppPath = nil
        scan(nil)
    }

    /// `sender` set (Refresh button) or list stale: full scan; otherwise only new / removed apps.
    @objc private func scan(_ sender: Any?) {
        browser.refresh.isEnabled = false
        browser.filter.isEnabled = false
        browser.items = []
        browser.caption.stringValue = KXLocalized("正在查找已安装的应用和关联文件…", "Looking for installed applications and related files…")
        browser.headline.stringValue = KXLocalized("正在读取应用…", "Finding applications…")
        if sender != nil || manager.isNeedFullScanBecauseOvertime || manager.appsList.isEmpty {
            manager.scanAllAppsItemAsync(.name, ascending: true)
            return
        }
        refreshUI()
        DispatchQueue.global(qos: .userInitiated).async {
            self.manager.fastScan(.name, ascending: true)
            DispatchQueue.main.async {
                self.browser.refresh.isEnabled = true
                self.refreshUI()
            }
        }
    }

    @objc private func progress(_ note: Notification) {
        guard !refreshPending else { return }
        refreshPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            self.refreshPending = false
            self.refreshUI()
        }
    }

    @objc private func onAppListChanged(_ note: Notification) {
        let reason = note.userInfo?[UNUninstallNotice.keyListChangedReason] as? Int ?? 0
        if reason == UNUninstallNotice.reasonDel || reason == UNUninstallNotice.reasonPartialDel {
            isUninstalling = false
            openUninstallTrashCheckTips()
        }
        if reason == UNUninstallNotice.reasonScanEnd || reason == UNUninstallNotice.reasonDel || reason == UNUninstallNotice.reasonPartialDel {
            browser.refresh.isEnabled = true
        }
        refreshUI()
    }

    private func refreshUI() {
        var sort = UNSortType(rawValue: browser.filter.selectedSegment) ?? .name
        // Sizes are not known while scanning.
        if !browser.refresh.isEnabled && sort == .size { sort = .name }
        let apps = manager.appsListSorted(by: sort, ascending: sort == .name)
        let query = browser.search.stringValue
        var items: [KXToolItem] = []
        var total = 0
        for app in apps {
            let name = app.showName.isEmpty ? (app.appName ?? UNPath.lastComponent(app.bundlePath)) : app.showName
            if !query.isEmpty && !name.localizedCaseInsensitiveContains(query) && !(app.bundleID ?? "").localizedCaseInsensitiveContains(query) {
                continue
            }
            let item = KXToolItem()
            item.model = app
            item.name = name
            item.path = app.bundlePath
            item.image = app.icon
            item.detail = app.bundleID ?? app.bundlePath
            let ready = app.isScanComplete
            let bytes = ready ? app.totalSize : 0
            total += bytes
            item.value = ready ? KXSize(Int64(bytes)) : "…"
            if sort == .lastUsedDate, let date = app.lastUsedDate {
                item.detail = DateFormatter.localizedString(from: date, dateStyle: .medium, timeStyle: .none)
            }
            func groupSize(_ type: UNFileType) -> String { ready ? KXSize(Int64(app.groupByType(type)?.totalSize ?? 0)) : "…" }
            item.facts = [[KXLocalized("应用本体", "Application"), groupSize(.bundle)],
                          [KXLocalized("缓存", "Caches"), groupSize(.cache)],
                          [KXLocalized("偏好设置", "Preferences"), groupSize(.preference)],
                          [KXLocalized("支持文件", "App support"), groupSize(.support)]]
            items.append(item)
        }
        let size = total != 0 || browser.refresh.isEnabled ? KXSize(Int64(total)) : "…"
        browser.headline.stringValue = String(format: KXLocalized("%lu 个应用   ·   %@", "%lu apps   ·   %@"), items.count, size)
        browser.caption.stringValue = browser.refresh.isEnabled
            ? KXLocalized("选择应用，检查应用本体及关联文件。", "Select an app to review its related files.")
            : KXLocalized("正在计算应用和关联文件的大小…", "Calculating app and related file sizes…")
        browser.filter.isEnabled = browser.refresh.isEnabled
        browser.items = items
        selectPendingApp()
    }

    private func selectedApp(_ item: KXToolItem?) {
        let app = item?.model as? UNLocalApp
        browser.primary.isEnabled = (app?.isScanComplete ?? false) && !isUninstalling
        var description = item?.name ?? ""
        if let version = app?.version, !version.isEmpty, let name = item?.name { description = "\(name)   ·   \(version)" }
        browser.summary.stringValue = isUninstalling ? KXLocalized("正在卸载…", "Uninstalling…") : description
    }

    @objc private func review(_ sender: Any?) {
        guard let app = browser.selected?.model as? UNLocalApp, app.isScanComplete, !isUninstalling else { return }
        showDetailItemView(app)
    }

    // MARK: Selecting an app from outside

    func select(appAtPath path: String) {
        pendingSelectPath = path
        if isViewLoaded { selectPendingApp() }
    }

    private func selectPendingApp() {
        guard let path = pendingSelectPath else { return }
        let standardized = (path as NSString).standardizingPath
        guard let index = browser.items.firstIndex(where: { item in
            guard let app = item.model as? UNLocalApp else { return false }
            return app.bundlePath == standardized || app.otherSameBundleApps?.contains { $0.bundlePath == standardized } == true
        }), let table = Self.firstTable(in: browser) else { return }
        pendingSelectPath = nil
        table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        table.scrollRowToVisible(index)
    }

    private static func firstTable(in view: NSView) -> NSTableView? {
        for sub in view.subviews {
            if let table = sub as? NSTableView { return table }
            if let found = firstTable(in: sub) { return found }
        }
        return nil
    }

    // MARK: Trash leftover detection tips

    private var isFullDiskAccessAuthorized: Bool { KXFullDiskAccessManager.getFullDiskAuthorationStatus() == .authorized }

    private var isMonitorRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: KXConstants.monitorBundleID).isEmpty
    }

    /// After an uninstall: suggest Full Disk Access (and the status bar) so Trash leftovers can be detected.
    private func openUninstallTrashCheckTips() {
        let key = Self.hasOpenUninstallTrashCheckWindow
        guard !isFullDiskAccessAuthorized, !KXSharedDefaults.bool(key) else { return }
        let markShown = { KXSharedDefaults.set(true, key) }
        if isMonitorRunning {
            FullDiskAccessPermissionViewController.showFullDiskAccessRequest(
                withParentController: self,
                title: UNString("McUninstallWindowController_open_uninstall_trash_check_tips"),
                description: UNString("McUninstallWindowController_open_uninstall_trash_check_sub_tips"),
                windowHeight: 158,
                windowCloseBlock: markShown,
                okButtonBlock: { [weak self] in
                    markShown()
                    self?.openFullDiskPermissionGuideWindow()
                },
                cancelButtonBlock: {})
        } else {
            FullDiskAccessPermissionViewController.showFullDiskAccessRequest(
                withParentController: self,
                title: UNString("McUninstallWindowController_open_uninstall_trash_check_tips"),
                description: UNString("McUninstallWindowController_open_minotor_and_uninstall_trash_check_sub_tips"),
                okBtnTitle: UNString("McUninstallWindowController_open_minotor_and_uninstall_trash_check_btn_title"),
                windowHeight: 165,
                windowCloseBlock: markShown,
                okButtonBlock: { [weak self] in
                    markShown()
                    self?.openMonitor()
                    self?.openFullDiskPermissionGuideWindow()
                },
                cancelButtonBlock: {})
        }
    }

    private func openMonitor() {
        // Launch the monitor from the menu.
        KXMonitorLauncher.launch(arguments: ["1024"])
    }

    private func openFullDiskPermissionGuideWindow() {
        if permissionGuideWndController == nil {
            let image = NSImage(named: KXLanguage.isChinese ? "setstep_ch" : "setstep_en")
            let controller = KXPermissionGuideWndController(
                paraentCenterPos: centerPoint(),
                title: UNString("McUninstallWindowController_monitor_full_disk_access_guide_window_title"),
                descText: UNString("McUninstallWindowController_monitor_full_disk_access_guide_window_desc"),
                image: image, guideImageViewHeight: 680)
            controller.needCheckMonitorFullDiskAuthorizationStatus = true
            controller.settingButtonEvent = { KXFullDiskAccessManager.openFullDiskAuthPrefreence() }
            controller.finishButtonEvent = { [weak self] in
                guard let self else { return }
                if !self.isMonitorRunning { self.openMonitor() }
                if self.isFullDiskAccessAuthorized {
                    KXSharedDefaults.set(true, KXPrefKey.enableTrashWatch)
                    UNTrashWatch.shared.start()
                    KXSharedDefaults.post(KXConstants.Notification.monitorReloadPreferences)
                }
            }
            controller.cancelButtonEvent = {}
            permissionGuideWndController = controller
        }
        permissionGuideWndController?.loadWindow()
        permissionGuideWndController?.window?.makeKeyAndOrderFront(nil)
    }

    private func centerPoint() -> CGPoint {
        let frame = view.window?.frame ?? .zero
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    // MARK: Details / vendor uninstaller

    private func showDetailItemView(_ software: UNLocalApp) {
        if let uninstaller = UNUninstallerDetector.shared.detectUninstaller(for: software) {
            showCustomUninstallerAlert(software, uninstallerPath: uninstaller)
        } else {
            (view.window?.windowController as? UNWindowController)?.showUninstallDetailView(soft: software)
        }
    }

    private func showCustomUninstallerAlert(_ software: UNLocalApp, uninstallerPath: String) {
        let alert = NSAlert()
        alert.alertStyle = .informational
        let buttons = [alert.addButton(withTitle: UNString("McUninstallViewController_showCustomUninstallAlert_button_1")),
                       alert.addButton(withTitle: UNString("McUninstallViewController_showCustomUninstallAlert_button_2")),
                       alert.addButton(withTitle: UNString("McUninstallViewController_showCustomUninstallAlert_button_3"))]
        // The cancel button gets a focus ring on macOS 26.
        buttons.forEach { $0.focusRingType = .none }
        alert.messageText = String(format: UNString("McUninstallViewController_showCustomUninstallAlert_title"), software.showName)
        alert.informativeText = UNString("McUninstallViewController_showCustomUninstallAlert_subtitle")
        alert.icon = software.icon
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            if FileManager.default.fileExists(atPath: uninstallerPath) {
                lastCustomUninstallerAppPath = software.bundlePath
                NSWorkspace.shared.open(URL(fileURLWithPath: uninstallerPath))
            }
        case .alertSecondButtonReturn:
            (view.window?.windowController as? UNWindowController)?.showUninstallDetailView(soft: software)
        default:
            break
        }
    }

    // MARK: Uninstalling

    /// Returns true to continue (force quit) and false to cancel.
    private func showIsKillingAppAlert(_ appName: String, appPath: String) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.addButton(withTitle: UNString("McUninstallViewController_showIsKillingAppAlert_alert_1"))
        alert.addButton(withTitle: UNString("McUninstallViewController_showIsKillingAppAlert_alert_2"))
        alert.messageText = String(format: UNString("McUninstallViewController_showIsKillingAppAlert_NSString_3"), appName)
        alert.informativeText = UNString("McUninstallViewController_showIsKillingAppAlert_alert_4")
        alert.icon = NSWorkspace.shared.icon(forFile: appPath)
        return alert.runModal() != .alertFirstButtonReturn
    }

    func uninstallSoft(_ software: UNLocalApp) {
        // KoiX Cleaner Lite's status bar helper also counts as running.
        var running = runningInstances(of: software)
        if software.bundleID == "org.koix.cleaner.lite" {
            running += runningInstances(bundleId: "org.koix.cleaner.asmonitor", host: software)
        }
        if !running.isEmpty {
            guard showIsKillingAppAlert(software.showName, appPath: software.bundlePath) else { return }
            quit(running)
        }
        isUninstalling = true
        browser.refresh.isEnabled = false
        selectedApp(browser.selected)
        manager.uninstall(software)
    }

    /// Running copies whose bundle is selected for removal (VMware also when VM files are selected).
    private func runningInstances(of soft: UNLocalApp) -> [NSRunningApplication] {
        guard let id = soft.bundleID else { return [] }
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: id)
        guard !apps.isEmpty else { return [] }
        let bundles = soft.groupByType(.bundle)?.filePaths.filter(\.isSelected).map(\.path) ?? []
        var result = apps.filter { app in bundles.contains { $0 == app.bundleURL?.path } }
        if result.isEmpty, id == "com.vmware.fusion", soft.groupByType(.other)?.filePaths.contains(where: \.isSelected) == true {
            result = apps
        }
        return result
    }

    private func runningInstances(bundleId: String, host: UNLocalApp) -> [NSRunningApplication] {
        let bundles = host.groupByType(.bundle)?.filePaths.filter(\.isSelected).map(\.path) ?? []
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundleId).filter { app in
            guard let path = app.bundleURL?.path else { return false }
            return bundles.contains { path.contains($0) }
        }
    }

    /// "Force quit": port of -killAppOfBundle: (SIGKILL only when the executable matches).
    private func quit(_ apps: [NSRunningApplication]) {
        for app in apps {
            if app.forceTerminate() { continue }
            if let exe = app.executableURL?.path {
                McCoreFunction.shareCoreFuction().killProcessByID(app.processIdentifier, ifMatch: exe)
            }
        }
        // Give the processes a moment to exit before their bundle is moved.
        let deadline = Date().addingTimeInterval(2)
        while apps.contains(where: { !$0.isTerminated }) && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
    }
}

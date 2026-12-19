// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of KXMonitorController: owns the status item, feeds it with the stats and opens the popover.
@MainActor
final class MONMonitorController: NSObject, MONToolConfigureDelegate {
    private static let notchTipKey = "kKXMonitorControllerTip"

    private(set) var isShow = false
    private(set) var statusItem: NSStatusItem?
    private var statusView: MONStatusMonitorView!
    private var popover: MONPopoverController?
    private let upSpeedHistory = MONValueHistory(capacity: 32)
    private let downSpeedHistory = MONValueHistory(capacity: 32)
    private var upSpeed: Float = 0
    private var downSpeed: Float = 0
    private var lastSelectedTabIndex = 0
    private var isUserChangeLanguage = false
    private var statusInitType = 0
    private var diskModel: HWDiskModel?
    private var hardwareController: HWHardwareWindowController?
    private var notchTimer: Timer?
    private var diskTimer: Timer?
    private let updateDiskInfoQueue = DispatchQueue(label: "org.koix.cleaner.monitor.updateDiskInfo")
    // Also read by the nonisolated deinit, after the last reference is gone.
    nonisolated(unsafe) private var statObservers: [NSObjectProtocol] = []

    override init() {
        super.init()
        if UserDefaults.standard.string(forKey: "KXMonitorShowNetworkKey")?.isEmpty ?? true {
            UserDefaults.standard.set(true, forKey: "KXMonitorShowNetworkKey")
        }
        setupViews()
        setupViewNotification()
        MONTrashManager.shared.startTrashScan()
        updateDiskInfo()
    }

    deinit {
        DistributedNotificationCenter.default().removeObserver(self)
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        statObservers.forEach { NotificationCenter.default.removeObserver($0) }
    }

    // MARK: setup

    private func setupViewNotification() {
        let distributed = DistributedNotificationCenter.default()
        distributed.addObserver(self, selector: #selector(receivedLegacyStatusChanged(_:)),
                                name: Notification.Name(MONConst.legacyStatusChanged), object: nil)
        distributed.addObserver(self, selector: #selector(reloadPreferences(_:)),
                                name: Notification.Name(KXConstants.Notification.monitorReloadPreferences), object: nil)
        distributed.addObserver(self, selector: #selector(receiveDarkModeChanged(_:)),
                                name: Notification.Name(MONConst.appleInterfaceThemeChanged), object: nil)
        distributed.addObserver(self, selector: #selector(userChangeLanguage(_:)),
                                name: Notification.Name(MONConst.legacyUserLanguageChange), object: nil)
        distributed.addObserver(self, selector: #selector(userChangeLanguage(_:)),
                                name: Notification.Name(KXConstants.Notification.languageChanged), object: nil)
    }

    private func setupStatInfoObservers() {
        statObservers.forEach { NotificationCenter.default.removeObserver($0) }
        let center = NotificationCenter.default
        func observe(_ name: Notification.Name, _ block: @escaping @Sendable ([String: Any]) -> Void) -> NSObjectProtocol {
            center.addObserver(forName: name, object: nil, queue: nil) { note in
                guard let info = note.object as? [String: Any] else { return }
                block(info)
            }
        }
        statObservers = [
            observe(STATNotification.memory) { [weak self] info in
                guard let sizes = info["SizeArray"] as? [NSNumber], sizes.count > 5 else { return }
                let total = sizes[4].uint64Value
                guard total > 0 else { return }
                let used = total > sizes[5].uint64Value ? total - sizes[5].uint64Value : 0
                let rate = Double(used) / Double(total)
                DispatchQueue.main.async {
                    guard let view = self?.statusView else { return }
                    if (view.ramUsed * 100).rounded() != (rate * 100).rounded() { view.setRamUsed(rate) }
                }
            },
            observe(STATNotification.network) { [weak self] info in
                let up = (info["UpSpeed"] as? NSNumber)?.floatValue ?? 0
                let down = (info["DownSpeed"] as? NSNumber)?.floatValue ?? 0
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.upSpeed = up
                    self.downSpeed = down
                    self.upSpeedHistory.feed(Double(up))
                    self.downSpeedHistory.feed(Double(down))
                    self.statusView.setUpSpeed(up)
                    self.statusView.setDownSpeed(down)
                }
            },
            observe(STATNotification.temperature) { [weak self] info in
                let temp = (info["CpuTemp"] as? NSNumber)?.doubleValue ?? 0
                DispatchQueue.main.async { self?.statusView.setTemperatureValue(temp) }
            },
            observe(STATNotification.fan) { [weak self] info in
                var fanSpeed: Float = 0
                for fan in info["fanArray"] as? [[String: Any]] ?? [] {
                    fanSpeed = max(fanSpeed, (fan["fanSpeed"] as? NSNumber)?.floatValue ?? 0)
                }
                DispatchQueue.main.async { self?.statusView.setFanSpeedValue(fanSpeed) }
            },
            observe(STATNotification.cpu) { [weak self] info in
                let usage = (info["CpuUsage"] as? NSNumber)?.doubleValue ?? 0
                DispatchQueue.main.async { self?.statusView.setCpuUsed(usage) }
            },
            observe(STATNotification.gpu) { [weak self] info in
                let usage = (info["usage"] as? NSNumber)?.doubleValue ?? 0
                DispatchQueue.main.async { self?.statusView.setGpuUsed(usage) }
            },
        ]
    }

    private func setupViews() {
        setupStatusItem()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, self.notchTimer == nil, HWMachineModel.isLiquidScreen() else { return }
            let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.processAnimate() }
            }
            RunLoop.main.add(timer, forMode: .common)
            self.notchTimer = timer
        }
    }

    /// Notch Macs: warn once when the status item is hidden behind the camera housing.
    private func processAnimate() {
        let alreadyTip = UserDefaults.standard.bool(forKey: Self.notchTipKey)
        guard let window = statusView.window, !window.occlusionState.contains(.visible), !alreadyTip else { return }
        UserDefaults.standard.set(true, forKey: Self.notchTipKey)
        notchTimer?.invalidate()
        notchTimer = nil
        alert()
    }

    private func alert() {
        let alert = NSAlert()
        alert.messageText = MONL("状态栏可能被刘海屏遮挡，尝试显示更少的图标或关闭其余不使用的状态栏图标")
        if statusView.statusNum <= 1 {
            alert.addButton(withTitle: MONL("好的"))
        } else {
            alert.addButton(withTitle: MONL("偏好设置"))
            alert.addButton(withTitle: MONL("好的"))
        }
        let result = alert.runModal()
        if statusView.statusNum > 1, result == .alertFirstButtonReturn {
            MONMainApp.showPreferences()
        }
    }

    private func setupStatusItem() {
        statusView = MONStatusMonitorView(frame: NSRect(x: 0, y: 0, width: 22, height: 22))
        statusView.mouseDownBlock = { [weak self] in
            guard let self else { return }
            let popover = self.setupPopover()
            popover.statusItem = self.statusItem
            if popover.bubbleWindow?.isVisible == true {
                popover.dismissPopover()
            } else {
                STATMonitor.shared.isTrayPageOpen = true
                popover.showPopover()
            }
        }
        CFPreferencesAppSynchronize(KXConstants.mainBundleID as CFString)
        statusInitType = KXSharedDefaults.integer(KXPrefKey.showMonitorCfg,
                                                  default: KXStatusType.bootShow | KXStatusType.global | KXStatusType.use | KXStatusType.logo)
        if statusItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.button?.title = ""
            item.button?.toolTip = ""
            // The original used a custom view for the status item (still supported).
            item.view = statusView
            statusItem = item
        }
        // Apply the content on the next loop so the menu bar appearance is resolved (macOS 26).
        let type = statusInitType
        DispatchQueue.main.async { self.statusView.setStatusType(type) }
    }

    private func setupPopover() -> MONPopoverController {
        if isUserChangeLanguage {
            isUserChangeLanguage = false
            popover?.dismissPopover()
            popover = nil
        }
        if let popover { return popover }
        let popover = MONPopoverController()
        popover.statusView = statusView
        let networkVC = popover.systemFeatureViewController!
        networkVC.upSpeedHistory = upSpeedHistory
        networkVC.downSpeedHistory = downSpeedHistory
        networkVC.upSpeed = upSpeed
        networkVC.downSpeed = downSpeed
        networkVC.delegate = self
        popover.tabViewController.setTabIndex(lastSelectedTabIndex)
        popover.dismissCompletion = nil
        self.popover = popover
        return popover
    }

    // MARK: show / dismiss

    func load() { show() }

    func show() {
        setupStatInfoObservers()
        STATMonitor.shared.trayType = statusInitType
        isShow = true
        STATMonitor.shared.startRunMonitor()
        startTimerToUpdateDiskInfo()
    }

    func dismiss() {
        popover?.dismissPopover()
        statObservers.forEach { NotificationCenter.default.removeObserver($0) }
        statObservers = []
        STATMonitor.shared.stopRunMonitor()
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
        statusItem = nil
        isShow = false
    }

    // MARK: disk

    private func startTimerToUpdateDiskInfo() {
        diskTimer?.invalidate()
        let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
            // Scheduled on RunLoop.main below.
            MainActor.assumeIsolated {
                let monitor = STATMonitor.shared
                if monitor.trayType & KXStatusType.disk != 0 || monitor.isTrayPageOpen { self?.updateDiskInfo() }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        diskTimer = timer
        timer.fire()
    }

    private func updateDiskInfo() {
        if diskModel == nil { diskModel = HWDiskModel() }
        guard let diskModel else { return }
        updateDiskInfoQueue.async { [weak self] in
            diskModel.getHardWareInfo()
            var dict: [String: Any] = [:]
            for zone in diskModel.diskZoneArr where zone.isMainDisk {
                let used: UInt64 = zone.maxSize > zone.leftSize ? UInt64(zone.maxSize - zone.leftSize) : 0
                if zone.maxSize > 0 {
                    dict["used"] = NSNumber(value: used)
                    dict["total"] = NSNumber(value: UInt64(zone.maxSize))
                    let rate = Double(used) / Double(zone.maxSize)
                    DispatchQueue.main.async { self?.statusView.setDiskUsed(rate) }
                    break
                }
            }
            NotificationCenter.default.post(name: MONConst.updateDiskInfo, object: dict)
        }
    }

    // MARK: notifications

    /// Main app changed the status bar items (KXConstants.Notification.monitorReloadPreferences).
    @objc nonisolated private func reloadPreferences(_ note: Notification) {
        DispatchQueue.main.async {
            CFPreferencesAppSynchronize(KXConstants.mainBundleID as CFString)
            let type = KXSharedDefaults.integer(KXPrefKey.showMonitorCfg, default: self.statusInitType)
            self.applyStatusType(type)
        }
    }

    /// Original "StatusChangedNotification" (userInfo["type"]).
    @objc nonisolated private func receivedLegacyStatusChanged(_ note: Notification) {
        let type = (note.userInfo?["type"] as? NSNumber)?.intValue
        DispatchQueue.main.async {
            guard let type else { return }
            self.applyStatusType(type)
        }
    }

    private func applyStatusType(_ type: Int) {
        // The status bar was turned off in Preferences: quit.
        if type & KXStatusType.use == 0 {
            NSApp.terminate(nil)
            return
        }
        statusView.setStatusType(type)
        STATMonitor.shared.trayType = type
        if type & KXStatusType.disk != 0 { updateDiskInfo() }
    }

    @objc nonisolated private func receiveDarkModeChanged(_ note: Notification) {
        DispatchQueue.main.async { self.statusView.onDarkModeChange() }
    }

    @objc nonisolated private func userChangeLanguage(_ note: Notification) {
        DispatchQueue.main.async {
            self.isUserChangeLanguage = true
            self.hardwareController?.close()
            self.hardwareController = nil
        }
    }

    // MARK: MONToolConfigureDelegate

    func showHardwareWindow() {
        if hardwareController == nil {
            let controller = HWHardwareWindowController()
            controller.onWindowWillDismiss = { [weak self] in self?.hardwareController = nil }
            hardwareController = controller
        }
        NSApp.activate(ignoringOtherApps: true)
        hardwareController?.showWindow(nil)
        hardwareController?.window?.makeKeyAndOrderFront(nil)
        hardwareController?.window?.center()
    }
}

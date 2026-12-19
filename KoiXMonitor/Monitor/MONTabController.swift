// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Pill-shaped tab switcher: a soft track with a raised thumb under the selected title,
/// and an optional red dot on a tab until it was opened once.
private final class MONTabSwitcher: NSView {
    var titles: [String] = [] { didSet { needsDisplay = true } }
    var selectedIndex = 0 { didSet { needsDisplay = true } }
    var onSelect: ((Int) -> Void)?
    /// Title -> UserDefaults key marking the tab as seen.
    var redPointKeys: [String: String] = [:]

    override var isFlipped: Bool { true }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    private func segmentRect(_ index: Int) -> NSRect {
        let width = bounds.width / CGFloat(max(1, titles.count))
        return NSRect(x: CGFloat(index) * width, y: 0, width: width, height: bounds.height)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        for index in titles.indices where segmentRect(index).contains(point) {
            guard index != selectedIndex else { return }
            selectedIndex = index
            onSelect?(index)
            return
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.kxFill.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 9, yRadius: 9).fill()

        if titles.indices.contains(selectedIndex) {
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.12)
            shadow.shadowOffset = NSSize(width: 0, height: -1)
            shadow.shadowBlurRadius = 2
            shadow.set()
            NSColor.kxRaised.setFill()
            NSBezierPath(roundedRect: segmentRect(selectedIndex).insetBy(dx: 2, dy: 2), xRadius: 7, yRadius: 7).fill()
            NSGraphicsContext.restoreGraphicsState()
        }

        for (index, title) in titles.enumerated() {
            let selected = index == selectedIndex
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 12.5, weight: selected ? .semibold : .regular),
                .foregroundColor: selected ? NSColor.labelColor : NSColor.secondaryLabelColor,
            ]
            let rect = segmentRect(index)
            let size = (title as NSString).size(withAttributes: attrs)
            let origin = NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2)
            (title as NSString).draw(at: origin, withAttributes: attrs)
            if selected { markSeen(title) }
            if needsRedPoint(title) {
                NSColor.systemRed.setFill()
                NSBezierPath(ovalIn: NSRect(x: origin.x + size.width + 3, y: origin.y + 1, width: 6, height: 6)).fill()
            }
        }
    }

    private func needsRedPoint(_ title: String) -> Bool {
        guard let key = redPointKeys[title] else { return false }
        return !UserDefaults.standard.bool(forKey: key)
    }

    private func markSeen(_ title: String) {
        guard let key = redPointKeys[title], !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
    }

    // Accessibility: expose the switcher as a tab group whose tabs can be pressed.
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .tabGroup }
    override func accessibilityChildren() -> [Any]? {
        titles.indices.map { MONTabAccessibilityElement(index: $0, switcher: self) }
    }

    fileprivate func accessibilityFrame(ofSegment index: Int) -> NSRect { segmentRect(index) }

    fileprivate func press(_ index: Int) {
        guard titles.indices.contains(index), index != selectedIndex else { return }
        selectedIndex = index
        onSelect?(index)
    }
}

/// One pressable tab of `MONTabSwitcher` for VoiceOver and other assistive apps.
private final class MONTabAccessibilityElement: NSAccessibilityElement {
    private let index: Int
    private weak var switcher: MONTabSwitcher?

    init(index: Int, switcher: MONTabSwitcher) {
        self.index = index
        self.switcher = switcher
        super.init()
        setAccessibilityRole(.radioButton)
        setAccessibilityLabel(switcher.titles[index])
        setAccessibilityParent(switcher)
        setAccessibilityFrameInParentSpace(switcher.accessibilityFrame(ofSegment: index))
        setAccessibilityValue(index == switcher.selectedIndex)
    }

    override func accessibilityPerformPress() -> Bool {
        switcher?.press(index)
        return true
    }
}

/// The 340 x 500 popover content (two tabs on top, launcher
/// bar at the bottom: settings menu, "打开 KoiX Cleaner", feedback).
final class MONTabController: NSViewController {
    private static let normalViewHeight: CGFloat = 500

    let viewControllers: [NSViewController]
    private let titles: [String]
    private(set) var tabIndex = 0
    private static let tabBarHeight: CGFloat = 54
    private static let bottomBarHeight: CGFloat = 52

    private var tabSwitcher: MONTabSwitcher!
    private var launchSettingsBtn: NSButton!
    private var updateRedpointForSettings: NSView?
    private var currentController: NSViewController?
    private var currentConstraints: [NSLayoutConstraint] = []
    private var aboutWindowController: MONAboutWindowController?

    init(controllers: [NSViewController], titles: [String]) {
        precondition(controllers.count == titles.count, "tabViewController controllers and titles must match")
        viewControllers = controllers
        self.titles = titles
        super.init(nibName: nil, bundle: nil)
        // Load every controller's view up front so each tab item has its view.
        controllers.forEach { _ = $0.view }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func loadView() {
        var rect = NSRect(x: 0, y: 0, width: 340, height: Self.normalViewHeight)
        if MONOwlBridge.guideViewShowType != .none { rect.size.height += 54 }
        let view = NSView(frame: rect)
        view.wantsLayer = true
        view.layer?.cornerRadius = KXCommonHelper.isMacOS11() ? 10 : 5
        view.layer?.masksToBounds = true
        self.view = view
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupSegment()
        setupLauncherView()
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(receiveAboutOpenNotification(_:)),
                                                            name: Notification.Name(MONConst.openAbout), object: nil)
    }

    deinit { DistributedNotificationCenter.default().removeObserver(self) }

    override func viewWillAppear() {
        super.viewWillAppear()
        updateWindowFrameWithShowOwlGuideState()
        updateRedpointForSettings?.isHidden = !checkVersionUpdate()
    }

    private func updateWindowFrameWithShowOwlGuideState() {
        let currentHeight = view.frame.size.height
        var frame = NSRect(x: 0, y: 0, width: 340, height: Self.normalViewHeight)
        if MONOwlBridge.guideViewShowType != .none { frame.size.height += 54 }
        view.frame = frame
        guard abs(currentHeight - frame.size.height) > 10, let window = view.window else { return }
        var windowFrame = window.frame
        let top = windowFrame.maxY
        windowFrame.size.height = frame.size.height + 6
        windowFrame.origin.y = top - windowFrame.size.height
        window.setFrame(windowFrame, display: true)
    }

    private func setupSegment() {
        let switcher = MONTabSwitcher()
        tabSwitcher = switcher
        switcher.titles = titles
        // Red dot on the "系统功能" tab until it was opened once.
        if let title = titles.first(where: { $0 == MONL("系统功能") }) {
            switcher.redPointKeys = [title: "kKoiXCleanerMonitorDidClickedSystemFunctionTabForAutomatic"]
        }
        switcher.selectedIndex = tabIndex
        switcher.onSelect = { [weak self] index in self?.selectTab(index) }
        view.monAdd(switcher)
        MONActivate([
            switcher.topAnchor.constraint(equalTo: view.topAnchor, constant: 14),
            switcher.leftAnchor.constraint(equalTo: view.leftAnchor, constant: 14),
            switcher.rightAnchor.constraint(equalTo: view.rightAnchor, constant: -14),
            switcher.heightAnchor.constraint(equalToConstant: 30),
        ])
        if !viewControllers.isEmpty { show(viewControllers[tabIndex]) }
    }

    private func setupLauncherView() {
        let separator = NSBox()
        separator.boxType = .separator
        view.monAdd(separator)

        launchSettingsBtn = KXIconButton(symbol: "gearshape", label: MONL("偏好设置"),
                                         target: self, action: #selector(onLaunchSettings))
        view.monAdd(launchSettingsBtn)

        let redpoint = KXFillView(.systemRed, radius: 3)
        view.monAdd(redpoint)
        redpoint.isHidden = !checkVersionUpdate()
        updateRedpointForSettings = redpoint

        let launchKoiXCleanerBtn = KXPillButton(MONL("打开 KoiX Cleaner"), primary: false,
                                                target: self, action: #selector(onLaunchKoiXCleaner))
        view.monAdd(launchKoiXCleanerBtn)

        let feedbackBtn = KXIconButton(symbol: "bubble.left", label: KXText("反馈", "Feedback"),
                                       target: self, action: #selector(onLaunchFeedBack))
        view.monAdd(feedbackBtn)

        let barCenter = view.bottomAnchor
        MONActivate([
            separator.leftAnchor.constraint(equalTo: view.leftAnchor),
            separator.rightAnchor.constraint(equalTo: view.rightAnchor),
            separator.bottomAnchor.constraint(equalTo: barCenter, constant: -Self.bottomBarHeight),
            launchSettingsBtn.leftAnchor.constraint(equalTo: view.leftAnchor, constant: 10),
            launchSettingsBtn.centerYAnchor.constraint(equalTo: barCenter, constant: -Self.bottomBarHeight / 2),
            launchSettingsBtn.widthAnchor.constraint(equalToConstant: 30),
            launchSettingsBtn.heightAnchor.constraint(equalToConstant: 30),
            redpoint.rightAnchor.constraint(equalTo: launchSettingsBtn.rightAnchor, constant: -5),
            redpoint.topAnchor.constraint(equalTo: launchSettingsBtn.topAnchor, constant: 5),
            redpoint.widthAnchor.constraint(equalToConstant: 6),
            redpoint.heightAnchor.constraint(equalToConstant: 6),
            launchKoiXCleanerBtn.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            launchKoiXCleanerBtn.centerYAnchor.constraint(equalTo: launchSettingsBtn.centerYAnchor),
            launchKoiXCleanerBtn.heightAnchor.constraint(equalToConstant: 28),
            launchKoiXCleanerBtn.widthAnchor.constraint(greaterThanOrEqualToConstant: 140),
            feedbackBtn.rightAnchor.constraint(equalTo: view.rightAnchor, constant: -10),
            feedbackBtn.centerYAnchor.constraint(equalTo: launchSettingsBtn.centerYAnchor),
            feedbackBtn.widthAnchor.constraint(equalToConstant: 30),
            feedbackBtn.heightAnchor.constraint(equalToConstant: 30),
        ])
    }

    // MARK: tabs

    var selectedController: NSViewController? {
        viewControllers.isEmpty ? nil : viewControllers[tabIndex]
    }

    func setTabIndex(_ index: Int) {
        guard index >= 0, index < viewControllers.count else { return }
        tabIndex = index
        if isViewLoaded {
            tabSwitcher.selectedIndex = index
            show(viewControllers[index])
        }
    }

    func setSelectedController(_ controller: NSViewController) {
        if let index = viewControllers.firstIndex(of: controller) { setTabIndex(index) }
    }

    private func selectTab(_ index: Int) {
        guard index >= 0, index < viewControllers.count else { return }
        tabIndex = index
        if currentController === viewControllers[index] { return }
        show(viewControllers[index])
    }

    private func show(_ controller: NSViewController) {
        if let currentController {
            NSLayoutConstraint.deactivate(currentConstraints)
            currentController.view.removeFromSuperview()
        }
        view.monAdd(controller.view)
        currentConstraints = [
            controller.view.widthAnchor.constraint(equalTo: view.widthAnchor),
            controller.view.leftAnchor.constraint(equalTo: view.leftAnchor),
            controller.view.topAnchor.constraint(equalTo: view.topAnchor, constant: Self.tabBarHeight),
            controller.view.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -Self.bottomBarHeight),
        ]
        MONActivate(currentConstraints)
        currentController = controller
    }

    // MARK: version (no update check in KoiX: never set)

    private func checkVersionUpdate() -> Bool {
        let defaults = UserDefaults.standard
        guard let newVersion = defaults.string(forKey: MONConst.kKoiXCleanerNewVersion) else { return false }
        if let ignored = defaults.string(forKey: MONConst.kIgnoreKoiXCleanerNewVersion), ignored == newVersion { return false }
        let mainVersion = MONMainApp.bundleURL.flatMap { Bundle(url: $0) }?.infoDictionary?["CFBundleShortVersionString"] as? String
        let info = defaults.dictionary(forKey: MONConst.kKoiXCleanerNewVersionInfo)
        guard let mainVersion, let latest = info?["version"] as? String else { return false }
        return latest.compareVersion(mainVersion)
    }

    // MARK: actions

    private func notifyDismissPopover() {
        NotificationCenter.default.post(name: MONConst.popoverDismiss, object: nil)
    }

    @objc private func onLaunchSettings() {
        let needUpdate = checkVersionUpdate()
        let menu = NSMenu()
        let about = NSMenuItem(title: MONL("关于 KoiX Cleaner"), action: #selector(rightAboutAction(_:)), keyEquivalent: "")
        let preference = NSMenuItem(title: MONL("偏好设置"), action: #selector(rightOpenPreference(_:)), keyEquivalent: "")
        let quit = NSMenuItem(title: MONL("退出状态栏"), action: #selector(rightQuitAction(_:)), keyEquivalent: "")
        for item in [about, preference, quit] {
            item.target = self
            if needUpdate { item.image = NSImage(named: "redpoint_transparent") }
        }
        menu.addItem(.separator())
        menu.addItem(about)
        menu.addItem(.separator())
        menu.addItem(preference)
        menu.addItem(.separator())
        menu.addItem(quit)

        let frame = launchSettingsBtn.frame
        let origin = launchSettingsBtn.superview?.convert(frame.origin, to: nil) ?? frame.origin
        guard let window = launchSettingsBtn.window,
              let event = NSEvent.mouseEvent(with: .leftMouseDown, location: origin, modifierFlags: [],
                                             timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                             eventNumber: 0, clickCount: 1, pressure: 1) else {
            menu.popUp(positioning: nil, at: frame.origin, in: launchSettingsBtn.superview)
            return
        }
        NSMenu.popUpContextMenu(menu, with: event, for: launchSettingsBtn)
    }

    @objc private func onLaunchKoiXCleaner() {
        UserDefaults.standard.set(true, forKey: "MONITOR_OPEN_KOIX_CLEANER_505")
        MONMainApp.showMainWindow()
        notifyDismissPopover()
    }

    @objc private func onLaunchFeedBack() {
        NSWorkspace.shared.open(KXConstants.feedbackURL)
        notifyDismissPopover()
    }

    @objc private func rightOpenPreference(_ sender: Any?) {
        MONMainApp.showPreferences()
        notifyDismissPopover()
    }

    @objc private func receiveAboutOpenNotification(_ note: Notification) {
        DispatchQueue.main.async { self.rightAboutAction(nil) }
    }

    @objc private func rightAboutAction(_ sender: Any?) {
        if aboutWindowController == nil {
            aboutWindowController = MONAboutWindowController()
            aboutWindowController?.window?.center()
        }
        NSApp.activate(ignoringOtherApps: true)
        aboutWindowController?.showWindow(self)
        notifyDismissPopover()
    }

    @objc private func rightQuitAction(_ sender: Any?) {
        notifyDismissPopover()
        var terminate = true
        CFPreferencesAppSynchronize(KXConstants.mainBundleID as CFString)
        let trashSizeWatch = KXSharedDefaults.bool(KXPrefKey.enableTrashSizeWatch, default: true)
        if KXSharedDefaults.bool(MONConst.isWatchingVideo) || KXSharedDefaults.bool(MONConst.isWatchingAudio)
            || KXSharedDefaults.bool(MONConst.isWatchingScreen) || KXSharedDefaults.bool(KXPrefKey.enableTrashWatch)
            || trashSizeWatch {
            let alert = NSAlert()
            alert.alertStyle = .informational
            alert.messageText = MONL("关闭状态栏后，所有功能（包括自动检测卸载残留，摄像头使用提醒等）都不再生效。确定关闭吗？")
            alert.addButton(withTitle: MONL("取消"))
            alert.addButton(withTitle: MONL("退出状态栏"))
            NSApp.activate(ignoringOtherApps: true)
            terminate = alert.runModal() != .alertFirstButtonReturn
        }
        if terminate {
            NSLog("[KoiXMonitor] user quit the status bar")
            NSApp.terminate(nil)
        }
    }
}

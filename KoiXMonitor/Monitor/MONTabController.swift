// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of KXBaseLineSegmentedCell: text tabs with an orange underline and an optional red dot.
private final class MONBaseLineSegmentedCell: NSSegmentedCell {
    private static let selectedLineWidth: CGFloat = 1.5
    private static let divisionLineWidth: CGFloat = 1
    private var redPointDict: [String: String] = [:]

    func updateCellRedPointInfo(_ dict: [String: String]) { redPointDict = dict }

    override func drawSegment(_ segment: Int, inFrame frame: NSRect, with controlView: NSView) {
        var frame = frame
        frame.origin.y += 1
        let selected = segment == selectedSegment
        let color = selected ? KXAppThemeHelper.getTitleColor() : NSColor(hex: 0x94979B)
        let font = selected ? NSFontHelper.getRegularSystemFont(14) : NSFontHelper.getLightSystemFont(14)
        color.set()
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingHead
        let attributes: [NSAttributedString.Key: Any] = [.paragraphStyle: paragraph, .foregroundColor: color, .font: font]
        frame.origin.y += 2
        let label = self.label(forSegment: segment) ?? ""
        let lineHeight = ceil(font.ascender - font.descender + font.leading)
        let drawRect = frame.insetBy(dx: 0, dy: (frame.size.height - lineHeight) / 2 - 1)
        (label as NSString).draw(in: drawRect, withAttributes: attributes)

        if selected {
            saveSegmentSelectedState(label)
            let labelRect = (label as NSString).boundingRect(with: frame.size, options: [], attributes: attributes)
            let lineX = frame.origin.x + (frame.size.width - labelRect.size.width) / 2
            let lineY: CGFloat = NSGraphicsContext.current?.isFlipped == true ? frame.size.height - Self.divisionLineWidth : 0
            NSColor(hex: 0xFFAA09).set()
            let line = NSBezierPath()
            line.move(to: NSPoint(x: lineX, y: lineY - Self.selectedLineWidth))
            line.line(to: NSPoint(x: lineX + labelRect.size.width, y: lineY - Self.selectedLineWidth))
            line.lineWidth = Self.selectedLineWidth
            line.stroke()
        }
        if needShowRedPoint(label) {
            NSImage(named: "redpoint")?.draw(in: NSRect(x: frame.maxX - 15, y: frame.minY + 10, width: 10, height: 10))
        }
    }

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView) {
        drawInterior(withFrame: cellFrame, in: controlView)
    }

    private func needShowRedPoint(_ title: String) -> Bool {
        guard let key = redPointDict[title] else { return false }
        return !UserDefaults.standard.bool(forKey: key)
    }

    private func saveSegmentSelectedState(_ title: String) {
        guard let key = redPointDict[title], !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
    }
}

/// Port of KXBaseLineSegmentedControl.
private final class MONBaseLineSegmentedControl: NSSegmentedControl {
    override class var cellClass: AnyClass? {
        get { MONBaseLineSegmentedCell.self }
        set {}
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        if !(cell is MONBaseLineSegmentedCell) { cell = MONBaseLineSegmentedCell() }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Draw only the segments (text + underline), never the system bezel.
    override func draw(_ dirtyRect: NSRect) {
        guard let cell = cell as? MONBaseLineSegmentedCell else { return super.draw(dirtyRect) }
        for index in 0..<segmentCount {
            cell.drawSegment(index, inFrame: segmentFrame(index), with: self)
        }
    }

    private func segmentFrame(_ index: Int) -> NSRect {
        let width = self.width(forSegment: index)
        return NSRect(x: CGFloat(index) * width, y: 0, width: width, height: bounds.size.height)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        for index in 0..<segmentCount where segmentFrame(index).contains(point) {
            selectedSegment = index
            sendAction(action, to: target)
            break
        }
    }

    func updateRedPointInfo(_ dict: [String: String]) {
        (cell as? MONBaseLineSegmentedCell)?.updateCellRedPointInfo(dict)
    }
}

/// Port of KXMonitorTabController: the 340 x 500 popover content (two tabs on top, launcher
/// bar at the bottom: settings menu, "打开 KoiX Cleaner", feedback).
final class MONTabController: NSViewController {
    private static let normalViewHeight: CGFloat = 500

    let viewControllers: [NSViewController]
    private let titles: [String]
    private(set) var tabIndex = 0
    private var segmentedControl: MONBaseLineSegmentedControl!
    private var divisionLineView: NSView!
    private var bottomContainerView: NSView!
    private var launchSettingsBtn: NSButton!
    private var updateRedpointForSettings: NSImageView?
    private var signImageView: NSImageView?
    private var currentController: NSViewController?
    private var currentConstraints: [NSLayoutConstraint] = []
    private var aboutWindowController: MONAboutWindowController?

    init(controllers: [NSViewController], titles: [String]) {
        precondition(controllers.count == titles.count, "tabViewController controllers and titles must match")
        viewControllers = controllers
        self.titles = titles
        super.init(nibName: nil, bundle: nil)
        // The original assigned every controller's view to its tab item up front.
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

    override func viewWillLayout() {
        super.viewWillLayout()
        KXAppThemeHelper.setDivideLineColorFor(divisionLineView)
        bottomContainerView.layer?.backgroundColor = KXAppThemeHelper.getMonitorTabBottomBgColor().cgColor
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
        divisionLineView = NSView()
        view.monAdd(divisionLineView)
        segmentedControl = MONBaseLineSegmentedControl(frame: NSRect(x: 0, y: 0, width: 180, height: 43))
        view.monAdd(segmentedControl)
        segmentedControl.focusRingType = .none
        segmentedControl.target = self
        segmentedControl.action = #selector(onClickSegmentControl(_:))
        segmentedControl.segmentCount = titles.count
        let width = 180 / CGFloat(max(1, viewControllers.count))
        for (index, title) in titles.enumerated() {
            segmentedControl.setLabel(title, forSegment: index)
            segmentedControl.setWidth(width, forSegment: index)
            // Red dot on the "系统功能" tab until it was opened once.
            if title == MONL("系统功能") {
                segmentedControl.updateRedPointInfo([title: "kKoiXCleanerMonitorDidClickedSystemFunctionTabForAutomatic"])
            }
        }
        segmentedControl.selectedSegment = tabIndex
        MONActivate([
            segmentedControl.widthAnchor.constraint(equalToConstant: 180),
            segmentedControl.heightAnchor.constraint(equalToConstant: 43),
            segmentedControl.leftAnchor.constraint(equalTo: view.leftAnchor, constant: 5),
            segmentedControl.topAnchor.constraint(equalTo: view.topAnchor),
            divisionLineView.widthAnchor.constraint(equalTo: view.widthAnchor),
            divisionLineView.leftAnchor.constraint(equalTo: view.leftAnchor),
            divisionLineView.heightAnchor.constraint(equalToConstant: 1),
            divisionLineView.topAnchor.constraint(equalTo: segmentedControl.bottomAnchor),
        ])
        if !viewControllers.isEmpty { show(viewControllers[tabIndex]) }
    }

    private func setupLauncherView() {
        bottomContainerView = KXViewHelper.createPureColorView(KXAppThemeHelper.getMonitorTabBottomBgColor())
        view.monAdd(bottomContainerView)

        launchSettingsBtn = KXViewHelper.createNormalButton()
        launchSettingsBtn.image = NSImage(named: "koix_cleaner_setting")
        launchSettingsBtn.target = self
        launchSettingsBtn.action = #selector(onLaunchSettings)
        view.monAdd(launchSettingsBtn)

        let redpoint = NSImageView()
        redpoint.image = NSImage(named: "redpoint2")
        view.monAdd(redpoint)
        redpoint.isHidden = !checkVersionUpdate()
        updateRedpointForSettings = redpoint

        let launchKoiXCleanerBtn = KXOpenButton()
        launchKoiXCleanerBtn.font = NSFontHelper.getRegularSystemFont(12)
        launchKoiXCleanerBtn.title = MONL("打开 KoiX Cleaner")
        launchKoiXCleanerBtn.target = self
        launchKoiXCleanerBtn.action = #selector(onLaunchKoiXCleaner)
        view.monAdd(launchKoiXCleanerBtn)

        let sign = NSImageView(frame: NSRect(x: 0, y: 0, width: 6, height: 6))
        sign.image = NSImage(named: "Ellipse")
        launchKoiXCleanerBtn.monAdd(sign)
        sign.isHidden = true
        signImageView = sign

        let feedbackBtn = KXViewHelper.createNormalButton()
        feedbackBtn.image = NSImage(named: "koix_cleaner_feedback")
        feedbackBtn.target = self
        feedbackBtn.action = #selector(onLaunchFeedBack)
        feedbackBtn.isBordered = false
        view.monAdd(feedbackBtn)

        MONActivate([
            launchSettingsBtn.leftAnchor.constraint(equalTo: view.leftAnchor, constant: 13),
            launchSettingsBtn.centerYAnchor.constraint(equalTo: bottomContainerView.centerYAnchor),
            launchSettingsBtn.widthAnchor.constraint(equalToConstant: 32),
            launchSettingsBtn.heightAnchor.constraint(equalToConstant: 32),
            redpoint.leftAnchor.constraint(equalTo: launchSettingsBtn.leftAnchor, constant: 20),
            redpoint.bottomAnchor.constraint(equalTo: launchSettingsBtn.topAnchor, constant: 8),
            redpoint.widthAnchor.constraint(equalToConstant: 6),
            redpoint.heightAnchor.constraint(equalToConstant: 6),
            launchKoiXCleanerBtn.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            launchKoiXCleanerBtn.centerYAnchor.constraint(equalTo: bottomContainerView.centerYAnchor),
            launchKoiXCleanerBtn.widthAnchor.constraint(equalToConstant: 130),
            launchKoiXCleanerBtn.heightAnchor.constraint(equalToConstant: 28),
            sign.centerYAnchor.constraint(equalTo: launchKoiXCleanerBtn.centerYAnchor),
            sign.leftAnchor.constraint(equalTo: launchKoiXCleanerBtn.leftAnchor, constant: 20),
            feedbackBtn.rightAnchor.constraint(equalTo: view.rightAnchor, constant: -13),
            feedbackBtn.centerYAnchor.constraint(equalTo: bottomContainerView.centerYAnchor),
            feedbackBtn.widthAnchor.constraint(equalToConstant: 32),
            feedbackBtn.heightAnchor.constraint(equalToConstant: 32),
            bottomContainerView.widthAnchor.constraint(equalTo: view.widthAnchor),
            bottomContainerView.leftAnchor.constraint(equalTo: view.leftAnchor),
            bottomContainerView.heightAnchor.constraint(equalToConstant: 50),
            bottomContainerView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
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
            segmentedControl.selectedSegment = index
            show(viewControllers[index])
        }
    }

    func setSelectedController(_ controller: NSViewController) {
        if let index = viewControllers.firstIndex(of: controller) { setTabIndex(index) }
    }

    @objc private func onClickSegmentControl(_ sender: NSSegmentedControl) {
        let index = sender.selectedSegment
        guard index >= 0, index < viewControllers.count else { return }
        tabIndex = index
        if currentController === viewControllers[index] { return }
        show(viewControllers[index])
        segmentedControl.needsDisplay = true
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
            controller.view.topAnchor.constraint(equalTo: view.topAnchor, constant: 44),
            controller.view.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -50),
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

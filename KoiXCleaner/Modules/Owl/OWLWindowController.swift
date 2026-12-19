// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// UI constants of OwlConstant.h.
@MainActor enum OWLUI {
    static let windowWidth: CGFloat = 600
    static let windowHeight: CGFloat = 372
    static let windowTitleHeight: CGFloat = 40
    static let elementLeft: CGFloat = 24
    static let npWindowWidth: CGFloat = 610
    static let npWindowHeight: CGFloat = 510
    /// kOwlLeftRightMarginForTableCell (macOS 11 SDK value).
    static let leftRightMarginForTableCell: CGFloat = 6
    static let titleViewHeight: CGFloat = 28
    static let topViewHeight: CGFloat = 40
    static let bottomViewHeight: CGFloat = 56
    static let horizontalTextSpacing: CGFloat = 6
    static let wlCellFoldHeight: CGFloat = 54
    static let wlCellExpandHeight: CGFloat = 52

    /// `buildLabel:font:color:`
    static func label(_ title: String, font: NSFont, color: NSColor, alignment: NSTextAlignment = .left) -> NSTextField {
        let label = NSTextField(frame: .zero)
        label.stringValue = title
        label.font = font
        label.alignment = alignment
        label.isBordered = false
        label.isEditable = false
        label.textColor = color
        label.backgroundColor = .clear
        label.drawsBackground = false
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }

    /// Generic application icon (getDefaultAppIcon).
    static let defaultAppIcon: NSImage = {
        let icon = NSWorkspace.shared.icon(for: .application)
        icon.size = NSSize(width: 64, height: 64)
        return icon
    }()

    /// Port of `+[NSAlert owl_showScreenPrivacyProtection]`.
    static func showScreenPrivacyProtectionAlert() {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = OWLL("屏幕信息保护仅支持15.0及以上macOS版本，建议版本升级后继续开启。")
        alert.addButton(withTitle: OWLL("确认"))
        alert.runModal()
    }

    /// Asks the process running the watcher (the status bar monitor) whether it may post
    /// notifications. nil when nobody answered.
    static func queryNotificationAuthorization(timeout: TimeInterval = 1.5, _ completion: @escaping (Bool?) -> Void) {
        let center = DistributedNotificationCenter.default()
        var token: NSObjectProtocol?
        var finished = false
        // Only ever called on the main queue (observer queue .main / main.asyncAfter).
        nonisolated(unsafe) let finish: (Bool?) -> Void = { result in
            guard !finished else { return }
            finished = true
            if let token { center.removeObserver(token) }
            completion(result)
        }
        token = center.addObserver(forName: Notification.Name(OWLDistributed.notificationAuthReply), object: nil, queue: .main) { note in
            finish(OWLBool(note.userInfo?["authorized"]))
        }
        KXSharedDefaults.post(OWLDistributed.queryNotificationAuth)
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { finish(nil) }
    }
}

/// Port of OwlWindowController: the privacy protection main window (780 x 482).
final class OWLWindowController: NSWindowController, NSWindowDelegate {
    static let shared = OWLWindowController()

    private init() {
        let window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 780, height: 482),
                              styleMask: [.closable, .miniaturizable, .titled, .fullSizeContentView],
                              backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.standardWindowButton(.zoomButton)?.isHidden = true
        super.init(window: window)
        window.delegate = self
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private var owlVC: OWLViewController? { window?.contentViewController as? OWLViewController }

    override func showWindow(_ sender: Any?) {
        if window?.isVisible != true || owlVC == nil {
            // Fresh data from the shared database every time the window opens.
            OWLManager.shared.loadData()
            window?.contentViewController = OWLViewController(frame: NSRect(x: 0, y: 0, width: 780, height: 482))
            window?.center()
        }
        super.showWindow(sender)
    }

    func windowWillClose(_ notification: Notification) {
        owlVC?.closeChildWindows()
    }

    // 一键开启
    func oneClick() { owlVC?.oneClick() }
    func onClickVideo(_ state: Bool) { owlVC?.onClickVideo(state) }
    func onClickAudio(_ state: Bool) { owlVC?.onClickAudio(state) }
    func onClickScreen(_ state: Bool) { owlVC?.onClickScreen(state) }
    func onClickAutomatic(_ state: Bool) { owlVC?.onClickAutomatic(state) }
}

/// Port of `-[OwlWindowController initViewController:]`: the child windows
/// (log, allow list, app list, notification permission).
final class OWLChildWindowController: NSWindowController, NSWindowDelegate {
    var onClose: (() -> Void)?

    init(viewController: NSViewController) {
        let window = NSWindow(contentRect: viewController.view.frame,
                              styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                              backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentViewController = viewController
        window.titleVisibility = .visible
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.backgroundColor = .white
        window.standardWindowButton(.zoomButton)?.isHidden = true
        super.init(window: window)
        window.delegate = self
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Shows the window centered on `parent` and attached to it.
    func present(over parent: NSWindow?, size: NSSize) {
        guard let window else { return }
        let parentFrame = parent?.frame ?? NSScreen.main?.frame ?? .zero
        let frame = NSRect(x: parentFrame.origin.x + (parentFrame.width - size.width) / 2,
                           y: parentFrame.origin.y + (parentFrame.height - size.height) / 2,
                           width: size.width, height: size.height)
        parent?.addChildWindow(window, ordered: .above)
        showWindow(nil)
        window.setFrame(frame, display: false)
    }

    func windowWillClose(_ notification: Notification) {
        if let window { window.parent?.removeChildWindow(window) }
        let handler = onClose
        onClose = nil
        handler?()
    }
}

/// OwlContentView: a visual effect view background.
private final class OWLContentView: NSVisualEffectView {}

/// Port of OwlViewController.
final class OWLViewController: KXBaseViewController, OWLDeviceProtectionSwitchDelegate {
    var wlWindowController: OWLChildWindowController?
    var logWindowController: OWLChildWindowController?
    var npWindowController: OWLChildWindowController?

    private let frame: NSRect
    private let loadingView: NSView
    private let ccView: NSView
    private var wlistBtn: NSButton?
    private var bottomBgView: OWLContentView?
    private var notificationTipView: NSView?

    private lazy var videoSwitchView = makeSwitchView(.watchVideo, on: "owl_vedio_nomal", off: "owl_vedio_disable",
                                                      title: "摄像头保护", desc: "软件调用摄像头时提示",
                                                      state: OWLManager.shared.isWatchVideo)
    private lazy var audioSwitchView = makeSwitchView(.watchAudio, on: "owl_audio_nomal", off: "owl_audio_disable",
                                                      title: "系统音频保护", desc: "软件调用麦克风或录制音频时提示",
                                                      state: OWLManager.shared.isWatchAudio)
    private lazy var screenSwitchView = makeSwitchView(.watchScreen, on: "owl_screen_nomal", off: "owl_screen_disable",
                                                       title: "屏幕信息保护", desc: "软件截取或录制屏幕信息时提示",
                                                       state: OWLManager.shared.isWatchScreen)
    private lazy var automaticSwitchView = makeSwitchView(.watchAutomatic, on: "owl_automatic_normal", off: "owl_automatic_disable",
                                                          title: "自动操作提示", desc: "自动化接口被调用时提示，接口可操作电脑和访问隐私数据",
                                                          state: OWLManager.shared.isWatchAutomatic)

    init(frame: NSRect) {
        self.frame = frame
        loadingView = NSView(frame: frame)
        ccView = NSView(frame: frame)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func loadView() {
        let container = OWLContentView(frame: frame)
        ccView.wantsLayer = true
        ccView.layer?.backgroundColor = NSColor.white.cgColor
        ccView.autoresizingMask = [.width, .height]
        loadingView.autoresizingMask = [.width, .height]
        view = container
        if OWLManager.shared.isFetchDataFinish {
            setFinishUI()
        } else {
            setLoadingUI()
        }
        NotificationCenter.default.addObserver(self, selector: #selector(whiteListChange(_:)), name: .owlWhiteListChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(watchStateChange(_:)), name: .owlWatchStateChange, object: nil)
    }

    override func viewWillLayout() {
        super.viewWillLayout()
        KXAppThemeHelper.setLayerBackgroundWithMainBgColorFor(ccView)
    }

    func closeChildWindows() {
        wlWindowController?.close()
        wlWindowController = nil
        logWindowController?.close()
        logWindowController = nil
        npWindowController?.close()
        npWindowController = nil
    }

    // MARK: One click / external toggles

    func oneClick() {
        let manager = OWLManager.shared
        if !manager.isWatchAudio { onClickAudio(true) }
        if !manager.isWatchVideo { onClickVideo(true) }
        if !manager.isWatchScreen { onClickScreen(true) }
        if !manager.isWatchAutomatic { onClickAutomatic(true) }
    }

    func onClickVideo(_ state: Bool) { toggle(videoSwitchView, state) }
    func onClickAudio(_ state: Bool) { toggle(audioSwitchView, state) }
    func onClickScreen(_ state: Bool) { toggle(screenSwitchView, state) }

    func onClickAutomatic(_ state: Bool) {
        // Turning automation on by hand also dismisses the "special" guide banner.
        if OWLManager.shared.guideViewShowType() == .special && state {
            OWLManager.shared.oneClickGuideViewClicked = true
        }
        toggle(automaticSwitchView, state)
    }

    private func toggle(_ switchView: OWLDeviceProtectionSwitchView, _ state: Bool) {
        switchView.config.on = state
        owl2DeviceProtectionSwitchValueDidChange(switchView.config)
        switchView.updateUI()
    }

    @objc private func whiteListChange(_ notification: Notification) {
        wlistBtn?.title = String(format: OWLL("白名单（%lu）"), OWLManager.shared.wlDic.count)
    }

    @objc private func watchStateChange(_ notification: Notification) {
        let manager = OWLManager.shared
        for (view, on) in [(videoSwitchView, manager.isWatchVideo), (audioSwitchView, manager.isWatchAudio),
                           (screenSwitchView, manager.isWatchScreen), (automaticSwitchView, manager.isWatchAutomatic)]
            where view.config.on != on {
            view.config.on = on
            view.updateUI()
        }
    }

    // MARK: UI

    private func setLoadingUI() {
        ccView.removeFromSuperview()
        view.addSubview(loadingView)
        let indicator = NSProgressIndicator()
        indicator.style = .spinning
        indicator.translatesAutoresizingMaskIntoConstraints = false
        loadingView.addSubview(indicator)
        let label = OWLUI.label(OWLL("正在初始化数据..."), font: .systemFont(ofSize: 18), color: .lightGray, alignment: .center)
        loadingView.addSubview(label)
        NSLayoutConstraint.activate([
            indicator.centerXAnchor.constraint(equalTo: loadingView.centerXAnchor),
            indicator.centerYAnchor.constraint(equalTo: loadingView.centerYAnchor, constant: -20),
            indicator.widthAnchor.constraint(equalToConstant: 48),
            indicator.heightAnchor.constraint(equalToConstant: 48),
            label.centerXAnchor.constraint(equalTo: loadingView.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: loadingView.centerYAnchor, constant: 20),
        ])
        indicator.startAnimation(nil)
        DispatchQueue.main.async { [weak self] in
            if !OWLManager.shared.isFetchDataFinish { OWLManager.shared.loadData() }
            indicator.stopAnimation(nil)
            self?.setFinishUI()
        }
    }

    private func setFinishUI() {
        loadingView.removeFromSuperview()
        ccView.frame = view.bounds
        view.addSubview(ccView)

        let labelTitle = OWLUI.label(OWLL("设备隐私保护"), font: .systemFont(ofSize: 32, weight: .regular),
                                     color: KXAppThemeHelper.getTitleColor(), alignment: .center)
        ccView.addSubview(labelTitle)

        for switchView in [videoSwitchView, audioSwitchView, screenSwitchView, automaticSwitchView] {
            switchView.translatesAutoresizingMaskIntoConstraints = false
            ccView.addSubview(switchView)
        }

        let bottom = OWLContentView()
        bottom.translatesAutoresizingMaskIntoConstraints = false
        bottomBgView = bottom
        ccView.addSubview(bottom)

        let line = NSView()
        line.wantsLayer = true
        line.layer?.backgroundColor = NSColor(white: 0.87, alpha: 1).cgColor
        line.translatesAutoresizingMaskIntoConstraints = false
        bottom.addSubview(line)

        let logBtn = NSButton(title: OWLL("监控日志"), target: self, action: #selector(clickLogBtn(_:)))
        logBtn.setButtonType(.momentaryChange)
        logBtn.isBordered = false
        logBtn.font = .systemFont(ofSize: 12)
        logBtn.translatesAutoresizingMaskIntoConstraints = false
        bottom.addSubview(logBtn)

        let wlist = NSButton(title: String(format: OWLL("白名单（%lu）"), OWLManager.shared.wlDic.count),
                             target: self, action: #selector(clickWlistBtn(_:)))
        wlist.setButtonType(.momentaryChange)
        wlist.isBordered = false
        wlist.font = .systemFont(ofSize: 12)
        wlist.translatesAutoresizingMaskIntoConstraints = false
        bottom.addSubview(wlist)
        wlistBtn = wlist

        let space: CGFloat = 10
        let size = NSSize(width: 330, height: 94)
        NSLayoutConstraint.activate([
            labelTitle.topAnchor.constraint(equalTo: ccView.topAnchor, constant: OWLUI.windowTitleHeight + 6),
            labelTitle.leadingAnchor.constraint(equalTo: ccView.leadingAnchor),
            labelTitle.trailingAnchor.constraint(equalTo: ccView.trailingAnchor),

            videoSwitchView.topAnchor.constraint(equalTo: labelTitle.bottomAnchor, constant: 33),
            videoSwitchView.leadingAnchor.constraint(equalTo: ccView.leadingAnchor, constant: 54),
            videoSwitchView.widthAnchor.constraint(equalToConstant: size.width),
            videoSwitchView.heightAnchor.constraint(equalToConstant: size.height),

            audioSwitchView.topAnchor.constraint(equalTo: videoSwitchView.topAnchor),
            audioSwitchView.trailingAnchor.constraint(equalTo: ccView.trailingAnchor, constant: -54),
            audioSwitchView.widthAnchor.constraint(equalToConstant: size.width),
            audioSwitchView.heightAnchor.constraint(equalToConstant: size.height),

            screenSwitchView.topAnchor.constraint(equalTo: videoSwitchView.bottomAnchor, constant: 12),
            screenSwitchView.leadingAnchor.constraint(equalTo: ccView.leadingAnchor, constant: 54),
            screenSwitchView.widthAnchor.constraint(equalToConstant: size.width),
            screenSwitchView.heightAnchor.constraint(equalToConstant: size.height),

            automaticSwitchView.topAnchor.constraint(equalTo: screenSwitchView.topAnchor),
            automaticSwitchView.trailingAnchor.constraint(equalTo: ccView.trailingAnchor, constant: -54),
            automaticSwitchView.widthAnchor.constraint(equalToConstant: size.width),
            automaticSwitchView.heightAnchor.constraint(equalToConstant: size.height),

            bottom.bottomAnchor.constraint(equalTo: ccView.bottomAnchor),
            bottom.leadingAnchor.constraint(equalTo: ccView.leadingAnchor),
            bottom.trailingAnchor.constraint(equalTo: ccView.trailingAnchor),
            bottom.heightAnchor.constraint(equalToConstant: 58),

            logBtn.centerYAnchor.constraint(equalTo: bottom.centerYAnchor),
            logBtn.leadingAnchor.constraint(equalTo: ccView.leadingAnchor, constant: space * 3),

            line.centerYAnchor.constraint(equalTo: bottom.centerYAnchor),
            line.leadingAnchor.constraint(equalTo: logBtn.trailingAnchor, constant: space / 2),
            line.heightAnchor.constraint(equalToConstant: 10),
            line.widthAnchor.constraint(equalToConstant: 1),

            wlist.centerYAnchor.constraint(equalTo: bottom.centerYAnchor),
            wlist.leadingAnchor.constraint(equalTo: logBtn.trailingAnchor, constant: space + 1),
        ])

        updateNotificationTip()
    }

    // MARK: Notification permission

    /// Shows "请开启通知权限以接收隐私保护提示 查看详情" when the monitor may not post notifications.
    private func updateNotificationTip() {
        OWLUI.queryNotificationAuthorization { [weak self] authorized in
            guard let self else { return }
            if authorized != false {
                self.notificationTipView?.removeFromSuperview()
                self.notificationTipView = nil
                return
            }
            guard self.notificationTipView == nil, let bottom = self.bottomBgView else { return }
            let tip = OWLUI.label(OWLL("请开启通知权限以接收隐私保护提示"), font: NSFontHelper.getLightSystemFont(12),
                                  color: KXAppThemeHelper.getTitleColor(), alignment: .center)
            let detail = KXTitleButton(frame: NSRect(x: 0, y: 0, width: 58, height: 20))
            detail.bezelStyle = .push
            detail.isBordered = false
            detail.attributedTitle = NSAttributedString(string: OWLL("查看详情"), attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: .regular),
                .foregroundColor: KXAppThemeHelper.getColor(.blueNormal),
            ])
            detail.target = self
            detail.action = #selector(self.detailBtnClicked(_:))
            let stack = NSStackView(views: [tip, detail])
            stack.orientation = .horizontal
            stack.spacing = 0
            stack.translatesAutoresizingMaskIntoConstraints = false
            self.ccView.addSubview(stack)
            NSLayoutConstraint.activate([
                stack.centerXAnchor.constraint(equalTo: self.ccView.centerXAnchor),
                stack.bottomAnchor.constraint(equalTo: bottom.topAnchor, constant: -24),
            ])
            self.notificationTipView = stack
        }
    }

    private func showNotificationPermissionViewIfNeeded() {
        // The monitor delivers the notifications; give it a moment if it was just launched.
        let delay: TimeInterval = OWLManager.shared.isMonitorRunning ? 0 : 2
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            OWLUI.queryNotificationAuthorization(timeout: 2) { authorized in
                guard let self else { return }
                if authorized == false { self.showNotificationPermissionView() }
                self.updateNotificationTip()
            }
        }
    }

    private func showNotificationPermissionView() {
        if let npWindowController {
            npWindowController.showWindow(nil)
            return
        }
        let size = NSSize(width: OWLUI.npWindowWidth, height: OWLUI.npWindowHeight)
        let vc = OWLNotificationPermissionViewController(frame: NSRect(origin: .zero, size: size))
        let controller = OWLChildWindowController(viewController: vc)
        controller.onClose = { [weak self] in self?.npWindowController = nil }
        npWindowController = controller
        controller.present(over: view.window, size: size)
    }

    @objc private func detailBtnClicked(_ sender: Any?) {
        showNotificationPermissionView()
    }

    // MARK: Actions

    @objc private func clickLogBtn(_ sender: Any?) {
        if let logWindowController {
            logWindowController.showWindow(nil)
            return
        }
        let size = NSSize(width: OWLUI.windowWidth, height: OWLUI.windowHeight)
        let controller = OWLChildWindowController(viewController: OWLLogViewController(frame: NSRect(origin: .zero, size: size)))
        controller.onClose = { [weak self] in self?.logWindowController = nil }
        logWindowController = controller
        controller.present(over: view.window, size: size)
    }

    @objc private func clickWlistBtn(_ sender: Any?) {
        if let wlWindowController {
            wlWindowController.showWindow(nil)
            return
        }
        let size = NSSize(width: 706, height: OWLUI.windowHeight)
        let vc = OWLWhiteListViewController(frame: NSRect(origin: .zero, size: size))
        let controller = OWLChildWindowController(viewController: vc)
        controller.onClose = { [weak self, weak vc] in
            if let select = vc?.selectWindowController {
                select.close()
                vc?.selectWindowController = nil
                self?.view.window?.orderFront(nil)
            }
            self?.wlWindowController = nil
        }
        wlWindowController = controller
        controller.present(over: view.window, size: size)
    }

    // MARK: OWLDeviceProtectionSwitchDelegate

    func owl2DeviceProtectionSwitchValueDidChange(_ config: OWLDeviceProtectionSwitchConfig) {
        let manager = OWLManager.shared
        switch config.type {
        case .watchAudio:
            showNotificationPermissionView(config: config, cachedState: manager.isWatchAudio)
            manager.setWatchAudio(config.on, toDb: true)
            KXSharedDefaults.set(config.on, OWLKey.isWatchingAudio)
        case .watchVideo:
            showNotificationPermissionView(config: config, cachedState: manager.isWatchVideo)
            manager.setWatchVideo(config.on, toDb: true)
            KXSharedDefaults.set(config.on, OWLKey.isWatchingVideo)
        case .watchScreen:
            if #available(macOS 15.0, *) {
                showNotificationPermissionView(config: config, cachedState: manager.isWatchScreen)
                manager.setWatchScreen(config.on, toDb: true)
                KXSharedDefaults.set(config.on, OWLKey.isWatchingScreen)
            } else {
                screenSwitchView.config.on = false
                manager.setWatchScreen(false, toDb: true)
                screenSwitchView.updateUI()
                OWLUI.showScreenPrivacyProtectionAlert()
            }
        case .watchAutomatic:
            showNotificationPermissionView(config: config, cachedState: manager.isWatchAutomatic)
            manager.setWatchAutomatic(config.on, toDb: true)
            KXSharedDefaults.set(config.on, OWLKey.isWatchingAutomatic)
        }
    }

    private func showNotificationPermissionView(config: OWLDeviceProtectionSwitchConfig, cachedState: Bool) {
        guard config.on && !cachedState else { return }
        // Protection runs in the status bar monitor: make sure it is running.
        if !OWLManager.shared.isMonitorRunning { KXMonitorLauncher.launch() }
        showNotificationPermissionViewIfNeeded()
    }

    private func makeSwitchView(_ type: OWLDPSwitchType, on: String, off: String, title: String, desc: String,
                                state: Bool) -> OWLDeviceProtectionSwitchView {
        let config = OWLDeviceProtectionSwitchConfig(type: type, imageNameOn: on, imageNameOff: off,
                                                     title: OWLL(title), desc: OWLL(desc), on: state)
        let view = OWLDeviceProtectionSwitchView(frame: NSRect(x: 0, y: 0, width: 330, height: 94), config: config)
        view.delegate = self
        return view
    }
}

// MARK: - Owl2DeviceProtectionSwitchView

enum OWLDPSwitchType: Int {
    case watchVideo = 1
    case watchAudio = 2
    case watchScreen = 3
    case watchAutomatic = 4
}

final class OWLDeviceProtectionSwitchConfig {
    let type: OWLDPSwitchType
    let imageNameOn: String
    let imageNameOff: String
    let title: String
    let desc: String
    var on: Bool

    init(type: OWLDPSwitchType, imageNameOn: String, imageNameOff: String, title: String, desc: String, on: Bool) {
        self.type = type
        self.imageNameOn = imageNameOn
        self.imageNameOff = imageNameOff
        self.title = title
        self.desc = desc
        self.on = on
    }
}

@MainActor

protocol OWLDeviceProtectionSwitchDelegate: AnyObject {
    func owl2DeviceProtectionSwitchValueDidChange(_ config: OWLDeviceProtectionSwitchConfig)
}

/// Port of Owl2DeviceProtectionSwitchView: icon, title / description and a switch in a rounded box.
final class OWLDeviceProtectionSwitchView: NSView {
    weak var delegate: OWLDeviceProtectionSwitchDelegate?
    let config: OWLDeviceProtectionSwitchConfig

    private let imageView = NSImageView()
    private let titleLabel: NSTextField
    private let descLabel: NSTextField
    private let switchBtn = COSwitch(frame: .zero)

    init(frame: NSRect, config: OWLDeviceProtectionSwitchConfig) {
        self.config = config
        titleLabel = OWLUI.label(config.title, font: .systemFont(ofSize: 20), color: KXAppThemeHelper.getTitleColor())
        descLabel = OWLUI.label(config.desc, font: NSFontHelper.getLightSystemFont(12), color: NSColor(hex: 0x94979B))
        super.init(frame: frame)
        setupSubviews()
        switchBtn.updateSwitchState(config.on)
        updateUI()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func setupSubviews() {
        wantsLayer = true
        layer?.borderWidth = 1
        layer?.cornerRadius = 10
        updateBorderColor()

        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(imageView)

        descLabel.cell?.wraps = true
        descLabel.lineBreakMode = .byWordWrapping
        descLabel.preferredMaxLayoutWidth = 200
        let stack = NSStackView(views: [titleLabel, descLabel])
        stack.orientation = .vertical
        stack.spacing = 7
        stack.alignment = .leading
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        switchBtn.offFillColor = KXAppThemeHelper.getFixedMainBgColor()
        switchBtn.translatesAutoresizingMaskIntoConstraints = false
        switchBtn.onValueChanged = { [weak self] button in
            guard let self, self.config.on != button.on else { return }
            self.config.on = button.on
            self.updateUI()
            self.delegate?.owl2DeviceProtectionSwitchValueDidChange(self.config)
        }
        addSubview(switchBtn)

        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 13),
            imageView.centerYAnchor.constraint(equalTo: centerYAnchor),
            imageView.widthAnchor.constraint(equalToConstant: 50),
            imageView.heightAnchor.constraint(equalToConstant: 50),

            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: imageView.trailingAnchor, constant: 20),
            stack.widthAnchor.constraint(equalToConstant: 200),

            switchBtn.centerYAnchor.constraint(equalTo: centerYAnchor),
            switchBtn.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -13),
            switchBtn.widthAnchor.constraint(equalToConstant: 30),
            switchBtn.heightAnchor.constraint(equalToConstant: 14),
        ])
    }

    /// Call after changing `config` (not needed on first display).
    func updateUI() {
        imageView.image = NSImage(named: config.on ? config.imageNameOn : config.imageNameOff)
        titleLabel.stringValue = config.title
        descLabel.stringValue = config.desc
        switchBtn.updateSwitchState(config.on)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        switchBtn.offFillColor = KXAppThemeHelper.getFixedMainBgColor()
        updateBorderColor()
    }

    private func updateBorderColor() {
        layer?.borderColor = (KXAppThemeHelper.isDarkMode() ? NSColor(hex: 0x9A9A9A, alpha: 0.2) : NSColor(hex: 0xE6E6E6)).cgColor
    }
}

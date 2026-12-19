// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of KXUICommon `GetFullDiskPopVCStyle`.
enum GetFullDiskPopVCStyle {
    /// Scan result detail page / Downloads, Mail without permission.
    case `default`
    /// macOS 14+: suggest Full Disk Access before scanning.
    case preScan
    /// Status bar monitor.
    case monitor
}

/// Flipped clip view so a tall document view starts scrolled to its top.
final class KXFlippedClipView: NSClipView {
    override var isFlipped: Bool { true }
}

/// Port of `GetFullDiskPopViewController`: Full Disk Access step-by-step guide
/// (alert icon, title, description, scrollable "setstep" screenshot, Cancel + Go to Settings).
class GetFullDiskPopViewController: KXBaseViewController {
    /// Original static `isSettingSuccess`.
    static var isSettingSuccess = false

    var style: GetFullDiskPopVCStyle = .default
    private var closeBlock: (() -> Void)?
    private(set) weak var settingBtn: NSButton?
    private(set) weak var cancelBtn: NSButton?
    private(set) weak var scrollView: NSScrollView?
    private(set) weak var scroller: MMScroller?

    /// The buttons target this object (not the controller), like the original's class-method
    /// targets, so they keep working if the controller is released while the window stays.
    private final class ButtonHandler: NSObject {
        nonisolated(unsafe) static let shared = ButtonHandler()

        @objc func startToSetup(_ sender: NSButton) {
            if GetFullDiskPopViewController.isSettingSuccess {
                sender.window?.close()
            } else {
                KXFullDiskAccessManager.openFullDiskAuthPrefreence()
            }
        }

        @objc func cancelButtonClick(_ sender: NSButton) {
            sender.window?.close()
        }
    }

    init(closeSetting closeBlock: (() -> Void)?) {
        self.closeBlock = closeBlock
        super.init(nibName: nil, bundle: nil)
        Self.isSettingSuccess = KXFullDiskAccessManager.getFullDiskAuthorationStatus() == .authorized
    }

    /// Original `-initWithCLoseSetting:`.
    convenience init(CLoseSetting closeBlock: (() -> Void)?) {
        self.init(closeSetting: closeBlock)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    deinit {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    private var viewSize: NSSize {
        style == .monitor ? NSSize(width: 610, height: 524) : NSSize(width: 610, height: 476)
    }

    override func loadView() {
        let view = AcceptsFirstMouseView(frame: NSRect(origin: .zero, size: viewSize))
        view.wantsLayer = true
        view.layer?.cornerRadius = 5
        view.layer?.masksToBounds = true
        self.view = view
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(currentApplicationChange(_:)),
                                                          name: NSWorkspace.didActivateApplicationNotification, object: nil)
        setupViews()
    }

    override func viewWillLayout() {
        super.viewWillLayout()
        KXAppThemeHelper.setLayerBackgroundWithMainBgColorFor(scroller)
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        if KXFullDiskAccessManager.getFullDiskAuthorationStatus() == .authorized {
            Self.isSettingSuccess = true
            settingBtn?.title = KXL("GetFullDiskPopViewController_viewWillAppear_settingBtn_1", "Common")
        } else {
            Self.isSettingSuccess = false
            settingBtn?.title = KXL("GetFullDiskPopViewController_viewWillAppear_settingBtn_2", "Common")
        }
    }

    @objc private func currentApplicationChange(_ notification: Notification) {
        let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        guard app?.bundleIdentifier == Bundle.main.bundleIdentifier else { return }
        if KXFullDiskAccessManager.getFullDiskAuthorationStatus() == .authorized {
            Self.isSettingSuccess = true
            settingBtn?.title = KXL("GetFullDiskPopViewController_currentApplicationChnage_settingBtn_1", "Common")
            cancelBtn?.isHidden = true
        } else {
            Self.isSettingSuccess = false
            settingBtn?.title = KXL("GetFullDiskPopViewController_currentApplicationChnage_settingBtn_2", "Common")
            cancelBtn?.isHidden = false
        }
    }

    private func setupViews() {
        let alertImageView = NSImageView()
        alertImageView.image = NSImage(named: "alert1")
        alertImageView.imageScaling = .scaleProportionallyUpOrDown
        view.addSubview(alertImageView)

        let titleLabel = KXViewHelper.createNormalLabel(14, fontColor: KXAppThemeHelper.getTitleColor())
        view.addSubview(titleLabel)

        let descLabel = KXViewHelper.createNormalLabel(12, fontColor: NSColor(hex: 0x94979B))
        descLabel.font = NSFontHelper.getLightSystemFont(12)
        view.addSubview(descLabel)

        let titleKey: String
        let descKey: String
        switch style {
        case .monitor:
            titleKey = "GetFullDiskPopViewController_setupViews_titleLabel_monitor"
            descKey = "GetFullDiskPopViewController_setupViews_descLabel_monitor"
        case .preScan:
            titleKey = "GetFullDiskPopViewController_setupViews_preScan_titleLabel_1"
            descKey = "GetFullDiskPopViewController_setupViews_preScan_descLabel_2"
        case .default:
            titleKey = "GetFullDiskPopViewController_setupViews_titleLabel_1"
            descKey = "GetFullDiskPopViewController_setupViews_descLabel_2"
        }
        titleLabel.stringValue = KXL(titleKey, "Common")
        descLabel.stringValue = KXL(descKey, "Common")

        let container = NSScrollView()
        container.backgroundColor = KXAppThemeHelper.getMainBgColor()
        container.hasVerticalScroller = true
        container.hasHorizontalScroller = false
        container.horizontalScrollElasticity = .none
        let scroller = MMScroller()
        container.verticalScroller = scroller
        self.scrollView = container
        self.scroller = scroller

        let setImageView = NSImageView()
        setImageView.image = NSImage(named: getPermissionImageName())
        let clipView = KXFlippedClipView()
        clipView.backgroundColor = KXAppThemeHelper.getMainBgColor()
        clipView.documentView = setImageView
        container.contentView = clipView
        view.addSubview(container)

        let setupBtn = KXViewHelper.createSmallGreenButton(12, title: KXL("GetFullDiskPopViewController_setupViews_setupBtn _3", "Common"))
        if Self.isSettingSuccess {
            setupBtn.title = KXL("GetFullDiskPopViewController_setupViews_setupBtn_4", "Common")
        }
        setupBtn.wantsLayer = true
        setupBtn.layer?.cornerRadius = 2
        setupBtn.target = ButtonHandler.shared
        setupBtn.action = #selector(ButtonHandler.startToSetup(_:))
        view.addSubview(setupBtn)
        self.settingBtn = setupBtn

        let cancelButton = KXBorderButton()
        cancelButton.title = KXL("GetFullDiskPopViewController_setupViews_cancelButton_5", "Common")
        cancelButton.target = ButtonHandler.shared
        cancelButton.action = #selector(ButtonHandler.cancelButtonClick(_:))
        cancelButton.font = .systemFont(ofSize: 12)
        view.addSubview(cancelButton)
        self.cancelBtn = cancelButton

        for v in [alertImageView, titleLabel, descLabel, container, setImageView, setupBtn, cancelButton] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
        }

        let chinese = KXLanguage.isChinese
        var cs: [NSLayoutConstraint] = []
        if style == .monitor {
            titleLabel.cell?.wraps = true
            descLabel.cell?.wraps = true
            cs += [
                alertImageView.topAnchor.constraint(equalTo: view.topAnchor, constant: 30),
                alertImageView.leftAnchor.constraint(equalTo: view.leftAnchor, constant: 20),
                alertImageView.widthAnchor.constraint(equalToConstant: 36),
                alertImageView.heightAnchor.constraint(equalToConstant: 36),

                titleLabel.leadingAnchor.constraint(equalTo: alertImageView.trailingAnchor, constant: 24),
                titleLabel.centerYAnchor.constraint(equalTo: alertImageView.centerYAnchor),
                titleLabel.widthAnchor.constraint(equalToConstant: 510),
                titleLabel.heightAnchor.constraint(equalToConstant: 40),

                descLabel.widthAnchor.constraint(equalToConstant: 510),
                descLabel.heightAnchor.constraint(equalToConstant: 51),
                descLabel.centerXAnchor.constraint(equalTo: titleLabel.centerXAnchor),
                descLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 8),

                setupBtn.widthAnchor.constraint(equalToConstant: chinese ? 80 : 100),
                setupBtn.heightAnchor.constraint(equalToConstant: 24),
                setupBtn.rightAnchor.constraint(equalTo: view.rightAnchor, constant: -20),
                setupBtn.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -20),

                cancelButton.widthAnchor.constraint(equalToConstant: 80),
                cancelButton.heightAnchor.constraint(equalToConstant: 24),
                cancelButton.rightAnchor.constraint(equalTo: setupBtn.leftAnchor, constant: -10),
                cancelButton.centerYAnchor.constraint(equalTo: setupBtn.centerYAnchor),

                container.centerXAnchor.constraint(equalTo: view.centerXAnchor),
                container.widthAnchor.constraint(equalToConstant: 592),
                container.topAnchor.constraint(equalTo: view.topAnchor, constant: 145),
                container.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -60),
            ]
        } else {
            cs += [
                alertImageView.topAnchor.constraint(equalTo: view.topAnchor, constant: 31),
                alertImageView.leftAnchor.constraint(equalTo: view.leftAnchor, constant: 23),
                alertImageView.widthAnchor.constraint(equalToConstant: 40),
                alertImageView.heightAnchor.constraint(equalToConstant: 40),

                titleLabel.leftAnchor.constraint(equalTo: alertImageView.rightAnchor, constant: 10),
                titleLabel.topAnchor.constraint(equalTo: view.topAnchor, constant: 30),

                descLabel.leftAnchor.constraint(equalTo: alertImageView.rightAnchor, constant: 10),
                descLabel.topAnchor.constraint(equalTo: view.topAnchor, constant: 51),

                setupBtn.widthAnchor.constraint(equalToConstant: chinese ? 60 : 100),
                setupBtn.heightAnchor.constraint(equalToConstant: 24),
                setupBtn.rightAnchor.constraint(equalTo: view.rightAnchor, constant: -20),
                setupBtn.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -10),

                cancelButton.widthAnchor.constraint(equalToConstant: 60),
                cancelButton.heightAnchor.constraint(equalToConstant: 24),
                cancelButton.rightAnchor.constraint(equalTo: setupBtn.leftAnchor, constant: -10),
                cancelButton.centerYAnchor.constraint(equalTo: setupBtn.centerYAnchor),

                container.centerXAnchor.constraint(equalTo: view.centerXAnchor),
                container.widthAnchor.constraint(equalToConstant: 592),
                container.heightAnchor.constraint(equalToConstant: 345),
                container.topAnchor.constraint(equalTo: view.topAnchor, constant: 83),
            ]
        }
        // The clip view is 577 wide (592 minus the 15pt legacy MMScroller).
        cs += [
            setImageView.topAnchor.constraint(equalTo: clipView.topAnchor),
            setImageView.leftAnchor.constraint(equalTo: clipView.leftAnchor),
            setImageView.widthAnchor.constraint(equalToConstant: 577),
            setImageView.heightAnchor.constraint(equalToConstant: 679),
        ]
        NSLayoutConstraint.activate(cs)
    }

    private func getPermissionImageName() -> String {
        if !KXLanguage.isChinese {
            return style == .monitor ? "setstep_en_monitor" : "setstep_en"
        }
        return style == .monitor ? "setstep_ch_monitor" : "setstep_ch"
    }
}

/// Port of `GetFullAccessWndController`: singleton window hosting `GetFullDiskPopViewController`.
/// Usage: `let c = GetFullAccessWndController.shareInstance(); c.style = .preScan;
/// c.setParaentCenterPos(center, suceessSeting: nil); c.window?.makeKeyAndOrderFront(nil)`.
class GetFullAccessWndController: NSWindowController {
    typealias SuccessSettingBlock = () -> Void

    private static let instance = GetFullAccessWndController()
    static func shareInstance() -> GetFullAccessWndController { instance }

    var style: GetFullDiskPopVCStyle = .default
    private var successSettingBlock: SuccessSettingBlock?
    private var centerPoint = CGPoint.zero

    init() {
        super.init(window: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Rebuilds the window (unless it is visible) centered at `centerPos` (screen coordinates).
    func setParaentCenterPos(_ centerPos: CGPoint, suceessSeting successSettingBlock: SuccessSettingBlock?) {
        centerPoint = centerPos
        self.successSettingBlock = successSettingBlock
        if !(isWindowLoaded && window?.isVisible == true) {
            buildWindow()
        }
    }

    func closeWindow() {
        window?.close()
    }

    override func loadWindow() {
        buildWindow()
    }

    private func buildWindow() {
        let size = style == .monitor ? NSSize(width: 610, height: 524) : NSSize(width: 610, height: 476)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: true)
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.backgroundColor = .clear
        window.isReleasedWhenClosed = false
        self.window = window

        let viewController = GetFullDiskPopViewController(closeSetting: { [weak self] in self?.window?.close() })
        viewController.style = style
        contentViewController = viewController
        window.setFrame(NSRect(x: centerPoint.x - size.width / 2, y: centerPoint.y - size.height / 2,
                               width: size.width, height: size.height), display: true)
    }
}

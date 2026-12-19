// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of KXUICommon `KXPermissionType`.
enum KXPermissionType {
    /// Photos library access.
    case accessPhoto
    /// Automation (create album).
    case createAlbum
}

/// "Go to Settings" click.
typealias SettingButtonEvent = () -> Void
/// "Done" click.
typealias FinishButtonEvent = () -> Void

/// Port of `KXPermissionGuideWndController`: 610×476 permission guide window (Photos,
/// Automation, Full Disk Access). Create, set events/titles, then call `loadWindow()` and show
/// it (`showWindow(nil)` or `NSApp.runModal(for:)`; closing the window calls `NSApp.stopModal()`).
class KXPermissionGuideWndController: NSWindowController {
    var tipsTitle: String
    var descText: String
    var image: NSImage?
    var settingButtonTitle: String?
    var cancelButtonTitle: String?
    var settingButtonEvent: SettingButtonEvent?
    var finishButtonEvent: FinishButtonEvent?
    var cancelButtonEvent: FinishButtonEvent?
    /// Title of the button once authorized.
    var confirmTitle: String?
    /// Re-check Full Disk Access when a window becomes main and switch to "Done" when granted.
    var needCheckMonitorFullDiskAuthorizationStatus = false

    private var centerPoint: CGPoint
    private var guideImageViewHeight: Int
    // Also read by the nonisolated deinit, after the last reference is gone.
    private nonisolated(unsafe) var closeObserver: NSObjectProtocol?

    init(paraentCenterPos centerPos: CGPoint, title: String, descText desc: String, image: NSImage?, guideImageViewHeight height: Int = 410) {
        centerPoint = centerPos
        tipsTitle = title
        descText = desc
        self.image = image
        guideImageViewHeight = height
        super.init(window: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    deinit {
        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
    }

    func closeWindow() {
        window?.close()
    }

    override func loadWindow() {
        let frame = NSRect(x: 0, y: 0, width: 610, height: 476)
        let window = NSWindow(contentRect: frame, styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: true)
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.backgroundColor = .clear
        window.isReleasedWhenClosed = false
        self.window = window

        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
        closeObserver = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { _ in
            MainActor.assumeIsolated { NSApp.stopModal() }
        }

        let vc = KXPermissionGuideViewController()
        vc.tipsTitle = tipsTitle
        vc.descText = descText
        vc.image = image
        vc.okButtonEvent = settingButtonEvent
        vc.finishButtonEvent = finishButtonEvent
        vc.guidImageViewHeight = guideImageViewHeight
        vc.cancelButtonEvent = cancelButtonEvent
        vc.cancelButtonTitle = cancelButtonTitle
        vc.settingButtonTitle = settingButtonTitle
        vc.confirmTitle = confirmTitle
        vc.needCheckMonitorFullDiskAuthorizationStatus = needCheckMonitorFullDiskAuthorizationStatus
        contentViewController = vc

        window.setFrame(NSRect(x: centerPoint.x - frame.width / 2, y: centerPoint.y - frame.height / 2,
                               width: frame.width, height: frame.height), display: true)
    }
}

/// Port of `KXPermissionGuideViewController` (content of `KXPermissionGuideWndController`).
class KXPermissionGuideViewController: KXBaseViewController {
    var tipsTitle = ""
    var descText = ""
    var image: NSImage?
    var okButtonEvent: SettingButtonEvent?
    var finishButtonEvent: FinishButtonEvent?
    var cancelButtonEvent: FinishButtonEvent?
    var needCheckMonitorFullDiskAuthorizationStatus = false
    var guidImageViewHeight = 410
    var settingButtonTitle: String?
    var cancelButtonTitle: String?
    var confirmTitle: String?

    private weak var settingBtn: NSButton?
    private weak var scrollView: NSScrollView?
    private weak var scroller: MMScroller?
    private weak var cancelButton: KXBorderButton?

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func loadView() {
        let view = AcceptsFirstMouseView(frame: NSRect(x: 0, y: 0, width: 610, height: 476))
        view.wantsLayer = true
        view.layer?.cornerRadius = KXCommonHelper.isMacOS11() ? 10 : 5
        view.layer?.masksToBounds = true
        self.view = view
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupViews()
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        if let window = view.window {
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.styleMask = [.fullSizeContentView]
            window.isMovableByWindowBackground = true
        }
        settingBtn?.title = KXL("KXPermissionGuideViewController_setupViews_okBtn_get_permission", "Common")
        if let settingButtonTitle { settingBtn?.title = settingButtonTitle }
        if let cancelButtonTitle { cancelButton?.title = cancelButtonTitle }
        settingBtn?.action = #selector(onOkButtonClick(_:))
    }

    override func viewWillLayout() {
        super.viewWillLayout()
        KXAppThemeHelper.setLayerBackgroundWithMainBgColorFor(scrollView)
        KXAppThemeHelper.setLayerBackgroundWithMainBgColorFor(scroller)
    }

    private func setupViews() {
        let alertImageView = NSImageView()
        alertImageView.image = NSImage(named: "alert1")
        alertImageView.imageScaling = .scaleProportionallyUpOrDown
        view.addSubview(alertImageView)

        let titleLabel = KXViewHelper.createNormalLabel(14, fontColor: KXAppThemeHelper.getTitleColor())
        titleLabel.stringValue = tipsTitle
        view.addSubview(titleLabel)

        let descLabel = KXViewHelper.createNormalLabel(12, fontColor: NSColor(hex: 0x94979B))
        descLabel.stringValue = descText
        descLabel.font = NSFontHelper.getLightSystemFont(12)
        view.addSubview(descLabel)

        let container = NSScrollView()
        container.hasVerticalScroller = true
        container.hasHorizontalScroller = false
        container.horizontalScrollElasticity = .none
        let scroller = MMScroller()
        container.verticalScroller = scroller
        self.scrollView = container
        self.scroller = scroller

        let setImageView = NSImageView()
        setImageView.image = image
        setImageView.imageScaling = .scaleProportionallyUpOrDown
        let clipView = KXFlippedClipView()
        clipView.backgroundColor = KXAppThemeHelper.getMainBgColor()
        clipView.documentView = setImageView
        container.contentView = clipView
        view.addSubview(container)

        let setupBtn = KXViewHelper.createSmallGreenButton(12, title: KXL("KXPermissionGuideViewController_setupViews_okBtn_get_permission", "Common"))
        setupBtn.wantsLayer = true
        setupBtn.layer?.cornerRadius = 2
        setupBtn.target = self
        setupBtn.action = #selector(onOkButtonClick(_:))
        view.addSubview(setupBtn)
        self.settingBtn = setupBtn

        let cancelButton = KXBorderButton()
        cancelButton.title = KXL("KXPermissionGuideViewController_setupViews_cancelButton", "Common")
        cancelButton.target = self
        cancelButton.action = #selector(cancelButtonClick(_:))
        cancelButton.font = .systemFont(ofSize: 12)
        view.addSubview(cancelButton)
        self.cancelButton = cancelButton

        for v in [alertImageView, titleLabel, descLabel, container, setImageView, setupBtn, cancelButton] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
        }
        NSLayoutConstraint.activate([
            alertImageView.topAnchor.constraint(equalTo: view.topAnchor, constant: 31),
            alertImageView.leftAnchor.constraint(equalTo: view.leftAnchor, constant: 23),
            alertImageView.widthAnchor.constraint(equalToConstant: 40),
            alertImageView.heightAnchor.constraint(equalToConstant: 40),

            titleLabel.leftAnchor.constraint(equalTo: alertImageView.rightAnchor, constant: 10),
            titleLabel.topAnchor.constraint(equalTo: view.topAnchor, constant: 30),

            descLabel.leftAnchor.constraint(equalTo: alertImageView.rightAnchor, constant: 10),
            descLabel.topAnchor.constraint(equalTo: view.topAnchor, constant: 51),

            setupBtn.widthAnchor.constraint(equalToConstant: KXLanguage.isChinese ? 60 : 100),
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

            setImageView.topAnchor.constraint(equalTo: clipView.topAnchor),
            setImageView.leftAnchor.constraint(equalTo: clipView.leftAnchor),
            setImageView.widthAnchor.constraint(equalToConstant: 577),
            setImageView.heightAnchor.constraint(equalToConstant: CGFloat(guidImageViewHeight)),
        ])
    }

    @objc private func onOkButtonClick(_ sender: NSButton) {
        okButtonEvent?()
        if !needCheckMonitorFullDiskAuthorizationStatus {
            cancelButton?.isHidden = true
            settingBtn?.title = KXL("KXPermissionGuideViewController_setupViews_okBtn_finish", "Common")
            settingBtn?.action = #selector(closeWindow(_:))
        } else {
            NotificationCenter.default.addObserver(self, selector: #selector(updateButtonStatus),
                                                   name: NSWindow.didBecomeMainNotification, object: nil)
        }
    }

    @objc private func updateButtonStatus() {
        guard KXFullDiskAccessManager.getFullDiskAuthorationStatus() == .authorized else { return }
        cancelButton?.isHidden = true
        settingBtn?.title = confirmTitle ?? KXL("KXPermissionGuideViewController_setupViews_okBtn_finish", "Common")
        settingBtn?.action = #selector(closeWindow(_:))
    }

    @objc private func closeWindow(_ sender: NSButton) {
        finishButtonEvent?()
        sender.window?.close()
    }

    @objc private func cancelButtonClick(_ sender: NSButton) {
        cancelButtonEvent?()
        sender.window?.close()
    }
}

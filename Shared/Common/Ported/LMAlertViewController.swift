// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

typealias SimpleCallback = () -> Void

/// Port of QMUICommon `LMAlertViewController`: 420pt-wide rounded alert (title, optional
/// description, green OK + bordered Cancel) presented as a modal window over a view controller.
/// Set `windowHeigh` before presenting.
class LMAlertViewController: KXBaseViewController {
    var showDesc = false
    var okButton: NSButton!
    var cancelButton: NSButton!
    var titleLabel: NSTextField!
    var descLabel: NSTextField!
    var windowHeigh: CGFloat = 133

    var okButtonCallback: SimpleCallback?
    var cancelButtonCallback: SimpleCallback?
    /// Called after the window closes.
    var windowCloseCallback: SimpleCallback?
    /// Called right after the window is shown.
    var windowShowCallback: SimpleCallback?
    weak var parentController: NSViewController?

    private var okWidth: NSLayoutConstraint?
    private var cancelWidth: NSLayoutConstraint?

    override func loadView() {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 420, height: windowHeigh))
        view.wantsLayer = true
        view.layer?.cornerRadius = LMCommonHelper.isMacOS11() ? 10 : 5
        view.layer?.masksToBounds = true
        self.view = view
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = ""
        setupViews()
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        guard let window = view.window else { return }
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.styleMask = [.fullSizeContentView]
        window.isOpaque = false
        window.showsToolbarButton = false
        window.backgroundColor = .clear

        let screenFrame = window.screen?.frame ?? NSScreen.main?.frame ?? .zero
        var x = screenFrame.width / 2 - window.frame.width / 2
        var y = screenFrame.height / 2 - window.frame.height / 2
        if let parentWindow = parentController?.view.window {
            x = parentWindow.frame.width / 2 - window.frame.width / 2 + parentWindow.frame.origin.x
            y = parentWindow.frame.height / 2 - window.frame.height / 2 + parentWindow.frame.origin.y
        }
        window.setFrame(NSRect(x: x, y: y, width: window.frame.width, height: window.frame.height), display: true)
    }

    private func setupViews() {
        let titleLabel = LMViewHelper.createNormalLabel(14, fontColor: LMAppThemeHelper.getTitleColor())
        titleLabel.maximumNumberOfLines = 3
        titleLabel.cell?.wraps = true
        titleLabel.preferredMaxLayoutWidth = 387
        view.addSubview(titleLabel)
        self.titleLabel = titleLabel

        let descLabel = LMViewHelper.createNormalLabel(12, fontColor: NSColor(hex: 0x94979B))
        descLabel.cell?.wraps = true
        descLabel.preferredMaxLayoutWidth = 387
        view.addSubview(descLabel)
        self.descLabel = descLabel

        let okButton = LMViewHelper.createSmallGreenButton(12, title: "")
        view.addSubview(okButton)
        okButton.wantsLayer = true
        okButton.layer?.cornerRadius = 2
        okButton.target = self
        okButton.action = #selector(onOkButtonClicked)
        self.okButton = okButton

        let cancelButton = LMBorderButton()
        view.addSubview(cancelButton)
        cancelButton.target = self
        cancelButton.action = #selector(onCancelButtonClicked)
        cancelButton.font = .systemFont(ofSize: 12)
        self.cancelButton = cancelButton

        for v in [titleLabel, descLabel, okButton, cancelButton] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
        }
        let okW = okButton.widthAnchor.constraint(equalToConstant: 68)
        let cancelW = cancelButton.widthAnchor.constraint(equalToConstant: 68)
        okWidth = okW
        cancelWidth = cancelW
        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: view.topAnchor, constant: 18),
            titleLabel.leftAnchor.constraint(equalTo: view.leftAnchor, constant: 24),
            titleLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 387),

            descLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 7),
            descLabel.leftAnchor.constraint(equalTo: view.leftAnchor, constant: 24),
            descLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 387),

            okW,
            okButton.heightAnchor.constraint(equalToConstant: 24),
            okButton.rightAnchor.constraint(equalTo: view.rightAnchor, constant: -20),
            okButton.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -21),

            cancelW,
            cancelButton.heightAnchor.constraint(equalToConstant: 24),
            cancelButton.rightAnchor.constraint(equalTo: okButton.leftAnchor, constant: -12),
            cancelButton.centerYAnchor.constraint(equalTo: okButton.centerYAnchor),
        ])
    }

    override func updateViewConstraints() {
        super.updateViewConstraints()
        widenButtonWidth(okButton, okWidth)
        widenButtonWidth(cancelButton, cancelWidth)
    }

    /// Widens a button to its title + 15 (minimum 68).
    private func widenButtonWidth(_ button: NSButton?, _ constraint: NSLayoutConstraint?) {
        guard let button, let constraint, !button.title.isEmpty else { return }
        let textWidth = (button.title as NSString).size(withAttributes: [.font: button.font ?? NSFont.systemFont(ofSize: 12)]).width
        constraint.constant = max(textWidth + 15, 68)
    }

    /// Port of `-showAlertViewAsModalStypeAt:`.
    func showAlertViewAsModalStypeAt(_ viewController: NSViewController?) {
        viewController?.presentAsModalWindow(self)
        windowShowCallback?()
    }

    @objc func onOkButtonClicked() {
        okButtonCallback?()
        closeAlertWindow()
    }

    @objc func onCancelButtonClicked() {
        cancelButtonCallback?()
        closeAlertWindow()
    }

    private func closeAlertWindow() {
        if presentingViewController != nil {
            dismiss(self)
        } else {
            view.window?.close()
        }
        windowCloseCallback?()
    }
}

/// Port of QMUICommon `SourceType`.
enum SourceType {
    case `default`
    /// Smart-clean start page.
    case mainCleanerSmallView
    /// Tool pages.
    case smallToolsView
}

/// Port of `FullDiskAccessPermissionViewController`: "grant Full Disk Access" alert whose
/// OK button opens the `GetFullAccessWndController` guide by default.
class FullDiskAccessPermissionViewController: LMAlertViewController {
    static let isShowRequestFullDiskPermissionAtBeginKey = "is_show_request_full_disk_permission_at_begin"

    var sourceType: SourceType = .default

    override func viewDidLoad() {
        super.viewDidLoad()
        titleLabel.stringValue = KXL("GetFullDiskPremission_Title_10_15", "Common")
        okButton.title = KXL("GetFullDiskPremission_Button_OK_10_15", "Common")
        cancelButton.title = KXL("GetFullDiskPremission_Button_Cancel_10_15", "Common")

        okButtonCallback = { [weak self] in self?.openFullDiskAccessSettingGuidePage() }
        cancelButtonCallback = {}
        windowShowCallback = {
            UserDefaults.standard.set(true, forKey: FullDiskAccessPermissionViewController.isShowRequestFullDiskPermissionAtBeginKey)
        }
    }

    private func centerPoint() -> CGPoint {
        let frame = view.window?.frame ?? .zero
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    func openFullDiskAccessSettingGuidePage() {
        let controller = GetFullAccessWndController.shareInstance()
        controller.setParaentCenterPos(centerPoint(), suceessSeting: nil)
        controller.window?.makeKeyAndOrderFront(nil)
    }

    /// Not authorized and the alert was never shown before.
    static func needShowRequestFullDiskAccessPermissionAlert() -> Bool {
        QMFullDiskAccessManager.getFullDiskAuthorationStatus() != .authorized
            && !UserDefaults.standard.bool(forKey: isShowRequestFullDiskPermissionAtBeginKey)
    }

    /// Shows the alert when Full Disk Access is missing; returns whether it was shown.
    @discardableResult
    static func showFullDiskAccessRequestIfNeeded(withParentController parentController: NSViewController,
                                                  title: String? = nil,
                                                  sourceType type: SourceType = .smallToolsView) -> Bool {
        guard QMFullDiskAccessManager.getFullDiskAuthorationStatus() != .authorized else { return false }
        let controller = FullDiskAccessPermissionViewController()
        controller.sourceType = type
        controller.windowHeigh = 133
        controller.windowCloseCallback = {}
        controller.parentController = parentController
        controller.showAlertViewAsModalStypeAt(parentController)
        controller.titleLabel.stringValue = title ?? KXL("GetFullDiskPremission_Title_10_15", "Common")
        return true
    }

    /// Covers every original `+showFullDiskAccessRequestWithParentController:...` overload.
    /// Nil blocks keep the defaults (OK opens the guide window, Cancel just closes).
    static func showFullDiskAccessRequest(withParentController parentController: NSViewController,
                                          title: String?,
                                          description desc: String? = nil,
                                          okBtnTitle: String? = nil,
                                          windowHeight height: CGFloat = 133,
                                          windowCloseBlock: SimpleCallback? = nil,
                                          okButtonBlock: SimpleCallback? = nil,
                                          cancelButtonBlock: SimpleCallback? = nil) {
        let controller = FullDiskAccessPermissionViewController()
        controller.windowHeigh = height
        controller.parentController = parentController
        controller.showAlertViewAsModalStypeAt(parentController)

        controller.titleLabel.stringValue = title ?? KXL("GetFullDiskPremission_Title_10_15", "Common")
        controller.descLabel.stringValue = desc ?? ""
        controller.okButton.title = okBtnTitle ?? KXL("GetFullDiskPremission_Button_OK_10_15", "Common")
        controller.view.needsUpdateConstraints = true
        controller.windowCloseCallback = windowCloseBlock
        controller.okButtonCallback = okButtonBlock ?? { [weak controller] in controller?.openFullDiskAccessSettingGuidePage() }
        controller.cancelButtonCallback = cancelButtonBlock ?? {}
    }
}

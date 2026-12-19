// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

// Port of KXPhotoCleanViewController (cleaning progress), KXPhotoCleanFinishedViewController,
// KXNoSimilarPhotoResultViewController and CheckDeleteSystemPhotoViewController (Photos
// library items moved to an album for manual deletion).

// MARK: - KXPhotoCleanViewController

final class PCPhotoCleanViewController: PCBaseViewController {
    private var cleanningTitleTextFileld: NSTextField!
    private var progressView: KXProgressView!
    private var currentPath: NSTextField!

    private var totalCountToDel = 0
    private var selfFloderTotalCount = 0
    private var photoFloderTotalCount = 0
    private var progressCount = 0
    private var authorizedForCreateAlbum = false
    /// Album result received while the progress bar was still running.
    private var albumCreateHasFinished = false
    private var progressFinished = false
    private var stopped = false
    /// File names of the selected photos inside the Photos library.
    private var photoArray: [String] = []
    private var resultArray: [PCSimilarPhotoGroup] = []
    private var progressTimer: Timer?
    private var needDeletePathArray: [String] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        cleanningTitleTextFileld = PCLabel(NSRect(x: 156, y: 124, width: 468, height: 45), "",
                                           font: .systemFont(ofSize: 32), color: NSColor(hex: 0x333333), alignment: .center)
        view.addSubview(cleanningTitleTextFileld)
        progressView = KXProgressView(frame: NSRect(x: 240, y: 80, width: 300, height: 5))
        progressView.autoresizingMask = [.maxXMargin, .minYMargin]
        view.addSubview(progressView)
        let imageView = NSImageView(frame: NSRect(x: 300, y: 200, width: 180, height: 180))
        imageView.imageScaling = .scaleProportionallyDown
        imageView.image = NSImage(named: "main_logo")
        view.addSubview(imageView)
        currentPath = PCLabel(NSRect(x: 161, y: 99, width: 458, height: 17), "",
                              font: NSFontHelper.getLightSystemFont(12), color: NSColor(hex: 0x7E7E7E), alignment: .center)
        view.addSubview(currentPath)

        cleanningTitleTextFileld.stringValue = PCL("KXPhotoCleanViewController_viewDidLoad_cleanningTitleTextFileld_1")
        setTitleColorForTextField(cleanningTitleTextFileld)
        currentPath.lineBreakMode = .byTruncatingMiddle
        progressView.value = 0
    }

    func stop() {
        stopped = true
        stopProgressTimer()
    }

    private func startProgressTimer(_ interval: TimeInterval) {
        stopProgressTimer()
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.timerProgressUpdate() }
        }
        RunLoop.current.add(timer, forMode: .common)
        progressTimer = timer
        timer.fire()
    }

    private func stopProgressTimer() {
        progressTimer?.invalidate()
        progressTimer = nil
    }

    private func timerProgressUpdate() {
        progressCount += 1
        let total = needDeletePathArray.count
        var progress = total > 0 ? Float(progressCount) / Float(total) : 1
        progress = min(progress, 1)
        if total > 0 {
            var index = Int(floor(progress * Float(total))) - 1
            index = max(0, min(index, total - 1))
            currentPath.stringValue = needDeletePathArray[index]
            if progressView.actionEnd || progress >= 1 { progressView.value = progress }
        }
        guard abs(progress - 1) < 0.01 else { return }
        stopProgressTimer()
        progressFinished = true
        if photoArray.isEmpty {
            photoWindowController?.showCleanFinishView(totalCountToDel)
        } else if albumCreateHasFinished {
            // The album was ready before the bar finished.
            photoWindowController?.showCheckDeleteSystemPhotoViewController(resultArray, authorizedForCreateAlbum: authorizedForCreateAlbum,
                                                                            systemPhotoArray: photoArray)
        }
        // Otherwise wait for onCreateAlbumFinished.
    }

    /// Called when the album was created (or failed for lack of permission).
    private func onCreateAlbumFinished(_ authorized: Bool) {
        guard !stopped else { return }
        authorizedForCreateAlbum = authorized
        if !progressFinished && authorized {
            // Finish the progress bar quickly, then show the result page.
            albumCreateHasFinished = true
            startProgressTimer(0.02)
            return
        }
        stopProgressTimer()
        photoWindowController?.showCheckDeleteSystemPhotoViewController(resultArray, authorizedForCreateAlbum: authorizedForCreateAlbum,
                                                                        systemPhotoArray: photoArray)
    }

    func deleteSelectItem(_ result: [PCSimilarPhotoGroup]) {
        resultArray = result
        for group in result {
            for item in group.items where item.isSelected {
                needDeletePathArray.append(item.path)
                if PCIsSystemPhotoPath(item.path) {
                    photoFloderTotalCount += 1
                    photoArray.append((item.path as NSString).lastPathComponent)
                } else {
                    selfFloderTotalCount += 1
                }
            }
            totalCountToDel += group.selectedItemCount
        }
        let count = selfFloderTotalCount + photoFloderTotalCount
        let intervalTime = count > 0 ? (0.05 * Double(selfFloderTotalCount) + 0.25 * Double(photoFloderTotalCount)) / Double(count) : 0.05
        startProgressTimer(intervalTime)

        if photoFloderTotalCount > 0 {
            PCPhotoLibrary.addPhotoToAlbum(with: photoArray) { [weak self] authorized in
                self?.onCreateAlbumFinished(authorized)
            }
        }
        if selfFloderTotalCount > 0 {
            PCSimilarPhotoGroup.delSelectedPhotos(in: result)
        }
    }
}

// MARK: - KXPhotoCleanFinishedViewController

final class PCPhotoCleanFinishedViewController: PCBaseViewController {
    var deleteCount = 0
    private var operateButton: NSButton!
    private var descriptionTextField: NSTextField!

    override func viewDidLoad() {
        super.viewDidLoad()
        descriptionTextField = PCLabel(NSRect(x: 0, y: 129, width: 782, height: 45), "",
                                       font: .systemFont(ofSize: 32), color: NSColor(hex: 0x333333), alignment: .center)
        view.addSubview(descriptionTextField)
        let imageView = NSImageView(frame: NSRect(x: 300, y: 205, width: 180, height: 180))
        imageView.imageScaling = .scaleProportionallyDown
        imageView.image = NSImage(named: "DeletePhotoFinish")
        view.addSubview(imageView)

        operateButton = KXViewHelper.createNormalGreenButton(20, title: PCL("KXPhotoCleanFinishedViewController_viewDidLoad_1553065843_2"))
        operateButton.frame = NSRect(x: 316, y: 77, width: 148, height: 48)
        operateButton.target = self
        operateButton.action = #selector(actionFinish)
        view.addSubview(operateButton)
        operateButton.isEnabled = true

        descriptionTextField.stringValue = String(format: PCL("KXPhotoCleanFinishedViewController_viewDidLoad_description _3"), deleteCount)
        setTitleColorForTextField(descriptionTextField)
    }

    @objc private func actionFinish() {
        photoWindowController?.showAddView()
    }
}

// MARK: - KXNoSimilarPhotoResultViewController

final class PCNoSimilarPhotoResultViewController: PCBaseViewController {
    var descriptionString = ""
    private var operateButton: NSButton!
    private var descriptionTextField: NSTextField!

    override func viewDidLoad() {
        super.viewDidLoad()
        descriptionTextField = PCLabel(NSRect(x: 0, y: 145, width: 780, height: 45), "",
                                       font: .systemFont(ofSize: 32), color: NSColor(hex: 0x333333), alignment: .center)
        view.addSubview(descriptionTextField)
        let imageView = NSImageView(frame: NSRect(x: 300, y: 231, width: 180, height: 180))
        imageView.imageScaling = .scaleProportionallyDown
        imageView.image = NSImage(named: "main_logo")
        view.addSubview(imageView)

        descriptionTextField.stringValue = PCL("KXNoSimilarPhotoResultViewController_viewDidLoad_descriptionTextField_1")
        setTitleColorForTextField(descriptionTextField)
        operateButton = KXViewHelper.createNormalGreenButton(20, title: PCL("KXNoSimilarPhotoResultViewController_viewDidLoad_1553065843_2"))
        operateButton.frame = NSRect(x: 316, y: 77, width: 148, height: 48)
        operateButton.target = self
        operateButton.action = #selector(actionFinish)
        view.addSubview(operateButton)
        operateButton.isEnabled = true
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        descriptionTextField.stringValue = descriptionString
    }

    @objc private func actionFinish() {
        photoWindowController?.showAddView()
    }
}

// MARK: - CheckDeleteSystemPhotoViewController

/// Tells the user the Photos library photos were gathered in an album to delete by hand.
final class PCCheckDeleteSystemPhotoViewController: PCBaseViewController {
    private static let loadingViewSize: CGFloat = 160

    private enum OperateButtonState {
        /// Not authorized: "Grant access".
        case getPermission
        /// Open Photos: "Clean now".
        case openPhotoApp
    }

    /// All scanned groups.
    var result: [PCSimilarPhotoGroup] = []
    /// Whether the album could be created.
    var authorizedForCreateAlbum = false
    /// File names of the photos inside the Photos library.
    var systemPhotoArray: [String] = []

    private var hudColorView: NSImageView!
    private var picView: NSImageView!
    private var operateButton: NSButton!
    private var alreadyClean: NSTextField!
    private var needToCleanBySelf: NSTextField!
    private var picDeleteTip: NSTextField!
    private var descTitleTextFileld: NSTextField!
    private var noUseButton: NSButton!
    /// Second line of the (long) English permission tip.
    private var extraText: NSTextField?
    private var selfDefineFloderSize: Int64 = 0
    private var photoFloderSize: Int64 = 0
    private var operateButtonState: OperateButtonState = .openPhotoApp
    private var permissionGuideWndController: KXPermissionGuideWndController?
    private var loadingView: KXBigLoadingView?
    private var loadingText: NSTextField?

    override func viewDidLoad() {
        super.viewDidLoad()
        buildViews()
        setupViews()
        initViewText()
        noUseButton.title = PCL("CheckDeleteSystemPhotoViewController_initViewText_noUseButton_3")
        noUseButton.wantsLayer = true
        noUseButton.layer?.borderWidth = 0.5
        noUseButton.layer?.borderColor = NSColor(hex: 0x94979B).cgColor
        noUseButton.layer?.cornerRadius = 3
        operateButtonState = authorizedForCreateAlbum ? .openPhotoApp : .getPermission

        operateButton = KXViewHelper.createNormalGreenButton(20, title: PCL("CheckDeleteSystemPhotoViewController_viewDidLoad_1553065843_1"))
        resetView()
        operateButton.frame = NSRect(x: 415, y: 69, width: 148, height: 48)
        operateButton.target = self
        view.addSubview(operateButton)
        operateButton.isEnabled = true

        getSelfDefineFolderSize()
        let alreadyStr = sizeDescription(selfDefineFloderSize)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let attributed = NSMutableAttributedString(string: alreadyStr, attributes: [
            .foregroundColor: KXAppThemeHelper.getTitleColor(),
            .paragraphStyle: paragraph,
            .font: NSFont.systemFont(ofSize: 24),
        ])
        let unit = NSRange(location: (alreadyStr as NSString).length - 2, length: 2)
        attributed.addAttribute(.font, value: NSFont.systemFont(ofSize: 14), range: unit)
        needToCleanBySelf.stringValue = String(format: PCL("CheckDeleteSystemPhotoViewController_viewDidLoad_needToCleanBySelf_2"),
                                               sizeDescription(photoFloderSize))
        setTitleColorForTextField(needToCleanBySelf)
        alreadyClean.attributedStringValue = attributed
        if !KXLanguage.isChinese { needToCleanBySelf.font = NSFontHelper.getRegularSystemFont(22) }
    }

    private func buildViews() {
        needToCleanBySelf = PCLabel(NSRect(x: -2, y: 168, width: 784, height: 33), "",
                                    font: .systemFont(ofSize: 24), color: NSColor(hex: 0x333333), alignment: .center)
        view.addSubview(needToCleanBySelf)

        noUseButton = NSButton(frame: NSRect(x: 198, y: 69, width: 168, height: 48))
        noUseButton.bezelStyle = .shadowlessSquare
        noUseButton.isBordered = false
        noUseButton.font = NSFontHelper.getLightSystemFont(20)
        noUseButton.target = self
        noUseButton.action = #selector(giveUpClean(_:))
        view.addSubview(noUseButton)

        hudColorView = NSImageView(frame: NSRect(x: 300, y: 232, width: 180, height: 180))
        hudColorView.imageScaling = .scaleProportionallyDown
        hudColorView.image = NSImage(named: "CleanFinishLogo")
        view.addSubview(hudColorView)

        alreadyClean = PCLabel(NSRect(x: 333, y: 314, width: 115, height: 24), "1.3GB",
                               font: .systemFont(ofSize: 14), color: NSColor(hex: 0x515151), alignment: .center)
        alreadyClean.lineBreakMode = .byTruncatingMiddle
        alreadyClean.allowsEditingTextAttributes = true
        view.addSubview(alreadyClean)

        picDeleteTip = PCLabel(NSRect(x: 356, y: 290, width: 90, height: 20), "",
                               font: .systemFont(ofSize: 12), color: NSColor(hex: 0x94979B), alignment: .center)
        view.addSubview(picDeleteTip)

        picView = NSImageView(frame: NSRect(x: 347, y: 290, width: 21, height: 20))
        picView.imageScaling = .scaleProportionallyDown
        picView.image = NSImage(named: "PartCompelete")
        view.addSubview(picView)

        descTitleTextFileld = PCLabel(NSRect(x: 70, y: 140, width: 640, height: 20), "",
                                      font: NSFontHelper.getLightSystemFont(14), color: NSColor(hex: 0x7E7E7E), alignment: .center)
        view.addSubview(descTitleTextFileld)
    }

    private func initViewText() {
        picDeleteTip.stringValue = PCL("CheckDeleteSystemPhotoViewController_initViewText_picDeleteTip_1")
        descTitleTextFileld.stringValue = PCL("CheckDeleteSystemPhotoViewController_initViewText_descTitleTextFileld_2")
        if !KXLanguage.isChinese {
            descTitleTextFileld.alignment = .left
            descTitleTextFileld.maximumNumberOfLines = 2
            descTitleTextFileld.lineBreakMode = .byWordWrapping
        }
    }

    private func setupViews() {
        for v in [descTitleTextFileld!, picDeleteTip!, picView!] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false }
        NSLayoutConstraint.activate([
            descTitleTextFileld.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            descTitleTextFileld.topAnchor.constraint(equalTo: needToCleanBySelf.bottomAnchor, constant: 5),
            descTitleTextFileld.widthAnchor.constraint(lessThanOrEqualToConstant: 640),
            picDeleteTip.topAnchor.constraint(equalTo: alreadyClean.bottomAnchor, constant: 5),
            picDeleteTip.centerXAnchor.constraint(equalTo: hudColorView.centerXAnchor, constant: 10),
            picView.trailingAnchor.constraint(equalTo: picDeleteTip.leadingAnchor),
            picView.centerYAnchor.constraint(equalTo: picDeleteTip.centerYAnchor),
            picView.widthAnchor.constraint(equalToConstant: 21),
            picView.heightAnchor.constraint(equalToConstant: 20),
        ])
    }

    private func initExtraTextField() {
        if extraText != nil { return }
        let textField = NSTextField()
        textField.backgroundColor = .clear
        textField.textColor = KXAppThemeHelper.getTitleColor()
        textField.font = NSFontHelper.getRegularSystemFont(22)
        textField.stringValue = PCL("CheckDeleteSystemPhotoViewController_automation_needPermission_extraTips")
        textField.isEditable = false
        textField.isBordered = false
        textField.drawsBackground = false
        textField.alignment = .center
        textField.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(textField)
        NSLayoutConstraint.activate([
            textField.topAnchor.constraint(equalTo: needToCleanBySelf.bottomAnchor),
            textField.centerXAnchor.constraint(equalTo: needToCleanBySelf.centerXAnchor),
            textField.widthAnchor.constraint(equalToConstant: 500),
        ])
        extraText = textField
    }

    private func initLoadingView() {
        if loadingView == nil {
            let loading = KXBigLoadingView(frame: NSRect(x: (view.bounds.width - Self.loadingViewSize) / 2, y: 184,
                                                         width: Self.loadingViewSize, height: Self.loadingViewSize))
            view.addSubview(loading)
            loadingView = loading
            let text = NSTextField()
            text.isBezeled = false
            text.drawsBackground = false
            text.isEditable = false
            text.isSelectable = false
            text.stringValue = PCL("CheckDeleteSystemPhotoViewController_cleaning_loadingText")
            text.textColor = NSColor(hex: 0x94979B)
            text.font = NSFontHelper.getLightSystemFont(18)
            text.alignment = .center
            text.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(text)
            NSLayoutConstraint.activate([
                text.topAnchor.constraint(equalTo: loading.bottomAnchor, constant: 20),
                text.heightAnchor.constraint(equalToConstant: 100),
                text.widthAnchor.constraint(equalToConstant: 300),
                text.centerXAnchor.constraint(equalTo: loading.centerXAnchor),
            ])
            loadingText = text
        }
        setViewHidden(true)
    }

    private func setViewHidden(_ hidden: Bool) {
        noUseButton.isHidden = hidden
        operateButton.isHidden = hidden
        alreadyClean.isHidden = hidden
        needToCleanBySelf.isHidden = hidden
        picDeleteTip.isHidden = hidden
        descTitleTextFileld.isHidden = hidden
        picView.isHidden = hidden
        extraText?.isHidden = hidden
        hudColorView.isHidden = hidden
        loadingView?.isHidden = !hidden
        loadingText?.isHidden = !hidden
        if !hidden { loadingView?.invalidate() }
    }

    /// Result of a new attempt to create the album.
    private func receiveNotificationAfterCreateAlbum(_ authorized: Bool) {
        operateButtonState = authorized ? .openPhotoApp : .getPermission
        setViewHidden(false)
        resetView()
    }

    /// The user came back from the permission guide: try again if access is now granted.
    private func receiveNotifactionAfterPermissionSetted() {
        DispatchQueue.global().async { [weak self] in
            guard PCPhotoLibrary.checkAuthorizationForCreateAlbum() else { return }
            KXMain {
                guard let self else { return }
                self.initLoadingView()
                self.scanSystemPhoto()
            }
        }
    }

    private func resetView() {
        resetButton()
        resetTipsView()
    }

    private func resetButton() {
        var operateTitleKey = "CheckDeleteSystemPhotoViewController_viewDidLoad_1553065843_1"
        var cancelTitleKey = "CheckDeleteSystemPhotoViewController_initViewText_noUseButton_3"
        switch operateButtonState {
        case .getPermission:
            operateTitleKey = "CheckDeleteSystemPhotoViewController_button_get_permission"
            cancelTitleKey = "CheckDeleteSystemPhotoViewController_initViewText_noUseButton_cancel"
            operateButton.action = #selector(openPermissionGuideWindow(_:))
        case .openPhotoApp:
            getSelfDefineFolderSize()
            operateButton.action = #selector(openPhotoAppAction)
        }
        operateButton.title = PCL(operateTitleKey)
        noUseButton.title = PCL(cancelTitleKey)
    }

    private func resetTipsView() {
        var titleTips = ""
        switch operateButtonState {
        case .getPermission:
            titleTips = PCL("CheckDeleteSystemPhotoViewController_automation_needPermissionTips")
            descTitleTextFileld.stringValue = ""
            // The English tip is too long for one line.
            if !KXLanguage.isChinese {
                initExtraTextField()
                extraText?.isHidden = false
            }
        case .openPhotoApp:
            titleTips = String(format: PCL("CheckDeleteSystemPhotoViewController_viewDidLoad_needToCleanBySelf_2"), sizeDescription(photoFloderSize))
            descTitleTextFileld.stringValue = PCL("CheckDeleteSystemPhotoViewController_initViewText_descTitleTextFileld_2")
            extraText?.isHidden = true
        }
        needToCleanBySelf.stringValue = titleTips
    }

    private func scanSystemPhoto() {
        PCPhotoLibrary.addPhotoToAlbum(with: systemPhotoArray) { [weak self] authorized in
            self?.receiveNotificationAfterCreateAlbum(authorized)
        }
    }

    private func getSelfDefineFolderSize() {
        selfDefineFloderSize = 0
        photoFloderSize = 0
        for group in result {
            for item in group.items where item.isSelected {
                if PCIsSystemPhotoPath(item.path) {
                    photoFloderSize += item.imageSize
                } else {
                    selfDefineFloderSize += item.imageSize
                }
            }
        }
    }

    @objc private func giveUpClean(_ sender: Any?) {
        photoWindowController?.showAddView()
    }

    @objc private func openPhotoAppAction() {
        PCPhotoLibrary.openPhotosApp()
        photoWindowController?.showAddView()
    }

    @objc private func openPermissionGuideWindow(_ sender: NSButton) {
        // Ask for Photos access first if the user never decided; that alone may be enough.
        if PCPhotoLibrary.photoKitStatus == .notDetermined {
            PCPhotoLibrary.requestPhotoKitAccessIfNeeded { [weak self] status in
                if status == .authorized {
                    self?.receiveNotifactionAfterPermissionSetted()
                } else {
                    self?.showAutomationGuide()
                }
            }
            return
        }
        showAutomationGuide()
    }

    private func showAutomationGuide() {
        if permissionGuideWndController == nil {
            let imageName = KXLanguage.isChinese ? "automation_permission_guide_ch" : "automation_permission_guide_en"
            let controller = KXPermissionGuideWndController(paraentCenterPos: getCenterPoint(),
                                                            title: PCL("CheckDeleteSystemPhotoViewController_automation_permissionGuide_title"),
                                                            descText: PCL("CheckDeleteSystemPhotoViewController_automation_permissionGuide_descText"),
                                                            image: NSImage(named: imageName))
            controller.settingButtonEvent = { PCPhotoLibrary.openPrivacyAutomationPreference() }
            controller.finishButtonEvent = { [weak self] in self?.receiveNotifactionAfterPermissionSetted() }
            permissionGuideWndController = controller
        }
        guard let controller = permissionGuideWndController else { return }
        controller.loadWindow()
        if let window = controller.window { NSApp.runModal(for: window) }
    }

    private func getCenterPoint() -> CGPoint {
        guard let frame = view.window?.frame else { return .zero }
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    /// "%.1f MB" style size (port of this page's -getDeletePictureSizeDescription:).
    private func sizeDescription(_ size: Int64) -> String {
        let fileSize = size / 1000
        if fileSize > 1000 * 1000 * 1000 { return String(format: "%.1f TB", Double(fileSize) / (1000 * 1000 * 1000)) }
        if fileSize > 1000 * 1000 { return String(format: "%.1f GB", Double(fileSize) / (1000 * 1000)) }
        return String(format: "%.1f MB", Double(fileSize) / 1000)
    }
}

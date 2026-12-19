// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import QuartzCore

// Port of KXFloderAddViewController (KoiX launch page) and a private port of
// KXUICommon PathSelectViewController / PathSelectCollectionViewItem /
// NSView+APForwardDraggingDestination for the folder picker.

/// Port of KXFolderSelectorDelegate.
@MainActor
protocol PCFolderSelectorDelegate: AnyObject {
    func duplicateViewAllowFilePaths(_ filePaths: [String]) -> [String]?
    func duplicateChoosePathChanged(_ path: String, isRemove remove: Bool)
    func removeAllChoosePath()
    func addFolderAction()
    func cancelAddAction()
}

/// Root view that forwards drag and drop to a handler (port of ap_forwardDraggingDestinationTo:).
final class PCDropView: NSView {
    weak var draggingTarget: NSDraggingDestination?

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        draggingTarget?.draggingEntered?(sender) ?? []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        draggingTarget?.draggingExited?(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        draggingTarget?.performDragOperation?(sender) ?? false
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        draggingTarget?.draggingEnded?(sender)
    }
}

// MARK: - KXFloderAddViewController

final class PCFolderAddViewController: PCBaseViewController, PCFolderSelectorDelegate, NSDraggingDestination {
    private var operateButton: NSButton!
    private let pathSelectViewController = PCPathSelectViewController()
    private var dragShadowView: NSView!
    private var dragShadowViewLayer: CAShapeLayer?
    private var permissionGuideWndController: KXPermissionGuideWndController?

    override func loadView() {
        let dropView = PCDropView(frame: NSRect(origin: .zero, size: KXToolPage.size))
        dropView.draggingTarget = self
        view = dropView
    }

    /// Built at the tool's size already.
    override func fitToTool() {}

    override func viewDidLoad() {
        super.viewDidLoad()
        operateButton = KXViewHelper.createNormalGreenButton(20, title: PCL("KXFloderAddViewController_viewDidLoad_1553065843_1"))
        view.addSubview(operateButton)
        operateButton.target = self
        operateButton.action = #selector(actionStartScan)
        operateButton.isEnabled = false

        pathSelectViewController.sourceType = 1
        pathSelectViewController.delegate = self
        addChild(pathSelectViewController)
        KXToolUI.launch(in: view, title: nil,
                        headline: KXLocalized("从相似照片中挑出最爱", "Compare similar photos"),
                        description: KXLocalized("添加照片文件夹，分组对比相似照片，选择要保留的版本。",
                                                 "Add folders to compare photos side by side and choose which to keep."),
                        button: operateButton, picker: pathSelectViewController.view, scopes: [])
        initShadowView()
    }

    /// Drag overlay shown while files are dragged over the page.
    private func initShadowView() {
        let shadow = NSView(frame: view.bounds.insetBy(dx: 28, dy: 28))
        shadow.wantsLayer = true
        shadow.autoresizingMask = [.width, .height]
        dragShadowView = shadow
        view.registerForDraggedTypes([.fileURL])
        view.addSubview(shadow)
        shadow.isHidden = true

        let imageView = NSImageView()
        imageView.image = NSImage(named: "pc_add_folder_drag_view_btn_bg")
        imageView.translatesAutoresizingMaskIntoConstraints = false
        shadow.addSubview(imageView)
        let textField = KXViewHelper.createNormalLabel(12, fontColor: .white, fonttype: .light)
        textField.stringValue = PCL("add_folder_drag_folder_tips")
        textField.translatesAutoresizingMaskIntoConstraints = false
        shadow.addSubview(textField)
        NSLayoutConstraint.activate([
            imageView.bottomAnchor.constraint(equalTo: shadow.bottomAnchor, constant: -30),
            imageView.centerXAnchor.constraint(equalTo: shadow.centerXAnchor),
            textField.centerYAnchor.constraint(equalTo: imageView.centerYAnchor),
            textField.centerXAnchor.constraint(equalTo: shadow.centerXAnchor),
        ])
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        // Dashed border and background of the drag overlay.
        let layer = dragShadowViewLayer ?? CAShapeLayer()
        dragShadowViewLayer = layer
        layer.strokeColor = NSColor(hex: 0x027BFF).cgColor
        layer.path = CGPath(rect: dragShadowView.bounds, transform: nil)
        layer.frame = dragShadowView.bounds
        layer.lineWidth = 1
        layer.cornerRadius = 10
        layer.lineCap = .round
        layer.lineDashPattern = [10, 10]
        layer.fillColor = KXAppThemeHelper.getDragShadowViewBgColor().cgColor
        if layer.superlayer == nil { dragShadowView.layer?.addSublayer(layer) }
    }

    // MARK: NSDraggingDestination

    func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        dragShadowView.isHidden = false
        return .copy
    }

    func draggingExited(_ sender: NSDraggingInfo?) {
        dragShadowView.isHidden = true
    }

    func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        dragShadowView.isHidden = true
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                                         options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return pathSelectViewController.addFilePath(urls.map { $0.path })
    }

    func draggingEnded(_ sender: NSDraggingInfo) {
        dragShadowView.isHidden = true
    }

    // MARK: PCFolderSelectorDelegate

    func duplicateChoosePathChanged(_ path: String, isRemove remove: Bool) {
        operateButton.isEnabled = !pathSelectViewController.getChoosePaths().isEmpty
    }

    func duplicateViewAllowFilePaths(_ filePaths: [String]) -> [String]? {
        var result: [String] = []
        let protectPaths = PCFileManagerHelper.systemProtectPath
        for original in filePaths {
            var path = original
            // macOS 10.15+: the data volume can also be mounted at /System/Volumes/Data.
            let dataSystemPath = "/System/Volumes/Data"
            if path.hasPrefix(dataSystemPath) { path = String(path.dropFirst(dataSystemPath.count)) }
            if !FileManager.default.fileExists(atPath: path) {
                NSLog("PhotoClean: path not exist :%@", path)
                continue
            }
            if KXiCloudPathHelper.isICloudPath(path) { path = KXiCloudPathHelper.getICloudContainerPath() }
            for protectPath in protectPaths where path.hasPrefix(protectPath) && !KXiCloudPathHelper.isICloudSubPath(path) {
                // A system protected folder was chosen.
                return nil
            }
            if path.contains("Pictures/Photos Library") {
                result.append(path)
                continue
            }
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue, !path.contains(".app") {
                result.append(path)
            }
        }
        return result
    }

    func removeAllChoosePath() {
        operateButton.isEnabled = false
    }

    func addFolderAction() {}
    func cancelAddAction() {}

    // MARK: actions

    @objc private func actionStartScan() {
        let choosePaths = pathSelectViewController.getChoosePaths()
        if choosePaths.isEmpty { return }
        // Photos permission is only needed when the system library is included.
        guard PCFileManagerHelper.isContainPhotoLibrary(choosePaths) else {
            photoTool?.showScanView(choosePaths)
            return
        }
        PCPhotoLibrary.requestPhotoKitAccessIfNeeded { [weak self] status in
            guard let self else { return }
            // The library's files are scanned directly, so what matters is whether they
            // can be read; Photos access or Full Disk Access gives that.
            if PCPhotoLibrary.checkAuthorizationForAccessAlbum() != .denied {
                self.photoTool?.showScanView(choosePaths)
            } else if status == .authorized {
                KXFullDiskAccess.request(from: self.view.window,
                                         message: PCL("KXFloderAddViewController_alertDialog_content_needPermission"))
            } else {
                self.popAlertDialogForNeedPermission()
            }
        }
    }

    /// Tells the user that access to the Photos library is needed.
    private func popAlertDialogForNeedPermission() {
        let alert = NSAlert()
        alert.addButton(withTitle: PCL("KXFloderAddViewController_alertDialog_okButton_getPermission"))
        alert.addButton(withTitle: PCL("KXFloderAddViewController_alertDialog_cancelButton"))
        alert.messageText = PCL("KXFloderAddViewController_alertDialog_content_needPermission")
        guard let window = view.window else { return }
        alert.beginSheetModal(for: window) { [weak self] code in
            if code == .alertFirstButtonReturn { self?.openPermissionGuideWindow() }
        }
    }

    private func getCenterPoint() -> CGPoint {
        guard let frame = view.window?.frame else { return .zero }
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    private func openPermissionGuideWindow() {
        if permissionGuideWndController == nil {
            let imageName = KXLanguage.isChinese ? "access_photo_permission_guide_ch" : "access_photo_permission_guide_en"
            let controller = KXPermissionGuideWndController(paraentCenterPos: getCenterPoint(),
                                                            title: PCL("KXFloderAddViewController_accessPhoto_permissionGuide_title"),
                                                            descText: PCL("KXFloderAddViewController_accessPhoto_permissionGuide_descText"),
                                                            image: NSImage(named: imageName))
            controller.settingButtonEvent = { PCPhotoLibrary.openPrivacyPhotoPreference() }
            permissionGuideWndController = controller
        }
        guard let controller = permissionGuideWndController else { return }
        controller.loadWindow()
        // Modal like the original; closing the guide window stops the modal session.
        if let window = controller.window { NSApp.runModal(for: window) }
    }
}

// MARK: - PathSelectViewController

/// Private port of KXUICommon PathSelectViewController (400×80 folder picker).
final class PCPathSelectViewController: NSViewController, NSCollectionViewDelegate, NSCollectionViewDataSource, NSOpenSavePanelDelegate {
    weak var delegate: PCFolderSelectorDelegate?
    /// 1: similar photos, 2: duplicate files.
    var sourceType = 0

    private var pathArray: [String] = []
    private var collectionView: NSCollectionView!
    private var scrollView: NSScrollView!
    private var firstAddContainer: NSView!
    private var firstAddButton: KXImageButton!
    private var firstAddTipsLabel: NSTextField!
    private var continueAddContainer: NSView!
    private var continueAddButton: KXImageButton!
    private var continueAddTipsLabel: NSTextField!
    private var continueAddSystemPhotoText: NSTextField!
    private static let itemIdentifier = NSUserInterfaceItemIdentifier("FolderSelectCollectionViewIdentifier")

    override func loadView() {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 80))
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.clear.cgColor
        self.view = view
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        initFirstAddContainer()
        initContinueAddContainer()
        initCollectionViews()
        firstAddContainer.isHidden = false
        continueAddContainer.isHidden = true
    }

    private func pin<V: NSView>(_ v: V) -> V {
        v.translatesAutoresizingMaskIntoConstraints = false
        return v
    }

    private func initFirstAddContainer() {
        firstAddContainer = pin(NSView())
        view.addSubview(firstAddContainer)
        firstAddButton = KXImageButton()
        _ = pin(firstAddButton)
        firstAddButton.focusRingType = .none
        firstAddContainer.addSubview(firstAddButton)
        firstAddButton.hoverImage = NSImage(named: "icon_path_select_first_add_hover")
        firstAddButton.downImage = NSImage(named: "icon_path_select_first_add_down")
        firstAddButton.defaultImage = NSImage(named: "icon_path_select_first_add_normal")
        firstAddButton.isBordered = false
        firstAddButton.imageScaling = .scaleProportionallyUpOrDown
        firstAddButton.title = ""
        firstAddButton.applyImageAndColor()
        firstAddButton.target = self
        firstAddButton.action = #selector(beginOpenPanel)

        firstAddTipsLabel = pin(NSTextField())
        firstAddContainer.addSubview(firstAddTipsLabel)
        firstAddTipsLabel.isBordered = false
        firstAddTipsLabel.isEditable = false
        firstAddTipsLabel.drawsBackground = false
        firstAddTipsLabel.textColor = KXAppThemeHelper.getTipsTextColor()
        firstAddTipsLabel.font = .systemFont(ofSize: 12)
        firstAddTipsLabel.stringValue = KXL("PathSelectViewController_addFolder_button_tips", "Common")

        var constraints: [NSLayoutConstraint] = []
        // "Find system photos" link under the tips when the Photos library exists.
        if sourceType == 1 && PCFileManagerHelper.systemPhotoLibraryPath != nil {
            let systemPhotoText = pin(KXViewHelper.createNormalLabel(12, fontColor: NSColor(hex: 0x057CFF)))
            systemPhotoText.stringValue = KXL("PathSelectViewController_add_system_photo", "Common")
            firstAddContainer.addSubview(systemPhotoText)
            constraints += [
                firstAddTipsLabel.leadingAnchor.constraint(equalTo: firstAddButton.trailingAnchor, constant: 15),
                firstAddTipsLabel.topAnchor.constraint(equalTo: view.topAnchor, constant: 20),
                systemPhotoText.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -20),
                systemPhotoText.leadingAnchor.constraint(equalTo: firstAddTipsLabel.leadingAnchor),
            ]
            systemPhotoText.addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(addSystemPhotoPath)))
        } else {
            constraints += [
                firstAddTipsLabel.centerYAnchor.constraint(equalTo: firstAddContainer.centerYAnchor),
                firstAddTipsLabel.leadingAnchor.constraint(equalTo: firstAddButton.trailingAnchor, constant: 15),
            ]
        }
        constraints += [
            firstAddContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            firstAddContainer.trailingAnchor.constraint(equalTo: firstAddTipsLabel.trailingAnchor, constant: 5),
            firstAddContainer.topAnchor.constraint(equalTo: view.topAnchor),
            firstAddContainer.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            firstAddButton.widthAnchor.constraint(equalToConstant: 80),
            firstAddButton.heightAnchor.constraint(equalToConstant: 80),
            firstAddButton.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            firstAddButton.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ]
        NSLayoutConstraint.activate(constraints)
    }

    private func initContinueAddContainer() {
        continueAddContainer = pin(NSView())
        view.addSubview(continueAddContainer)
        continueAddContainer.isHidden = true
        continueAddContainer.wantsLayer = true

        continueAddButton = KXImageButton()
        _ = pin(continueAddButton)
        continueAddButton.focusRingType = .none
        continueAddContainer.addSubview(continueAddButton)
        let suffix = KXLanguage.isChinese ? "ch" : "en"
        continueAddButton.hoverImage = NSImage(named: "icon_path_select_continue_add_hover_\(suffix)")
        continueAddButton.defaultImage = NSImage(named: "icon_path_select_continue_add_normal_\(suffix)")
        continueAddButton.downImage = NSImage(named: "icon_path_select_continue_add_down_\(suffix)")
        continueAddButton.isBordered = false
        continueAddButton.imageScaling = .scaleProportionallyUpOrDown
        continueAddButton.title = ""
        continueAddButton.applyImageAndColor()
        continueAddButton.target = self
        continueAddButton.action = #selector(beginOpenPanel)

        continueAddTipsLabel = pin(KXViewHelper.createNormalLabel(12, fontColor: KXAppThemeHelper.getTipsTextColor()))
        continueAddTipsLabel.stringValue = KXL("PathSelectViewController_addFolder_button_continue_tips", "Common")
        continueAddContainer.addSubview(continueAddTipsLabel)

        continueAddSystemPhotoText = pin(KXViewHelper.createNormalLabel(12, fontColor: NSColor(hex: 0x057CFF)))
        continueAddSystemPhotoText.stringValue = KXL("PathSelectViewController_add_system_photo", "Common")
        continueAddSystemPhotoText.addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(addSystemPhotoPath)))
        continueAddContainer.addSubview(continueAddSystemPhotoText)

        let english = !KXLanguage.isChinese
        let buttonWidth: CGFloat = english ? 74 : 100
        var constraints: [NSLayoutConstraint] = [
            continueAddButton.widthAnchor.constraint(equalToConstant: buttonWidth),
            continueAddButton.heightAnchor.constraint(equalToConstant: 35),
            continueAddButton.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            continueAddContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            continueAddContainer.topAnchor.constraint(equalTo: view.topAnchor),
            continueAddContainer.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            continueAddTipsLabel.leadingAnchor.constraint(equalTo: continueAddButton.leadingAnchor, constant: 38),
            continueAddTipsLabel.centerYAnchor.constraint(equalTo: continueAddButton.centerYAnchor),
        ]
        if sourceType == 1 && PCFileManagerHelper.systemPhotoLibraryPath != nil {
            constraints += [
                continueAddButton.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -10),
                continueAddSystemPhotoText.topAnchor.constraint(equalTo: continueAddButton.bottomAnchor, constant: 8),
                continueAddContainer.widthAnchor.constraint(equalToConstant: english ? 120 : 100),
                english ? continueAddSystemPhotoText.leadingAnchor.constraint(equalTo: continueAddButton.leadingAnchor)
                        : continueAddSystemPhotoText.centerXAnchor.constraint(equalTo: continueAddButton.centerXAnchor),
            ]
        } else {
            continueAddSystemPhotoText.isHidden = true
            constraints += [
                continueAddButton.centerYAnchor.constraint(equalTo: view.centerYAnchor),
                continueAddContainer.widthAnchor.constraint(equalToConstant: buttonWidth),
            ]
        }
        NSLayoutConstraint.activate(constraints)
    }

    private func initCollectionViews() {
        collectionView = NSCollectionView()
        collectionView.backgroundColors = [.clear]
        let flowLayout = NSCollectionViewFlowLayout()
        flowLayout.itemSize = NSSize(width: 68, height: 100)
        flowLayout.sectionInset = NSEdgeInsetsZero
        flowLayout.minimumInteritemSpacing = 10
        flowLayout.minimumLineSpacing = 10
        flowLayout.scrollDirection = .horizontal
        collectionView.collectionViewLayout = flowLayout

        scrollView = pin(NSScrollView())
        view.addSubview(scrollView)
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = true
        scrollView.horizontalScroller?.alphaValue = 0
        scrollView.documentView = collectionView
        scrollView.isHidden = true
        collectionView.delegate = self
        collectionView.dataSource = self
        collectionView.register(PCPathSelectCollectionViewItem.self, forItemWithIdentifier: Self.itemIdentifier)
        NSLayoutConstraint.activate([
            scrollView.widthAnchor.constraint(equalToConstant: 263),
            scrollView.heightAnchor.constraint(equalToConstant: 100),
            scrollView.leadingAnchor.constraint(equalTo: continueAddContainer.trailingAnchor, constant: 22),
            scrollView.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
    }

    @objc private func addSystemPhotoPath() {
        let home = String.getUserHomePath()
        var photoPath = "\(home)/Pictures/Photos Library.photoslibrary"
        if !FileManager.default.fileExists(atPath: photoPath) {
            photoPath = "\(home)/Pictures/照片图库.photoslibrary"
        }
        addFilePath([photoPath])
    }

    func addFilePathToView(_ path: String) {
        addFilePath([path])
    }

    func getChoosePaths() -> [String] { pathArray }

    // MARK: collection view

    func numberOfSections(in collectionView: NSCollectionView) -> Int { 1 }

    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int { pathArray.count }

    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        let item = collectionView.makeItem(withIdentifier: Self.itemIdentifier, for: indexPath)
        if let viewItem = item as? PCPathSelectCollectionViewItem, indexPath.item < pathArray.count {
            viewItem.onRemove = { [weak self] path in self?.removeFilePath(path) }
            viewItem.updateView(with: pathArray[indexPath.item])
        }
        return item
    }

    /// Adds paths after the delegate filtered them; returns false when nothing could be added.
    @discardableResult
    func addFilePath(_ paths: [String]) -> Bool {
        var waiting = paths
        if waiting.count == 1, pathArray.contains(waiting[0]) { return false }
        waiting = delegate?.duplicateViewAllowFilePaths(waiting) ?? []
        if waiting.isEmpty && pathArray.isEmpty { return false }
        let count = pathArray.count
        for path in waiting where !pathArray.contains(path) {
            pathArray.insert(path, at: 0)
            delegate?.duplicateChoosePathChanged(path, isRemove: false)
        }
        collectionView.reloadData()
        if count == 0 && !pathArray.isEmpty { showCollectionView() }
        return true
    }

    private func removeFilePath(_ path: String) {
        guard let index = pathArray.firstIndex(of: path) else { return }
        pathArray.remove(at: index)
        delegate?.duplicateChoosePathChanged(path, isRemove: true)
        NSAnimationContext.current.duration = 0.5
        collectionView.animator().deleteItems(at: [IndexPath(item: index, section: 0)])
        if pathArray.isEmpty { hideCollectionView() }
    }

    private func showCollectionView() {
        scrollView.isHidden = false
        continueAddContainer.layer?.removeAllAnimations()
        continueAddContainer.isHidden = false
        firstAddContainer.isHidden = true
        firstAddContainer.alphaValue = 0
    }

    private func hideCollectionView() {
        scrollView.isHidden = true
        continueAddContainer.isHidden = true
        firstAddContainer.isHidden = false
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 1
            firstAddContainer.animator().alphaValue = 1
        }
    }

    // MARK: open panel

    @objc private func beginOpenPanel() {
        let openPanel = NSOpenPanel()
        openPanel.canChooseFiles = false
        openPanel.canChooseDirectories = true
        openPanel.canCreateDirectories = false
        openPanel.delegate = self
        openPanel.prompt = (Locale.preferredLanguages.first ?? "").contains("zh") ? "添加" : "Add"
        delegate?.addFolderAction()
        guard let window = view.window else { return }
        openPanel.beginSheetModal(for: window) { [weak self] result in
            guard let self else { return }
            if result == .OK, let path = openPanel.url?.path {
                self.addFilePath([path])
            } else {
                self.delegate?.cancelAddAction()
            }
        }
    }

    func panel(_ sender: Any, shouldEnable url: URL) -> Bool {
        let path = url.path
        if path.isEmpty || path == "/" { return false }
        return !(delegate?.duplicateViewAllowFilePaths([path]) ?? []).isEmpty
    }
}

/// Private port of PathSelectCollectionViewItem.
final class PCPathSelectCollectionViewItem: NSCollectionViewItem {
    var onRemove: ((String) -> Void)?
    private var path = ""
    private let folderImageView = NSImageView()
    private let folderNameLabel = NSTextField()

    override func loadView() {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 50, height: 100))
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.clear.cgColor
        self.view = view
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        folderImageView.translatesAutoresizingMaskIntoConstraints = false
        folderImageView.imageScaling = .scaleProportionallyUpOrDown
        folderImageView.imageAlignment = .alignCenter
        view.addSubview(folderImageView)

        let deleteButton = NSButton(frame: .zero)
        deleteButton.translatesAutoresizingMaskIntoConstraints = false
        deleteButton.imageScaling = .scaleProportionallyUpOrDown
        deleteButton.bezelStyle = .texturedSquare
        deleteButton.setButtonType(.momentaryPushIn)
        deleteButton.isBordered = false
        deleteButton.title = ""
        deleteButton.image = NSImage(named: "icon_path_delete_normal")
        deleteButton.target = self
        deleteButton.action = #selector(clickDeleteButton)
        view.addSubview(deleteButton)

        folderNameLabel.translatesAutoresizingMaskIntoConstraints = false
        folderNameLabel.isBordered = false
        folderNameLabel.isEditable = false
        folderNameLabel.drawsBackground = false
        folderNameLabel.font = .systemFont(ofSize: 12)
        folderNameLabel.alignment = .center
        folderNameLabel.lineBreakMode = .byTruncatingMiddle
        view.addSubview(folderNameLabel)

        NSLayoutConstraint.activate([
            folderImageView.widthAnchor.constraint(equalToConstant: 44),
            folderImageView.heightAnchor.constraint(equalToConstant: 44),
            folderImageView.topAnchor.constraint(equalTo: view.topAnchor, constant: 17),
            folderImageView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            deleteButton.widthAnchor.constraint(equalToConstant: 21),
            deleteButton.heightAnchor.constraint(equalToConstant: 21),
            deleteButton.topAnchor.constraint(equalTo: folderImageView.topAnchor),
            deleteButton.leadingAnchor.constraint(equalTo: folderImageView.trailingAnchor, constant: -13),
            folderNameLabel.topAnchor.constraint(equalTo: folderImageView.bottomAnchor, constant: 4),
            folderNameLabel.centerXAnchor.constraint(equalTo: folderImageView.centerXAnchor),
            folderNameLabel.widthAnchor.constraint(equalToConstant: 68),
        ])
    }

    func updateView(with path: String) {
        self.path = path
        folderImageView.image = NSImage(named: "icon_folder")
        folderNameLabel.stringValue = (path as NSString).lastPathComponent
    }

    @objc private func clickDeleteButton() {
        onRemove?(path)
    }
}

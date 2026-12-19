// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

// Private port of KXUICommon PathSelectViewController + PathSelectCollectionViewItem
// (sourceType 2, duplicate files): "add folder" button and the list of chosen folders.

/// Port of KXFolderSelectorDelegate.
@MainActor
protocol DFFolderSelectorDelegate: AnyObject {
    func duplicateViewAllowFilePaths(_ filePaths: [String]) -> [String]?
    func duplicateChoosePathChanged(_ path: String, isRemove remove: Bool)
    func removeAllChoosePath()
    func addFolderAction()
    func cancelAddAction()
}

/// Port of PathSelectCollectionViewItem (68 × 100 folder tile with a delete badge).
final class DFPathSelectCollectionViewItem: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("FolderSelectCollectionViewIdentifier")

    private let folderImageView = NSImageView()
    private let folderNameLabel = NSTextField()
    private var path: String?
    var removeHandler: ((String) -> Void)?

    override func loadView() {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 50, height: 100))
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.clear.cgColor
        self.view = view
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        folderImageView.imageScaling = .scaleProportionallyUpOrDown
        folderImageView.imageAlignment = .alignCenter

        let deleteButton = NSButton(frame: .zero)
        deleteButton.imageScaling = .scaleProportionallyUpOrDown
        deleteButton.bezelStyle = .texturedSquare
        deleteButton.setButtonType(.momentaryPushIn)
        deleteButton.isBordered = false
        deleteButton.title = ""
        deleteButton.image = NSImage(named: "icon_path_delete_normal")
        deleteButton.target = self
        deleteButton.action = #selector(clickDeleteButton)

        folderNameLabel.isBordered = false
        folderNameLabel.isEditable = false
        folderNameLabel.drawsBackground = false
        folderNameLabel.font = .systemFont(ofSize: 12)
        folderNameLabel.alignment = .center
        folderNameLabel.lineBreakMode = .byTruncatingMiddle

        for subview in [folderImageView, deleteButton, folderNameLabel] as [NSView] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
        }
        NSLayoutConstraint.activate([
            folderImageView.widthAnchor.constraint(equalToConstant: 44),
            folderImageView.heightAnchor.constraint(equalToConstant: 44),
            folderImageView.topAnchor.constraint(equalTo: view.topAnchor, constant: 17),
            folderImageView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            deleteButton.widthAnchor.constraint(equalToConstant: 21),
            deleteButton.heightAnchor.constraint(equalToConstant: 21),
            deleteButton.topAnchor.constraint(equalTo: folderImageView.topAnchor),
            deleteButton.leftAnchor.constraint(equalTo: folderImageView.rightAnchor, constant: -13),
            folderNameLabel.topAnchor.constraint(equalTo: folderImageView.bottomAnchor, constant: 4),
            folderNameLabel.centerXAnchor.constraint(equalTo: folderImageView.centerXAnchor),
            folderNameLabel.widthAnchor.constraint(equalToConstant: 68),
        ])
    }

    func updateViewWith(_ path: String) {
        self.path = path
        folderImageView.image = NSImage(named: "icon_folder")
        // The original shows the last path component (display name is computed but unused).
        folderNameLabel.stringValue = (path as NSString).lastPathComponent
    }

    @objc private func clickDeleteButton() {
        if let path { removeHandler?(path) }
    }
}

/// Port of PathSelectViewController (400 × 80).
final class DFPathSelectViewController: KXBaseViewController, NSCollectionViewDataSource, NSCollectionViewDelegate,
    NSOpenSavePanelDelegate {
    weak var delegate: DFFolderSelectorDelegate?
    /// 1: similar photos, 2: duplicate files.
    var sourceType = 2

    private var pathArray: [String] = []
    private let collectionView = NSCollectionView()
    private let scrollView = NSScrollView()
    private let firstAddContainer = NSView()
    private let firstAddButton = KXImageButton()
    private let firstAddTipsLabel = NSTextField()
    private let continueAddContainer = NSView()
    private let continueAddButton = KXImageButton()
    private var continueAddTipsLabel: NSTextField!
    private var scrollConstraintsInstalled = false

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

    func getChoosePaths() -> [String] { pathArray }

    func addFilePathToView(_ path: String) { _ = addFilePath([path]) }

    // MARK: views

    private func initFirstAddContainer() {
        firstAddContainer.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(firstAddContainer)
        firstAddButton.focusRingType = .none
        firstAddButton.hoverImage = NSImage(named: "icon_path_select_first_add_hover")
        firstAddButton.downImage = NSImage(named: "icon_path_select_first_add_down")
        firstAddButton.defaultImage = NSImage(named: "icon_path_select_first_add_normal")
        firstAddButton.isBordered = false
        firstAddButton.title = ""
        firstAddButton.setUp()
        firstAddButton.target = self
        firstAddButton.action = #selector(beginOpenPanel)
        firstAddButton.translatesAutoresizingMaskIntoConstraints = false
        firstAddContainer.addSubview(firstAddButton)

        firstAddTipsLabel.isBordered = false
        firstAddTipsLabel.isEditable = false
        firstAddTipsLabel.drawsBackground = false
        firstAddTipsLabel.textColor = KXAppThemeHelper.getTipsTextColor()
        firstAddTipsLabel.font = .systemFont(ofSize: 12)
        firstAddTipsLabel.stringValue = KXL("PathSelectViewController_addFolder_button_tips", "Common")
        firstAddTipsLabel.translatesAutoresizingMaskIntoConstraints = false
        firstAddContainer.addSubview(firstAddTipsLabel)

        NSLayoutConstraint.activate([
            firstAddTipsLabel.centerYAnchor.constraint(equalTo: firstAddContainer.centerYAnchor),
            firstAddTipsLabel.leftAnchor.constraint(equalTo: firstAddButton.rightAnchor, constant: 15),
            firstAddContainer.leftAnchor.constraint(equalTo: view.leftAnchor),
            firstAddContainer.rightAnchor.constraint(equalTo: firstAddTipsLabel.rightAnchor, constant: 5),
            firstAddContainer.topAnchor.constraint(equalTo: view.topAnchor),
            firstAddContainer.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            firstAddButton.widthAnchor.constraint(equalToConstant: 80),
            firstAddButton.heightAnchor.constraint(equalToConstant: 80),
            firstAddButton.leftAnchor.constraint(equalTo: view.leftAnchor),
            firstAddButton.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
    }

    private func initContinueAddContainer() {
        continueAddContainer.translatesAutoresizingMaskIntoConstraints = false
        continueAddContainer.wantsLayer = true
        view.addSubview(continueAddContainer)
        continueAddContainer.isHidden = true

        let english = !KXLanguage.isChinese
        let suffix = english ? "en" : "ch"
        continueAddButton.focusRingType = .none
        continueAddButton.hoverImage = NSImage(named: "icon_path_select_continue_add_hover_\(suffix)")
        continueAddButton.defaultImage = NSImage(named: "icon_path_select_continue_add_normal_\(suffix)")
        continueAddButton.downImage = NSImage(named: "icon_path_select_continue_add_down_\(suffix)")
        continueAddButton.isBordered = false
        continueAddButton.title = ""
        continueAddButton.setUp()
        continueAddButton.target = self
        continueAddButton.action = #selector(beginOpenPanel)
        continueAddButton.translatesAutoresizingMaskIntoConstraints = false
        continueAddContainer.addSubview(continueAddButton)

        continueAddTipsLabel = KXViewHelper.createNormalLabel(12, fontColor: KXAppThemeHelper.getTipsTextColor())
        continueAddTipsLabel.stringValue = KXL("PathSelectViewController_addFolder_button_continue_tips", "Common")
        continueAddTipsLabel.translatesAutoresizingMaskIntoConstraints = false
        continueAddContainer.addSubview(continueAddTipsLabel)

        // sourceType 2: no "system photo library" link.
        let width: CGFloat = english ? 74 : 100
        NSLayoutConstraint.activate([
            continueAddButton.widthAnchor.constraint(equalToConstant: width),
            continueAddButton.heightAnchor.constraint(equalToConstant: 35),
            continueAddButton.leftAnchor.constraint(equalTo: view.leftAnchor),
            continueAddButton.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            continueAddContainer.leftAnchor.constraint(equalTo: view.leftAnchor),
            continueAddContainer.widthAnchor.constraint(equalToConstant: width),
            continueAddContainer.topAnchor.constraint(equalTo: view.topAnchor),
            continueAddContainer.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            continueAddTipsLabel.leftAnchor.constraint(equalTo: continueAddButton.leftAnchor, constant: 38),
            continueAddTipsLabel.centerYAnchor.constraint(equalTo: continueAddButton.centerYAnchor),
        ])
    }

    private func initCollectionViews() {
        collectionView.backgroundColors = [.clear]
        let flowLayout = NSCollectionViewFlowLayout()
        flowLayout.itemSize = NSSize(width: 68, height: 100)
        flowLayout.sectionInset = NSEdgeInsetsZero
        flowLayout.minimumInteritemSpacing = 10
        flowLayout.minimumLineSpacing = 10
        flowLayout.scrollDirection = .horizontal
        collectionView.collectionViewLayout = flowLayout

        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = true
        scrollView.horizontalScroller?.alphaValue = 0
        scrollView.autoresizesSubviews = true
        scrollView.documentView = collectionView
        view.addSubview(scrollView)

        collectionView.delegate = self
        collectionView.dataSource = self
        collectionView.register(DFPathSelectCollectionViewItem.self, forItemWithIdentifier: DFPathSelectCollectionViewItem.identifier)
    }

    // MARK: collection view

    func numberOfSections(in collectionView: NSCollectionView) -> Int { 1 }

    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int { pathArray.count }

    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        let item = collectionView.makeItem(withIdentifier: DFPathSelectCollectionViewItem.identifier, for: indexPath)
        guard let viewItem = item as? DFPathSelectCollectionViewItem else { return item }
        viewItem.removeHandler = { [weak self] path in self?.removeFilePath(path) }
        viewItem.updateViewWith(pathArray[indexPath.item])
        return viewItem
    }

    // MARK: path changes

    /// Port of `-addFilePath:` (string or array). Returns whether anything is shown.
    @discardableResult
    func addFilePath(_ paths: [String]) -> Bool {
        if paths.count == 1, pathArray.contains(paths[0]) { return false }
        let allowed = delegate?.duplicateViewAllowFilePaths(paths) ?? []
        if allowed.isEmpty && pathArray.isEmpty { return false }
        let count = pathArray.count
        for path in allowed where !pathArray.contains(path) {
            pathArray.insert(path, at: 0)
            delegate?.duplicateChoosePathChanged(path, isRemove: false)
        }
        collectionView.reloadData()
        if count == 0 { showCollectionView() }
        return true
    }

    private func removeFilePath(_ path: String) {
        guard let removeIndex = pathArray.firstIndex(of: path) else { return }
        pathArray.remove(at: removeIndex)
        delegate?.duplicateChoosePathChanged(path, isRemove: true)
        NSAnimationContext.current.duration = 0.5
        collectionView.animator().deleteItems(at: [IndexPath(item: removeIndex, section: 0)])
        if pathArray.isEmpty { hideCollectionView() }
    }

    private func showCollectionView() {
        scrollView.isHidden = false
        if !scrollConstraintsInstalled {
            scrollConstraintsInstalled = true
            scrollView.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                scrollView.widthAnchor.constraint(equalToConstant: 263),
                scrollView.heightAnchor.constraint(equalToConstant: 100),
                scrollView.leftAnchor.constraint(equalTo: continueAddContainer.rightAnchor, constant: 22),
                scrollView.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            ])
        }
        continueAddContainer.layer?.removeAllAnimations()
        continueAddContainer.isHidden = false
        firstAddContainer.isHidden = true
        firstAddContainer.alphaValue = 0
    }

    private func hideCollectionView() {
        scrollView.isHidden = true
        hideContinueAddContainerAnimation()
        firstAddContainer.isHidden = false
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 1
            firstAddContainer.animator().alphaValue = 1
        }
    }

    /// Slides the "continue" button away to the left.
    private func hideContinueAddContainerAnimation() {
        guard let layer = continueAddContainer.layer else { return }
        let animation = CABasicAnimation(keyPath: "position")
        animation.duration = 0.3
        animation.repeatCount = 1
        animation.fromValue = NSValue(point: layer.position)
        animation.toValue = NSValue(point: NSPoint(x: -200, y: 0))
        animation.isRemovedOnCompletion = false
        animation.fillMode = .forwards
        layer.add(animation, forKey: "move-layer")
    }

    // MARK: open panel

    @objc private func beginOpenPanel() {
        let openPanel = NSOpenPanel()
        openPanel.canChooseFiles = false
        openPanel.canChooseDirectories = true
        openPanel.canCreateDirectories = false
        openPanel.delegate = self
        let language = Locale.preferredLanguages.first ?? ""
        openPanel.prompt = language.contains("zh") ? "添加" : "Add"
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
        guard let allowed = delegate?.duplicateViewAllowFilePaths([path]) else { return false }
        return !allowed.isEmpty
    }
}

// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import CoreImage

// Port of KXSimilarPhotoResultViewContoller (grouped photo grid), KXPhotoCollectionViewHeader,
// KXPhotoCollectionViewLayout / KXPhotoPreviewCollectionViewLayout, KXPhotoViewItem and
// PhotoCleanerBlurView.

// MARK: - Layouts

/// Port of KXPhotoCollectionViewLayout (80×80 items, 10 pt padding, 20 pt headers) and
/// KXPhotoPreviewCollectionViewLayout (5 pt padding, no header).
final class PCPhotoCollectionViewLayout: NSCollectionViewFlowLayout {
    let headerHeight: CGFloat

    init(padding: CGFloat, headerHeight: CGFloat) {
        self.headerHeight = headerHeight
        super.init()
        itemSize = NSSize(width: 80, height: 80)
        minimumInteritemSpacing = padding
        minimumLineSpacing = padding
        sectionInset = NSEdgeInsets(top: padding, left: padding, bottom: padding, right: padding)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    static func result() -> PCPhotoCollectionViewLayout { PCPhotoCollectionViewLayout(padding: 10, headerHeight: 20) }
    static func preview() -> PCPhotoCollectionViewLayout { PCPhotoCollectionViewLayout(padding: 5, headerHeight: 0) }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> NSCollectionViewLayoutAttributes? {
        let attributes = super.layoutAttributesForItem(at: indexPath)
        attributes?.zIndex = indexPath.item
        return attributes
    }

    override func layoutAttributesForElements(in rect: NSRect) -> [NSCollectionViewLayoutAttributes] {
        let array = super.layoutAttributesForElements(in: rect)
        for attributes in array {
            if let indexPath = attributes.indexPath { attributes.zIndex = indexPath.item }
        }
        return array
    }
}

// MARK: - KXPhotoViewItem

enum PCPhotoViewItemType {
    case `default`, preview
}

/// Port of KXPhotoViewItem: thumbnail with a checkbox in the bottom-right corner.
final class PCPhotoViewItem: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("KXPhotoViewItem")
    static let previewIdentifier = NSUserInterfaceItemIdentifier("KXPhotoPreviewItem")

    var type: PCPhotoViewItemType = .default
    /// Called after the user toggled the checkbox (port of KX_NOTIFICATION_ITEM_UPDATESELECT).
    var onSelectionChanged: ((PCPhotoItem) -> Void)?

    let imgThumbnail = NSImageView(frame: NSRect(x: 0, y: 0, width: 80, height: 80))
    let checkBtnIsSelected = KXCheckboxButton(frame: NSRect(x: 65, y: 0, width: 15, height: 15))
    private lazy var bubbleView: KXBubbleView = {
        let bubble = KXBubbleView.bubbleWithStyle(.text, arrowDirection: .bottomLeft)
        bubble.arrowOffset = 30
        return bubble
    }()

    private var photoItem: PCPhotoItem? { representedObject as? PCPhotoItem }

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 80, height: 80))
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        imgThumbnail.imageScaling = .scaleAxesIndependently
        imgThumbnail.image = NSImage(named: "PreviewPlaceHolder")
        imgThumbnail.autoresizingMask = [.width, .height]
        view.addSubview(imgThumbnail)

        checkBtnIsSelected.imageScaling = .scaleNone
        checkBtnIsSelected.setButtonType(.switch)
        checkBtnIsSelected.bezelStyle = .flexiblePush
        checkBtnIsSelected.title = ""
        checkBtnIsSelected.target = self
        checkBtnIsSelected.action = #selector(valueChange(_:))
        checkBtnIsSelected.autoresizingMask = [.minXMargin, .maxYMargin]
        checkBtnIsSelected.hoverBubbleHandler = { [weak self] value in self?.hoverBubble(value) }
        view.addSubview(checkBtnIsSelected)

        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.lightGray.cgColor
    }

    override var representedObject: Any? {
        didSet {
            guard let item = representedObject as? PCPhotoItem else { return }
            _ = view
            item.requestPreviewImage()
            checkBtnIsSelected.state = item.isSelected ? .on : .off
            checkBtnIsSelected.isEnabled = item.canRemove
            imgThumbnail.image = item.previewImage ?? NSImage(named: "PreviewPlaceHolder")
            item.isSelectedDidChangeBlock = { [weak self] item in
                guard let self, self.photoItem === item else { return }
                self.checkBtnIsSelected.state = item.isSelected ? .on : .off
            }
            item.previewImageDidChangeBlock = { [weak self] item in
                guard let self, self.photoItem === item, let image = item.previewImage else { return }
                self.imgThumbnail.image = image
            }
        }
    }

    @objc private func valueChange(_ sender: NSButton) {
        guard let item = photoItem else { return }
        item.isSelected = sender.state == .on
        onSelectionChanged?(item)
    }

    private func hoverBubble(_ value: Bool) {
        guard let item = photoItem, !item.canRemove else { return }
        guard value, let content = view.window?.contentView else {
            bubbleView.removeFromSuperview()
            return
        }
        bubbleView.setBubbleTitle(item.externalStorage ? PCL("该图片所在磁盘为只读模式，不支持清理") : PCL("该图片为只读模式，不支持清理"))
        var rightArrow = type == .preview
        if type == .default, let indexPath = collectionView?.indexPath(for: self) {
            rightArrow = indexPath.item % 7 > 2
        }
        let height = content.frame.height
        if rightArrow {
            bubbleView.arrowDirection = .bottomRight
            var point = checkBtnIsSelected.convert(NSPoint(x: 37.5, y: -2), to: nil)
            let size = bubbleView.calculateViewSize()
            point = NSPoint(x: point.x - size.width, y: height - point.y - size.height)
            bubbleView.showInView(content, atPosition: point)
        } else {
            bubbleView.arrowDirection = .bottomLeft
            var point = checkBtnIsSelected.convert(NSPoint(x: -22.5, y: -2), to: nil)
            let size = bubbleView.calculateViewSize()
            point = NSPoint(x: point.x, y: height - point.y - size.height)
            bubbleView.showInView(content, atPosition: point)
        }
    }
}

// MARK: - KXPhotoCollectionViewHeader

/// Port of KXPhotoCollectionViewHeader (PhotoCollectionViewHeader.xib): group checkbox and date.
final class PCPhotoCollectionViewHeader: NSView, NSCollectionViewElement {
    static let identifier = NSUserInterfaceItemIdentifier("PhotoCollectionViewHeader")

    let checkBtn = KXCheckboxButton(frame: NSRect(x: 10, y: 0, width: 15, height: 15))
    let textTitle = NSTextField(frame: NSRect(x: 35, y: -1.5, width: 196, height: 18))
    var checkButtonEvent: (() -> Void)?
    private lazy var bubbleView: KXBubbleView = {
        let bubble = KXBubbleView.bubbleWithStyle(.text, arrowDirection: .bottomLeft)
        bubble.setBubbleTitle(PCL("图片为只读模式，不支持清理"))
        bubble.arrowOffset = 30
        return bubble
    }()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        checkBtn.setButtonType(.switch)
        checkBtn.title = ""
        checkBtn.allowsMixedState = true
        checkBtn.imageScaling = .scaleProportionallyUpOrDown
        checkBtn.target = self
        checkBtn.action = #selector(onCheckButtonClick(_:))
        checkBtn.autoresizingMask = [.maxXMargin, .minYMargin]
        checkBtn.hoverBubbleHandler = { [weak self] value in
            guard let self, !self.checkBtn.isEnabled else { return }
            if value, let content = self.window?.contentView {
                var point = self.checkBtn.convert(NSPoint(x: -22.5, y: -2), to: nil)
                let size = self.bubbleView.calculateViewSize()
                point = NSPoint(x: point.x, y: content.frame.height - point.y - size.height)
                self.bubbleView.showInView(content, atPosition: point)
            } else {
                self.bubbleView.removeFromSuperview()
            }
        }
        addSubview(checkBtn)

        textTitle.isBordered = false
        textTitle.isEditable = false
        textTitle.isSelectable = false
        textTitle.drawsBackground = false
        textTitle.font = .systemFont(ofSize: 12)
        textTitle.textColor = NSColor(hex: 0x7E7E7E)
        textTitle.lineBreakMode = .byClipping
        textTitle.autoresizingMask = [.maxXMargin, .minYMargin]
        addSubview(textTitle)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layout() {
        super.layout()
        // Pin to the top like the xib constraints (checkbox 5 pt from the top).
        checkBtn.frame.origin.y = bounds.height - 5 - 15
        textTitle.frame.origin.y = checkBtn.frame.midY - 9
    }

    @objc private func onCheckButtonClick(_ sender: NSButton) {
        checkButtonEvent?()
    }
}

// MARK: - PhotoCleanerBlurView

enum PCBlurView {
    /// Port of +blur:frame:: Gaussian blur (radius 30) of a snapshot of `view`.
    @MainActor
    static func blur(_ view: NSView, size: NSSize) -> NSImage? {
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let cgImage = rep.cgImage else { return nil }
        let input = CIImage(cgImage: cgImage)
        guard let filter = CIFilter(name: "CIGaussianBlur") else { return nil }
        filter.setValue(input, forKey: kCIInputImageKey)
        filter.setValue(30, forKey: kCIInputRadiusKey)
        guard let output = filter.outputImage,
              let blurred = CIContext().createCGImage(output, from: input.extent) else { return nil }
        return NSImage(cgImage: blurred, size: size)
    }
}

/// Port of -getDeletePictureSizeDescription: ("共 %.2f MB").
func PCDeletePictureSizeDescription(_ size: Int64) -> String {
    let fileSize = size / 1000
    if fileSize > 1000 * 1000 * 1000 {
        return String(format: PCL("KXSimilarPhotoResultViewContoller_getDeletePictureSizeDescription_1553065843_1"), Double(fileSize) / (1000 * 1000 * 1000))
    } else if fileSize > 1000 * 1000 {
        return String(format: PCL("KXSimilarPhotoResultViewContoller_getDeletePictureSizeDescription_1553065843_2"), Double(fileSize) / (1000 * 1000))
    }
    return String(format: PCL("KXSimilarPhotoResultViewContoller_getDeletePictureSizeDescription_1553065843_3"), Double(fileSize) / 1000)
}

// MARK: - KXSimilarPhotoResultViewContoller

final class PCSimilarPhotoResultViewController: PCBaseViewController, NSCollectionViewDataSource, NSCollectionViewDelegateFlowLayout {
    private(set) var similarPhotoGroups: [PCSimilarPhotoGroup] = []

    private var textTotalNumDescription: NSTextField!
    private var textDesciption: NSTextField!
    private var collectionView: NSCollectionView!
    private var operateButton: NSButton!
    private var cancelButton: KXBorderButton!
    private var containerScrollView: MMScrollView!
    private var intelligentSelectBtn: COSwitch!
    private var similatorPhotosPreviewView: PCSimilarPhotosPreviewView?
    private var isIntelligentSelect = true

    override func viewDidLoad() {
        super.viewDidLoad()
        textDesciption = PCLabel(NSRect(x: 142, y: 387, width: 264, height: 20), "",
                                 font: NSFontHelper.getLightSystemFont(14), color: NSColor(hex: 0x94979B))
        view.addSubview(textDesciption)
        textTotalNumDescription = PCLabel(NSRect(x: 142, y: 410, width: 227, height: 33), "",
                                          font: .systemFont(ofSize: 24), color: NSColor(hex: 0x333333))
        view.addSubview(textTotalNumDescription)

        cancelButton = KXBorderButton(frame: NSRect(x: 356, y: 417, width: 48, height: 20))
        cancelButton.font = NSFontHelper.getLightSystemFont(12)
        cancelButton.target = self
        cancelButton.action = #selector(actionReturn(_:))
        view.addSubview(cancelButton)

        containerScrollView = MMScrollView(frame: NSRect(x: 40, y: 0, width: 700, height: 350))
        containerScrollView.wantsLayer = true
        containerScrollView.borderType = .noBorder
        containerScrollView.autohidesScrollers = true
        containerScrollView.hasHorizontalScroller = false
        containerScrollView.hasVerticalScroller = true
        containerScrollView.usesPredominantAxisScrolling = false
        containerScrollView.autoresizingMask = [.maxXMargin, .minYMargin]
        containerScrollView.contentView.automaticallyAdjustsContentInsets = false
        containerScrollView.contentView.contentInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 10)
        collectionView = NSCollectionView(frame: NSRect(x: 0, y: 0, width: 690, height: 350))
        collectionView.autoresizingMask = [.width]
        collectionView.isSelectable = true
        collectionView.allowsMultipleSelection = true
        collectionView.dataSource = self
        collectionView.delegate = self
        containerScrollView.documentView = collectionView
        view.addSubview(containerScrollView)

        cancelButton.setTitle(PCL("KXSimilarPhotoResultViewContoller_viewDidLoad_cancelButton_1"), withColor: NSColor(hex: 0x94979B))
        operateButton = KXViewHelper.createNormalGreenButton(20, title: PCL("KXSimilarPhotoResultViewContoller_viewDidLoad_1553065843_2"))
        operateButton.frame = NSRect(x: 592, y: 394, width: 148, height: 48)
        operateButton.target = self
        operateButton.action = #selector(actionClean)
        view.addSubview(operateButton)
        operateButton.isEnabled = true

        addIntelligentSelectView()
        isIntelligentSelect = true

        containerScrollView.verticalScroller = MMScroller()
        containerScrollView.backgroundColor = KXAppThemeHelper.getMainBgColor()
        collectionView.collectionViewLayout = PCPhotoCollectionViewLayout.result()
        collectionView.backgroundColors = [KXAppThemeHelper.getMainBgColor()]
        collectionView.register(PCPhotoViewItem.self, forItemWithIdentifier: PCPhotoViewItem.identifier)
        collectionView.register(PCPhotoCollectionViewHeader.self, forSupplementaryViewOfKind: NSCollectionView.elementKindSectionHeader,
                                withIdentifier: PCPhotoCollectionViewHeader.identifier)

        KXToolUI.banner(in: view, top: 35, height: 73, starX: 58)
        KXToolUI.style(operateButton)
        KXToolUI.panel(containerScrollView)

        // Back button 20 pt right of the photo count, both on the count's baseline row.
        textTotalNumDescription.translatesAutoresizingMaskIntoConstraints = false
        cancelButton.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            textTotalNumDescription.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 142),
            textTotalNumDescription.bottomAnchor.constraint(equalTo: view.topAnchor, constant: 72 - Self.raise),
            cancelButton.leadingAnchor.constraint(equalTo: textTotalNumDescription.trailingAnchor, constant: 20),
            cancelButton.centerYAnchor.constraint(equalTo: textTotalNumDescription.centerYAnchor),
            cancelButton.widthAnchor.constraint(equalToConstant: 50),
            cancelButton.heightAnchor.constraint(equalToConstant: 23),
        ])
        setTitleColorForTextField(textTotalNumDescription)
    }

    /// How far the header moves up without the tool window's title row.
    private static let raise = 35 - KXToolPage.top

    /// The header keeps to the top (the button and switch to the right); the photo grid keeps
    /// its width (seven columns) and takes the extra height.
    override func fitToTool() {
        operateButton.autoresizingMask = [.minXMargin, .minYMargin]
        intelligentSelectBtn.autoresizingMask = [.minXMargin, .minYMargin]
        containerScrollView.autoresizingMask = [.minXMargin, .maxXMargin, .height]
        KXToolPage.fit(view, raise: Self.raise)
        containerScrollView.frame = NSRect(x: containerScrollView.frame.minX, y: 20,
                                           width: containerScrollView.frame.width, height: containerScrollView.frame.maxY - 20)
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        containerScrollView.backgroundColor = KXAppThemeHelper.getMainBgColor()
        collectionView.backgroundColors = [KXAppThemeHelper.getMainBgColor()]
    }

    /// "Smart select" switch under the clean button.
    private func addIntelligentSelectView() {
        let button = COSwitch(frame: NSRect(x: operateButton.frame.maxX - 33, y: operateButton.frame.minY - 20 - 17, width: 33, height: 17))
        button.autoresizingMask = [.maxXMargin, .minYMargin]
        view.addSubview(button)
        button.on = true
        button.onValueChanged = { [weak self] _ in self?.intelligentSelect() }
        intelligentSelectBtn = button

        let textField = NSTextField.labelWithStringCompat(PCL("KXSimilarPhotoResultViewContoller_intelligentSelect_text"))
        textField.font = .systemFont(ofSize: 14)
        textField.textColor = NSColor(hex: 0x94979B)
        textField.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(textField)
        NSLayoutConstraint.activate([
            textField.centerYAnchor.constraint(equalTo: button.centerYAnchor),
            textField.trailingAnchor.constraint(equalTo: button.leadingAnchor, constant: -8),
        ])
    }

    /// Toggles the suggested selection: everything except the photo to keep.
    private func intelligentSelect() {
        isIntelligentSelect.toggle()
        for group in similarPhotoGroups {
            for item in group.items {
                item.isSelected = (!item.isPrefer && item.canRemove) ? isIntelligentSelect : false
            }
        }
        updateTextDescription()
        collectionView.reloadData()
    }

    private func showPreview(_ group: PCSimilarPhotoGroup, index: Int) {
        if similatorPhotosPreviewView == nil {
            let preview = PCSimilarPhotosPreviewView(frame: view.bounds)
            preview.drawContentview(withBgimage: PCBlurView.blur(view, size: view.bounds.size))
            preview.onClose = { [weak self] in self?.reloadCollectionView() }
            view.addSubview(preview)
            similatorPhotosPreviewView = preview
        }
        guard let preview = similatorPhotosPreviewView else { return }
        preview.isHidden = false
        changeRootViewStatus(true)
        preview.showSimilatorPhotosGroup(group, firstShow: index)
    }

    private func reloadCollectionView() {
        changeRootViewStatus(!(similatorPhotosPreviewView?.isHidden ?? true))
        collectionView.reloadData()
        descriptionView(nil)
    }

    func updateScanResult(_ result: [PCSimilarPhotoGroup]) {
        similarPhotoGroups = result
        collectionView.reloadData()
        descriptionView(nil)
    }

    private func getUnDeleteSimilarPhotoGroups() -> [PCSimilarPhotoGroup] {
        similarPhotoGroups.filter { !$0.isDeleted }
    }

    private func changeRootViewStatus(_ isHidden: Bool) {
        operateButton.isHidden = isHidden
        collectionView.isHidden = isHidden
        cancelButton.isHidden = isHidden
    }

    // MARK: NSCollectionViewDataSource

    func numberOfSections(in collectionView: NSCollectionView) -> Int { similarPhotoGroups.count }

    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
        guard section < getUnDeleteSimilarPhotoGroups().count else { return 0 }
        return similarPhotoGroups[section].items.filter { !$0.isDeleted }.count
    }

    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        let item = collectionView.makeItem(withIdentifier: PCPhotoViewItem.identifier, for: indexPath)
        guard let viewItem = item as? PCPhotoViewItem, indexPath.section < similarPhotoGroups.count else { return item }
        let group = similarPhotoGroups[indexPath.section]
        guard indexPath.item < group.items.count else { return item }
        viewItem.type = .default
        viewItem.onSelectionChanged = { [weak self] photo in self?.descriptionView(photo.path) }
        viewItem.representedObject = group.items[indexPath.item]
        return viewItem
    }

    func collectionView(_ collectionView: NSCollectionView, shouldSelectItemsAt indexPaths: Set<IndexPath>) -> Set<IndexPath> {
        indexPaths
    }

    func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) {
        guard let indexPath = indexPaths.first else { return }
        collectionView.deselectItems(at: indexPaths)
        let groups = getUnDeleteSimilarPhotoGroups()
        guard indexPath.section < groups.count else { return }
        showPreview(groups[indexPath.section], index: indexPath.item)
    }

    func collectionView(_ collectionView: NSCollectionView, viewForSupplementaryElementOfKind kind: NSCollectionView.SupplementaryElementKind,
                        at indexPath: IndexPath) -> NSView {
        let view = collectionView.makeSupplementaryView(ofKind: kind, withIdentifier: PCPhotoCollectionViewHeader.identifier, for: indexPath)
        guard kind == NSCollectionView.elementKindSectionHeader, let header = view as? PCPhotoCollectionViewHeader,
              indexPath.section < similarPhotoGroups.count else { return view }
        let group = similarPhotoGroups[indexPath.section]
        // Header checkbox mirrors the group: all, none or some photos selected.
        let selectCount = group.items.filter { $0.isSelected }.count
        let canRemove = group.items.contains { $0.canRemove }
        if canRemove {
            if selectCount == group.items.count {
                header.checkBtn.state = .on
            } else if selectCount == 0 {
                header.checkBtn.state = .off
            } else {
                header.checkBtn.state = .mixed
            }
            header.checkBtn.isEnabled = true
        } else {
            header.checkBtn.state = .off
            header.checkBtn.isEnabled = false
        }
        header.textTitle.stringValue = group.groupName ?? ""
        header.checkButtonEvent = { [weak self, weak header] in
            guard let header else { return }
            if header.checkBtn.state == .on {
                for item in group.items where item.canRemove { item.isSelected = true }
            } else {
                for item in group.items { item.isSelected = false }
            }
            self?.updateTextDescription()
        }
        return header
    }

    func collectionView(_ collectionView: NSCollectionView, layout collectionViewLayout: NSCollectionViewLayout,
                        referenceSizeForHeaderInSection section: Int) -> NSSize {
        NSSize(width: 100, height: (collectionViewLayout as? PCPhotoCollectionViewLayout)?.headerHeight ?? 20)
    }

    // MARK: description

    /// Port of -descriptionView: (ignored while the preview is open).
    private func descriptionView(_ path: String?) {
        if let preview = similatorPhotosPreviewView, !preview.isHidden { return }
        updateTextDescription()
        if let path { updateCollectionView(byPath: path) }
    }

    /// Reloads the section holding `path` so its header checkbox follows.
    private func updateCollectionView(byPath path: String) {
        for (i, group) in similarPhotoGroups.enumerated() where group.items.contains(where: { $0.path == path }) {
            collectionView.reloadSections(IndexSet(integer: i))
            return
        }
    }

    /// Count and size of the selected photos.
    private func updateTextDescription() {
        var selectPhotoTotalSize: Int64 = 0
        var selectPhotoTotalNummber = 0
        var totalNummber = 0
        for group in similarPhotoGroups {
            for item in group.items {
                totalNummber += 1
                if item.isSelected {
                    selectPhotoTotalSize += item.imageSize
                    selectPhotoTotalNummber += 1
                }
            }
        }
        let sizeString = PCDeletePictureSizeDescription(selectPhotoTotalSize)
        textTotalNumDescription.stringValue = String(format: PCL("KXSimilarPhotoResultViewContoller_updateDescription_textTotalNumDescription_1"), totalNummber)
        let description = String(format: PCL("KXSimilarPhotoResultViewContoller_updateDescription_textDesciptionString _2"), selectPhotoTotalNummber, sizeString)
        let attrStr = NSMutableAttributedString(string: description)
        let ns = description as NSString
        let blue = NSColor(hex: 0x087FF0)
        let numberRange = ns.range(of: "\(selectPhotoTotalNummber)")
        if numberRange.location != NSNotFound { attrStr.addAttribute(.foregroundColor, value: blue, range: numberRange) }
        let sizeRange = ns.range(of: sizeString)
        if sizeRange.location != NSNotFound { attrStr.addAttribute(.foregroundColor, value: blue, range: sizeRange) }
        attrStr.addAttribute(.font, value: textDesciption.font ?? NSFontHelper.getLightSystemFont(14),
                             range: NSRange(location: 0, length: ns.length))
        textDesciption.attributedStringValue = attrStr
        operateButton.isEnabled = selectPhotoTotalNummber != 0
    }

    // MARK: actions

    @objc private func actionReturn(_ sender: Any?) {
        photoTool?.showAddView()
        cancelAllOptionAndData()
    }

    func cancelAllOptionAndData() {
        similatorPhotosPreviewView?.removeFromSuperview()
        similatorPhotosPreviewView = nil
        PCPhotoItem.cancelAllPreviewLoadingOperationQueue()
    }

    @objc private func actionClean() {
        let groups = similarPhotoGroups
        photoTool?.showCleanView(groups)
        cancelAllOptionAndData()
        similarPhotoGroups = []
    }
}

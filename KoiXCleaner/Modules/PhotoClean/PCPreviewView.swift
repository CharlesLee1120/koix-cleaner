// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import ImageIO

/// Port of SimilatorPhotosPreviewView: large preview of one group over a blurred copy of
/// the result page, with the group's thumbnails on the right. Selections are made on
/// copies and written back on "OK".
final class PCSimilarPhotosPreviewView: NSView, NSCollectionViewDataSource, NSCollectionViewDelegateFlowLayout {
    /// Called after the preview closed and the selections were written back (KX_NOTIFICATION_RELOAD).
    var onClose: (() -> Void)?

    private var collectionView: NSCollectionView!
    private var localSimilarPhotoGroup = PCSimilarPhotoGroup()
    private var similarPhotoGroupsCopy: PCSimilarPhotoGroup?
    private var localSimilarPhotoGroupCopy = PCSimilarPhotoGroup()
    private var contentView: NSView!
    private var preView: NSImageView!
    private var descriptionTextField: NSTextField!
    private var dateTextField: NSTextField!
    private var pathBarView: KXPathBarView!
    private var magnifyingGlassButton: NSButton!
    private var confirmButton: NSButton!
    private var indicator: NSProgressIndicator!
    private var imageNotExistDescriptionTextField: NSTextField!
    private var selectIndex = 0

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    override func layout() {
        super.layout()
        updateColors()
    }

    private func updateColors() {
        wantsLayer = true
        layer?.backgroundColor = KXAppThemeHelper.getMainBgColor().cgColor
        contentView?.layer?.backgroundColor = KXAppThemeHelper.getMainBgColor().cgColor
        collectionView?.backgroundColors = [KXAppThemeHelper.getMainBgColor()]
    }

    func drawContentview(withBgimage image: NSImage?) {
        let imageView = NSImageView(frame: bounds)
        imageView.image = image
        imageView.imageScaling = .scaleAxesIndependently
        addSubview(imageView)

        // Centred (87, 54 in the 780 × 482 tool window).
        contentView = NSView(frame: NSRect(x: ((bounds.width - 600) / 2).rounded(.down) - 3,
                                           y: ((bounds.height - 371) / 2).rounded(.down) - 1, width: 600, height: 371))
        addSubview(contentView)
        let borderLayer = CALayer()
        borderLayer.borderColor = NSColor(hex: 0x000000, alpha: 0.05).cgColor
        borderLayer.borderWidth = 1
        borderLayer.cornerRadius = 2
        borderLayer.backgroundColor = KXAppThemeHelper.getMainBgColor().cgColor
        contentView.layer = borderLayer
        contentView.wantsLayer = true

        addCollectionView()
        addPreview()
        addIndicatorView()
        addDescriptionTextField()
        addDateTextField()
        addConfirmButton()
        addPathTextField()
        addRevertFinder()
        addImageNotExistDescriptionTextField()
        updateColors()
    }

    func showSimilatorPhotosGroup(_ group: PCSimilarPhotoGroup, firstShow index: Int) {
        similarPhotoGroupsCopy = group
        localSimilarPhotoGroup = PCSimilarPhotoGroup()
        localSimilarPhotoGroup.groupName = group.groupName
        localSimilarPhotoGroup.items = group.items.map { $0.mutableCopy() }
        localSimilarPhotoGroupCopy = PCSimilarPhotoGroup()
        localSimilarPhotoGroupCopy.groupName = group.groupName
        localSimilarPhotoGroupCopy.items = group.items.map { $0.mutableCopy() }

        descriptionView()
        dateTextField.stringValue = localSimilarPhotoGroup.groupName ?? ""
        let items = undeletedItems(localSimilarPhotoGroup)
        guard index < items.count else { return }
        selectIndex = index
        showBigPreview(items[index])
        collectionView.reloadData()
        collectionView.selectItems(at: [IndexPath(item: 0, section: index)], scrollPosition: .centeredVertically)
    }

    private func showBigPreview(_ item: PCPhotoItem) {
        if FileManager.default.fileExists(atPath: item.path) {
            indicator.isHidden = false
            indicator.startAnimation(nil)
            let path = item.path
            DispatchQueue.global().async { [weak self] in
                let image = Self.changeImage(path)
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.indicator.stopAnimation(nil)
                    self.indicator.isHidden = true
                    self.preView.image = image
                }
            }
            imageNotExistDescriptionTextField.isHidden = true
            magnifyingGlassButton.isHidden = false
            pathBarView.isHidden = false
        } else {
            preView.image = NSImage(named: "deletedTag")
            imageNotExistDescriptionTextField.isHidden = false
            magnifyingGlassButton.isHidden = true
            pathBarView.isHidden = true
        }
        pathBarView.path = item.path
    }

    private func addPreview() {
        preView = NSImageView(frame: NSRect(x: 20, y: 65, width: 450, height: 286))
        contentView.addSubview(preView)
    }

    private func addIndicatorView() {
        let width = preView.frame.width, height = preView.frame.height
        indicator = NSProgressIndicator(frame: NSRect(x: (width - 30) / 2, y: (height - 30) / 2, width: 30, height: 30))
        addSubview(indicator)
        indicator.isIndeterminate = true
        indicator.isBezeled = true
        indicator.controlSize = .regular
        indicator.style = .spinning
        indicator.isDisplayedWhenStopped = true
        indicator.usesThreadedAnimation = true
        indicator.isHidden = true
    }

    private func addDescriptionTextField() {
        descriptionTextField = KXViewHelper.createNormalLabel(12, fontColor: NSColor(hex: 0x7E7E7E))
        descriptionTextField.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(descriptionTextField)
        NSLayoutConstraint.activate([
            descriptionTextField.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            descriptionTextField.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -34),
        ])
    }

    private func addPathTextField() {
        pathBarView = KXPathBarView(frame: .zero)
        pathBarView.rightAlignment = false
        pathBarView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(pathBarView)
        pathBarView.wantsLayer = true
        NSLayoutConstraint.activate([
            pathBarView.leadingAnchor.constraint(equalTo: descriptionTextField.trailingAnchor, constant: 20),
            pathBarView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -170),
            pathBarView.bottomAnchor.constraint(equalTo: descriptionTextField.bottomAnchor),
            pathBarView.heightAnchor.constraint(equalTo: descriptionTextField.heightAnchor),
        ])
    }

    private func addRevertFinder() {
        let button = NSButton(frame: NSRect(x: 190, y: 36, width: 16, height: 16))
        button.imageScaling = .scaleProportionallyUpOrDown
        button.bezelStyle = .regularSquare
        button.setButtonType(.momentaryChange)
        button.imagePosition = .imageOverlaps
        button.state = .off
        button.isBordered = false
        button.image = NSImage(named: "pc_reveal_finder")
        button.action = #selector(revertFinderClick)
        button.target = self
        button.title = ""
        button.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(button)
        magnifyingGlassButton = button
        NSLayoutConstraint.activate([
            button.leadingAnchor.constraint(equalTo: pathBarView.trailingAnchor, constant: 10),
            button.centerYAnchor.constraint(equalTo: pathBarView.centerYAnchor),
            button.widthAnchor.constraint(equalToConstant: 20),
            button.heightAnchor.constraint(equalToConstant: 20),
        ])
    }

    private func addImageNotExistDescriptionTextField() {
        imageNotExistDescriptionTextField = KXViewHelper.createNormalLabel(12, fontColor: NSColor(hex: 0x7E7E7E))
        imageNotExistDescriptionTextField.alignment = .center
        imageNotExistDescriptionTextField.frame = NSRect(x: 145, y: 155, width: 200, height: 17)
        contentView.addSubview(imageNotExistDescriptionTextField)
        imageNotExistDescriptionTextField.stringValue = PCL("SimilatorPhotosPreviewView_addImageNotExistDescriptionTextField_imageNotExistDescriptionTextField_1")
    }

    private func addDateTextField() {
        dateTextField = KXViewHelper.createNormalLabel(12, fontColor: NSColor(hex: 0x7E7E7E))
        dateTextField.frame = NSRect(x: 20, y: 13, width: 200, height: 20)
        contentView.addSubview(dateTextField)
    }

    private func addConfirmButton() {
        confirmButton = KXViewHelper.createSmallGreenButton(14, title: PCL("SimilatorPhotosPreviewView_addConfirmButton_1553065843_1"))
        confirmButton.frame = NSRect(x: 520, y: 10, width: 60, height: 24)
        contentView.addSubview(confirmButton)
        confirmButton.target = self
        confirmButton.action = #selector(confirmButtonClicked)
    }

    /// "%lu photos, %d selected" with the selected count highlighted.
    private func descriptionView() {
        let selected = localSimilarPhotoGroup.selectedItemCount
        let description = String(format: PCL("SimilatorPhotosPreviewView_descriptionView_description _1"),
                                 localSimilarPhotoGroup.items.count, selected)
        let ns = description as NSString
        let attrStr = NSMutableAttributedString(string: description)
        let range = ns.range(of: "\(selected)", options: .backwards)
        if range.location != NSNotFound {
            attrStr.addAttribute(.foregroundColor, value: NSColor(hex: 0xFFAA09), range: range)
        }
        attrStr.addAttribute(.font, value: NSFontHelper.getLightSystemFont(12), range: NSRange(location: 0, length: ns.length))
        descriptionTextField.attributedStringValue = attrStr
    }

    private func addCollectionView() {
        let scrollView = NSScrollView(frame: NSRect(x: 480, y: 65, width: 110, height: 286))
        scrollView.verticalScroller = MMScroller()
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.hasHorizontalScroller = true
        scrollView.autoresizesSubviews = true
        scrollView.autoresizingMask = [.width, .height]
        scrollView.drawsBackground = false

        collectionView = NSCollectionView(frame: NSRect(x: 0, y: 0, width: 100, height: 286))
        collectionView.backgroundColors = [KXAppThemeHelper.getMainBgColor()]
        collectionView.collectionViewLayout = PCPhotoCollectionViewLayout.preview()
        collectionView.register(PCPhotoViewItem.self, forItemWithIdentifier: PCPhotoViewItem.previewIdentifier)
        collectionView.autoresizingMask = scrollView.autoresizingMask
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.allowsMultipleSelection = true
        collectionView.isSelectable = true
        scrollView.documentView = collectionView
        contentView.addSubview(scrollView)
    }

    @objc private func confirmButtonClicked() {
        isHidden = true
        reloadSuperViewController(localSimilarPhotoGroup)
    }

    @objc private func revertFinderClick() {
        let items = undeletedItems(localSimilarPhotoGroup)
        guard selectIndex < items.count else { return }
        let path = items[selectIndex].path
        if !path.isEmpty {
            NSWorkspace.shared.selectFile(path, inFileViewerRootedAtPath: (path as NSString).deletingLastPathComponent)
        }
    }

    /// Writes the preview's selections back to the result page's items.
    private func reloadSuperViewController(_ group: PCSimilarPhotoGroup) {
        guard let original = similarPhotoGroupsCopy else { return }
        for (index, copyItem) in original.items.enumerated() where index < group.items.count {
            copyItem.isSelected = group.items[index].isSelected
        }
        onClose?()
    }

    private func undeletedItems(_ group: PCSimilarPhotoGroup) -> [PCPhotoItem] {
        group.items.filter { !$0.isDeleted }
    }

    // MARK: collection view (one item per section)

    func numberOfSections(in collectionView: NSCollectionView) -> Int { localSimilarPhotoGroup.items.count }

    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int { 1 }

    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        let item = collectionView.makeItem(withIdentifier: PCPhotoViewItem.previewIdentifier, for: indexPath)
        let items = undeletedItems(localSimilarPhotoGroup)
        guard let viewItem = item as? PCPhotoViewItem, indexPath.section < items.count else { return item }
        _ = viewItem.view
        viewItem.view.wantsLayer = true
        if selectIndex == indexPath.section {
            viewItem.view.layer?.borderWidth = 2
            viewItem.view.layer?.borderColor = NSColor(hex: 0x338EF4).cgColor
        } else {
            viewItem.view.layer?.borderWidth = 0
        }
        viewItem.type = .preview
        viewItem.onSelectionChanged = { [weak self] _ in self?.descriptionView() }
        viewItem.representedObject = items[indexPath.section]
        return viewItem
    }

    func collectionView(_ collectionView: NSCollectionView, shouldSelectItemsAt indexPaths: Set<IndexPath>) -> Set<IndexPath> {
        indexPaths
    }

    func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) {
        guard let section = indexPaths.first?.section else { return }
        let items = undeletedItems(localSimilarPhotoGroup)
        guard section < items.count else { return }
        showBigPreview(items[section])
        selectIndex = section
        collectionView.reloadData()
    }

    func collectionView(_ collectionView: NSCollectionView, layout collectionViewLayout: NSCollectionViewLayout,
                        referenceSizeForHeaderInSection section: Int) -> NSSize {
        NSSize(width: 100, height: 0)
    }

    /// Port of -changeImage:: up to 900 px thumbnail sized to fill the 450×286 preview.
    nonisolated private static func changeImage(_ path: String) -> NSImage? {
        let url = URL(fileURLWithPath: path)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 900,
        ]
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
            let w = CGFloat(thumbnail.width), h = CGFloat(thumbnail.height)
            let size: NSSize
            if w > h * (450 / 286.0) {
                size = NSSize(width: (w / h) * 286 * 2, height: 286 * 2)
            } else {
                size = NSSize(width: 450 * 2, height: (h / w) * 450 * 2)
            }
            return NSImage(cgImage: thumbnail, size: size)
        }
        return NSImage(named: "deletedTag")
    }
}

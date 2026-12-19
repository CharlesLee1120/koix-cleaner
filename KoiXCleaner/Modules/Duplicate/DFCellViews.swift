// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of CheckBoxUpdateDelegate.
@MainActor
protocol DFCheckBoxUpdateDelegate: AnyObject {
    func updateDupBatchSelectedState(_ item: DFDuplicateBatch, button sender: NSButton)
    func updateDupFileSelectedState(_ item: DFDuplicateFile, button sender: NSButton)
}

/// Port of ExpandItemDelegate.
@MainActor
protocol DFExpandItemDelegate: AnyObject {
    func expandOrCollapseItem(_ item: DFDuplicateBatch)
}

/// Port of ExpandOutlineView: no disclosure triangle.
final class DFExpandOutlineView: NSOutlineView {
    override func frameOfOutlineCell(atRow row: Int) -> NSRect { .zero }
}

/// Port of DuplicateRowView: plain background and flat selection colour.
final class DFRowView: NSTableRowView {
    private let selectedColor = KXAppThemeHelper.getTableViewRowSelectedColor()

    override func drawBackground(in dirtyRect: NSRect) {
        KXAppThemeHelper.getMainBgColor().setFill()
        bounds.fill()
    }

    override func drawSelection(in dirtyRect: NSRect) {
        selectedColor.setFill()
        bounds.fill()
    }
}

/// Row hover → row selection highlight, shared by both cell types.
class DFHoverCellView: NSTableCellView {
    private var hoverArea: NSTrackingArea?
    var highlightsRowOnHover: Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if hoverArea == nil {
            hoverArea = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeAlways, .mouseEnteredAndExited],
                                       owner: self, userInfo: nil)
        }
        if let hoverArea, !trackingAreas.contains(hoverArea) { addTrackingArea(hoverArea) }
    }

    override func mouseEntered(with event: NSEvent) { updateRowViewSelect(true) }
    override func mouseExited(with event: NSEvent) { updateRowViewSelect(false) }

    private func updateRowViewSelect(_ selected: Bool) {
        guard highlightsRowOnHover, let rowView = superview as? NSTableRowView else { return }
        rowView.isSelected = selected
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        get { super.backgroundStyle }
        set { super.backgroundStyle = .normal }
    }

    /// Shows `bubble` above `checkBox` like the original read-only hint.
    func showBubble(_ bubble: KXBubbleView, from checkBox: NSView) {
        guard let contentView = window?.contentView else { return }
        var point = checkBox.convert(NSPoint(x: -23, y: -2), to: nil)
        let size = bubble.calculateViewSize()
        point = NSPoint(x: point.x, y: contentView.frame.height - point.y - size.height)
        bubble.showInView(contentView, atPosition: point)
    }
}

/// Port of DuplicateRootCellView (group row, 44 pt).
final class DFRootCellView: DFHoverCellView {
    static let identifier = NSUserInterfaceItemIdentifier("duplicateRootCellView")

    let fileNameLabel = KXViewHelper.createNormalLabel(14, fontColor: KXAppThemeHelper.getTitleColor())
    let totalItemLabel = KXViewHelper.createNormalLabel(12, fontColor: NSColor(hex: 0x94979B))
    let expandButton = NSButton()
    var item: DFDuplicateBatch?
    weak var expandItemDelegate: DFExpandItemDelegate?
    weak var checkBoxUpdateDelegate: DFCheckBoxUpdateDelegate?

    private let iconImageView = NSImageView()
    private let checkBox = KXCheckboxButton()
    private var isPreview = false
    private var normalConstraints: [NSLayoutConstraint] = []
    private var previewConstraints: [NSLayoutConstraint] = []

    private lazy var bubbleView: KXBubbleView = {
        let bubble = KXBubbleView.bubbleWithStyle(.text, arrowDirection: .bottomLeft)
        bubble.setBubbleTitle(KXL("文件为只读模式，不支持清理", "Duplicate"))
        bubble.arrowOffset = 30
        return bubble
    }()

    override var highlightsRowOnHover: Bool { !isPreview }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        identifier = Self.identifier
        initView()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func initView() {
        iconImageView.imageScaling = .scaleProportionallyUpOrDown
        fileNameLabel.lineBreakMode = .byTruncatingMiddle
        totalItemLabel.font = NSFontHelper.getLightSystemFont(12)

        expandButton.image = NSImage(named: "triangleButtonSelected")
        expandButton.alternateImage = NSImage(named: "icon_arrow_down")
        expandButton.target = self
        expandButton.action = #selector(expandItem)
        expandButton.imageScaling = .scaleProportionallyUpOrDown
        expandButton.bezelStyle = .rounded
        expandButton.setButtonType(.toggle)
        expandButton.isBordered = false
        expandButton.title = ""

        checkBox.allowsMixedState = true
        checkBox.changeToMixStateNotOnStateWhenClick = true
        checkBox.imageScaling = .scaleProportionallyUpOrDown
        checkBox.title = ""
        checkBox.setButtonType(.switch)
        checkBox.target = self
        checkBox.action = #selector(updateSelectedInfo(_:))
        checkBox.hoverBubbleHandler = { [weak self] hovered in
            guard let self, self.item?.canRemove != true else { return }
            if hovered {
                self.showBubble(self.bubbleView, from: self.checkBox)
            } else {
                self.bubbleView.removeFromSuperview()
            }
        }

        for view in [iconImageView, fileNameLabel, totalItemLabel, expandButton, checkBox] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            expandButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            expandButton.rightAnchor.constraint(equalTo: rightAnchor, constant: -42),
            expandButton.widthAnchor.constraint(equalToConstant: 15),
            iconImageView.widthAnchor.constraint(equalToConstant: 23),
            iconImageView.heightAnchor.constraint(equalToConstant: 23),
            iconImageView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconImageView.leftAnchor.constraint(equalTo: checkBox.rightAnchor, constant: 13),
            checkBox.leftAnchor.constraint(equalTo: leftAnchor, constant: 38),
            checkBox.widthAnchor.constraint(equalToConstant: 14),
            checkBox.heightAnchor.constraint(equalToConstant: 14),
            checkBox.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        normalConstraints = [
            fileNameLabel.leftAnchor.constraint(equalTo: iconImageView.rightAnchor, constant: 10),
            fileNameLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            fileNameLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 300),
            totalItemLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            totalItemLabel.leftAnchor.constraint(equalTo: fileNameLabel.rightAnchor, constant: 12),
        ]
        previewConstraints = [
            fileNameLabel.leftAnchor.constraint(equalTo: iconImageView.rightAnchor, constant: 11),
            fileNameLabel.topAnchor.constraint(equalTo: topAnchor, constant: 5),
            fileNameLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 220),
            totalItemLabel.topAnchor.constraint(equalTo: fileNameLabel.bottomAnchor, constant: 2),
            totalItemLabel.leftAnchor.constraint(equalTo: fileNameLabel.leftAnchor),
        ]
        NSLayoutConstraint.activate(normalConstraints)
    }

    /// The checkbox goes off → mixed and mixed/on → off on click.
    @objc private func updateSelectedInfo(_ sender: NSButton) {
        if let item { checkBoxUpdateDelegate?.updateDupBatchSelectedState(item, button: sender) }
        checkBox.needsDisplay = true
    }

    @objc private func expandItem() {
        if let item { expandItemDelegate?.expandOrCollapseItem(item) }
    }

    func updateViewsWithItem(_ item: DFDuplicateBatch, withPreview preview: Bool) {
        isPreview = preview
        fileNameLabel.stringValue = item.fileName
        if preview {
            NSLayoutConstraint.deactivate(normalConstraints)
            NSLayoutConstraint.activate(previewConstraints)
            expandButton.isHidden = true
        } else {
            NSLayoutConstraint.deactivate(previewConstraints)
            NSLayoutConstraint.activate(normalConstraints)
            expandButton.isHidden = false
        }
        if let first = item.subItems.first {
            iconImageView.image = NSWorkspace.shared.icon(forFile: first.filePath)
        }

        let normalAttributes: [NSAttributedString.Key: Any] = [.foregroundColor: NSColor(hex: 0x94979B),
                                                               .font: NSFontHelper.getLightSystemFont(12)]
        let colorAttributes: [NSAttributedString.Key: Any] = [.foregroundColor: NSColor(hex: 0x087ff0),
                                                              .font: NSFontHelper.getLightSystemFont(12)]
        let selectedNum = item.subItems.filter { $0.selected }.count
        let countStr = "\(item.subItems.count)"
        if selectedNum == 0 {
            let sizeStr = DFSizeHelper.getFileSizeStringBySize(Double(item.fileSize) * Double(item.subItems.count))
            let totalString = KXLF("DuplicateRootCellView_updateViewsWithItem_totalString_1", "Duplicate", countStr, sizeStr)
            totalItemLabel.attributedStringValue = NSAttributedString(string: totalString, attributes: normalAttributes)
        } else {
            let selectSizeStr = DFSizeHelper.getFileSizeStringBySize(Double(selectedNum) * Double(item.fileSize))
            let totalString = KXLF("DuplicateRootCellView_updateViewsWithItem_prefixString_2", "Duplicate", countStr, selectSizeStr)
            let attributed = NSMutableAttributedString(string: totalString, attributes: normalAttributes)
            attributed.addAttributes(colorAttributes, range: (totalString as NSString).range(of: selectSizeStr))
            totalItemLabel.attributedStringValue = attributed
        }
        checkBox.state = item.selectState
        checkBox.isEnabled = item.canRemove
    }
}

/// Port of DuplicateSubItemCellView (one copy, 30 pt in the outline / 34 pt in the preview list).
final class DFSubItemCellView: DFHoverCellView {
    static let outlineIdentifier = NSUserInterfaceItemIdentifier("duplicateSubItemCellView")
    static let tableIdentifier = NSUserInterfaceItemIdentifier("duplicateItemTableCellView")

    let checkBox = KXCheckboxButton()
    let sizeText = KXViewHelper.createNormalLabel(12, fontColor: KXAppThemeHelper.getTitleColor(), fonttype: .light)
    let modifyTimeText = KXViewHelper.createNormalLabel(12, fontColor: NSColor(hex: 0x94979B))
    let openFolderBtn = NSButton()
    var item: DFDuplicateFile?
    weak var checkBoxUpdateDelegate: DFCheckBoxUpdateDelegate?

    private let iconImageView = NSImageView()
    private let pathBarView = KXPathBarView(frame: .zero)
    private var isPreview = false
    private var checkBoxLeft: NSLayoutConstraint!
    private var normalConstraints: [NSLayoutConstraint] = []
    private var previewConstraints: [NSLayoutConstraint] = []

    private lazy var bubbleView: KXBubbleView = {
        let bubble = KXBubbleView.bubbleWithStyle(.text, arrowDirection: .bottomLeft)
        bubble.arrowOffset = 30
        return bubble
    }()

    override var highlightsRowOnHover: Bool { !isPreview }

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        initViews()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func initViews() {
        checkBox.allowsMixedState = false
        checkBox.imageScaling = .scaleProportionallyUpOrDown
        checkBox.title = ""
        checkBox.setButtonType(.switch)
        checkBox.target = self
        checkBox.action = #selector(updateSelectedInfo(_:))
        checkBox.hoverBubbleHandler = { [weak self] hovered in
            guard let self, let item = self.item, !item.canRemove else { return }
            if hovered {
                self.bubbleView.setBubbleTitle(item.externalStorage
                    ? KXL("该文件所在磁盘为只读模式，不支持清理", "Duplicate")
                    : KXL("该文件为只读模式，不支持清理", "Duplicate"))
                self.showBubble(self.bubbleView, from: self.checkBox)
            } else {
                self.bubbleView.removeFromSuperview()
            }
        }

        iconImageView.imageScaling = .scaleProportionallyUpOrDown
        pathBarView.rightAlignment = false
        pathBarView.wantsLayer = true

        openFolderBtn.image = NSImage(named: "icon_search")
        openFolderBtn.target = self
        openFolderBtn.action = #selector(openFolder)
        openFolderBtn.bezelStyle = .rounded
        openFolderBtn.isBordered = false
        openFolderBtn.title = ""
        openFolderBtn.imageScaling = .scaleProportionallyUpOrDown

        for view in [checkBox, iconImageView, pathBarView, sizeText, openFolderBtn, modifyTimeText] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        checkBoxLeft = checkBox.leftAnchor.constraint(equalTo: leftAnchor, constant: 94)
        NSLayoutConstraint.activate([
            checkBoxLeft,
            checkBox.widthAnchor.constraint(equalToConstant: 14),
            checkBox.heightAnchor.constraint(equalToConstant: 14),
            checkBox.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconImageView.leftAnchor.constraint(equalTo: checkBox.rightAnchor, constant: 13),
            iconImageView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconImageView.widthAnchor.constraint(equalToConstant: 15),
            iconImageView.heightAnchor.constraint(equalToConstant: 15),
            sizeText.rightAnchor.constraint(equalTo: rightAnchor, constant: -40),
            sizeText.centerYAnchor.constraint(equalTo: centerYAnchor),
            openFolderBtn.widthAnchor.constraint(equalToConstant: 18),
            openFolderBtn.heightAnchor.constraint(equalToConstant: 18),
            openFolderBtn.centerYAnchor.constraint(equalTo: centerYAnchor),
            pathBarView.centerYAnchor.constraint(equalTo: centerYAnchor),
            pathBarView.heightAnchor.constraint(equalToConstant: 20),
        ])
        normalConstraints = [
            pathBarView.leftAnchor.constraint(equalTo: iconImageView.rightAnchor, constant: 10),
            pathBarView.widthAnchor.constraint(equalToConstant: 380),
            openFolderBtn.rightAnchor.constraint(equalTo: sizeText.leftAnchor, constant: -35),
            modifyTimeText.leftAnchor.constraint(equalTo: pathBarView.rightAnchor, constant: 10),
            modifyTimeText.centerYAnchor.constraint(equalTo: pathBarView.centerYAnchor),
        ]
        previewConstraints = [
            pathBarView.leftAnchor.constraint(equalTo: checkBox.rightAnchor, constant: 10),
            pathBarView.rightAnchor.constraint(equalTo: openFolderBtn.leftAnchor, constant: -10),
            modifyTimeText.rightAnchor.constraint(equalTo: rightAnchor, constant: -10),
            modifyTimeText.widthAnchor.constraint(equalToConstant: 75),
            modifyTimeText.centerYAnchor.constraint(equalTo: centerYAnchor),
            openFolderBtn.rightAnchor.constraint(equalTo: modifyTimeText.leftAnchor, constant: -10),
        ]
        NSLayoutConstraint.activate(normalConstraints)
    }

    @objc private func openFolder() {
        guard let path = item?.filePath else { return }
        NSWorkspace.shared.selectFile(path, inFileViewerRootedAtPath: (path as NSString).deletingLastPathComponent)
    }

    @objc private func updateSelectedInfo(_ sender: NSButton) {
        if let item { checkBoxUpdateDelegate?.updateDupFileSelectedState(item, button: sender) }
        checkBox.needsDisplay = true
    }

    func updateViewsWithItem(_ item: DFDuplicateFile, withPreview preview: Bool) {
        isPreview = preview
        pathBarView.path = item.filePath
        modifyTimeText.stringValue = Self.dateString(item.modifyTime)
        let sizeString = DFSizeHelper.getFileSizeStringBySize(Double(item.fileSize))
        if preview {
            sizeText.stringValue = ""
            pathBarView.rightAlignment = false
            sizeText.isHidden = true
            iconImageView.isHidden = true
            modifyTimeText.isHidden = false
            NSLayoutConstraint.deactivate(normalConstraints)
            NSLayoutConstraint.activate(previewConstraints)
            checkBoxLeft.constant = 3
        } else {
            sizeText.stringValue = sizeString
            modifyTimeText.isHidden = true
            sizeText.isHidden = false
            iconImageView.isHidden = false
            pathBarView.rightAlignment = false
            NSLayoutConstraint.deactivate(previewConstraints)
            NSLayoutConstraint.activate(normalConstraints)
            checkBoxLeft.constant = 69
        }
        iconImageView.image = NSWorkspace.shared.icon(forFile: item.filePath)
        checkBox.state = (self.item?.selected ?? item.selected) ? .on : .off
        checkBox.isEnabled = self.item?.canRemove ?? item.canRemove
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy/MM/dd"
        return formatter
    }()

    private static func dateString(_ interval: TimeInterval) -> String {
        dateFormatter.string(from: Date(timeIntervalSince1970: interval))
    }
}

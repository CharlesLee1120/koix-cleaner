// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

// Ports of KXFileMoveBaseCell, KXFileMoveCategoryCell, KXFileMoveSubCategoryCell, KXFileMoveResultCell
// (the prototype cells of KXFileMoveMainVC.xib) and KXFileMoveRowView.

/// Non-editable label like the xib text fields.
@MainActor func FMLabel(_ text: String, font: NSFont, color: NSColor?, alignment: NSTextAlignment = .left,
             lineBreak: NSLineBreakMode = .byClipping) -> NSTextField {
    let label = NSTextField(labelWithString: text)
    label.font = font
    if let color { label.textColor = color }
    label.alignment = alignment
    label.lineBreakMode = lineBreak
    label.cell?.usesSingleLineMode = true
    return label
}

/// Title color label (named color "title_color").
@MainActor func FMTitleLabel(_ text: String, size: CGFloat, alignment: NSTextAlignment = .left,
                  lineBreak: NSLineBreakMode = .byClipping) -> NSTextField {
    let label = FMLabel(text, font: .systemFont(ofSize: size), color: nil, alignment: alignment, lineBreak: lineBreak)
    KXAppThemeHelper.setTitleColorForTextField(label)
    return label
}

/// Port of KXFileMoveBaseCell. Cells are built at the xib prototype size (977×84) and resized by
/// the outline view with the xib autoresizing masks, so the content stays pinned to the top.
class FMFileMoveBaseCell: NSTableCellView {
    static let prototypeSize = NSSize(width: 977, height: 84)

    let container = NSView()
    let checkButton = KXCheckboxButton(frame: .zero)
    let iconView = NSImageView()
    let titleLabel = FMTitleLabel("", size: 12, lineBreak: .byTruncatingTail)
    let sizeLabel = FMTitleLabel("", size: 12, alignment: .right)
    private var hight = false
    private var trackingArea: NSTrackingArea?

    init(identifier: NSUserInterfaceItemIdentifier, containerFrame: NSRect) {
        super.init(frame: NSRect(origin: .zero, size: Self.prototypeSize))
        self.identifier = identifier
        autoresizingMask = [.width, .height]
        container.frame = containerFrame
        container.autoresizingMask = [.maxXMargin, .minYMargin]
        addSubview(container)
        checkButton.setButtonType(.switch)
        checkButton.allowsMixedState = true
        checkButton.title = ""
        checkButton.state = .on
        container.addSubview(checkButton)
        iconView.imageScaling = .scaleProportionallyDown
        container.addSubview(iconView)
        container.addSubview(titleLabel)
        container.addSubview(sizeLabel)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func setCellData(_ item: FMBaseItem) {
        iconView.imageScaling = .scaleAxesIndependently
        titleLabel.stringValue = item.title
        var sizeStr = "很干净"
        sizeLabel.textColor = NSColor(hex: 0x33D39D)
        if item.fileSize != 0 {
            sizeStr = FMFileMoveManager.shareInstance.sizeNumChangeToStr(item.fileSize)
            if !(item is FMResultItem) {
                sizeStr = String(format: FML("Total %@"), sizeStr)
            }
            sizeLabel.textColor = KXAppThemeHelper.getTitleColor()
        }
        sizeLabel.stringValue = sizeStr
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if trackingArea == nil {
            trackingArea = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeAlways, .mouseEnteredAndExited],
                                          owner: self, userInfo: nil)
        }
        if let trackingArea, !trackingAreas.contains(trackingArea) {
            addTrackingArea(trackingArea)
        }
    }

    override func mouseEntered(with event: NSEvent) { updateRowViewSelectState(true) }
    override func mouseExited(with event: NSEvent) { updateRowViewSelectState(false) }

    private func updateRowViewSelectState(_ selected: Bool) {
        guard let rowView = superview as? NSTableRowView else { return }
        rowView.isSelected = selected
        setHightLightStyle(selected)
    }

    func setHightLightStyle(_ hight: Bool) {
        if self.hight == hight { return }
        self.hight = hight
        refreshDisplayState(hight)
    }

    func refreshDisplayState(_ hight: Bool) {}
}

/// Port of KXFileMoveCategoryCell (app row: WeChat / WeCom / QQ).
final class FMFileMoveCategoryCell: FMFileMoveBaseCell {
    static let cellIdentifier = NSUserInterfaceItemIdentifier("filemoveCategoryCellView")
    let descLabel = FMLabel("", font: .systemFont(ofSize: 12), color: NSColor(srgbRed: 0.596, green: 0.604, blue: 0.620, alpha: 1))

    init() {
        super.init(identifier: Self.cellIdentifier, containerFrame: NSRect(x: 23, y: 35, width: 870, height: 42))
        checkButton.frame = NSRect(x: 2, y: 22, width: 14, height: 14)
        iconView.frame = NSRect(x: 22, y: 18, width: 20, height: 20)
        titleLabel.frame = NSRect(x: 48, y: 16, width: 64, height: 20)
        descLabel.frame = NSRect(x: 118, y: 19, width: 321, height: 18)
        container.addSubview(descLabel)
        sizeLabel.frame = NSRect(x: 767, y: 20, width: 105, height: 18)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func setCellData(_ item: FMBaseItem) {
        super.setCellData(item)
        guard let item = item as? FMAppCategoryItem else { return }
        titleLabel.stringValue = item.title
        if !item.iconName.isEmpty { iconView.image = NSImage(named: item.iconName) }
        if !item.des.isEmpty { descLabel.stringValue = item.des }
        checkButton.state = item.updateSelectState()
        // title: 20 high, 8 right of the icon, centered on it; description 10 to its right
        titleLabel.sizeToFit()
        let icon = iconView.frame
        titleLabel.frame = NSRect(x: icon.maxX + 8, y: icon.midY - 10, width: titleLabel.frame.width, height: 20)
        descLabel.sizeToFit()
        descLabel.frame = NSRect(x: titleLabel.frame.maxX + 10, y: titleLabel.frame.midY - 9,
                                 width: min(descLabel.frame.width, sizeLabel.frame.minX - titleLabel.frame.maxX - 10), height: 18)
    }
}

/// Port of KXFileMoveSubCategoryCell (documents / images / videos, before or within 90 days).
final class FMFileMoveSubCategoryCell: FMFileMoveBaseCell {
    static let cellIdentifier = NSUserInterfaceItemIdentifier("filemoveSubCategoryCellView")

    init() {
        super.init(identifier: Self.cellIdentifier, containerFrame: NSRect(x: 23, y: 49, width: 853, height: 32))
        checkButton.frame = NSRect(x: 10, y: 12, width: 14, height: 14)
        iconView.frame = NSRect(x: 30, y: 8, width: 20, height: 20)
        titleLabel.frame = NSRect(x: 56, y: 8, width: 254, height: 20)
        sizeLabel.frame = NSRect(x: 750, y: 11, width: 105, height: 18)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func setCellData(_ item: FMBaseItem) {
        super.setCellData(item)
        guard let item = item as? FMFileCategoryItem else { return }
        titleLabel.stringValue = item.title
        if !item.iconName.isEmpty { iconView.image = NSImage(named: item.iconName) }
        checkButton.state = item.updateSelectState()
    }
}

/// Port of KXFileMoveResultCell (one folder; path bar and Finder button on hover).
final class FMFileMoveResultCell: FMFileMoveBaseCell {
    static let cellIdentifier = NSUserInterfaceItemIdentifier("filemoveResultCellView")
    let pathBarView = KXPathBarView(frame: NSRect(x: 210, y: 8, width: 299, height: 20))
    let showInFinderButton = NSButton(frame: NSRect(x: 190, y: 10, width: 16, height: 16))
    var resultItem: FMResultItem?

    init() {
        super.init(identifier: Self.cellIdentifier, containerFrame: NSRect(x: 23, y: 49, width: 837, height: 32))
        checkButton.frame = NSRect(x: 10, y: 12, width: 14, height: 14)
        iconView.frame = NSRect(x: 30, y: 8, width: 20, height: 20)
        titleLabel.frame = NSRect(x: 56, y: 8, width: 124, height: 19)
        sizeLabel.frame = NSRect(x: 734, y: 10, width: 105, height: 18)
        container.addSubview(pathBarView)
        showInFinderButton.bezelStyle = .shadowlessSquare
        showInFinderButton.isBordered = false
        showInFinderButton.imagePosition = .imageOnly
        showInFinderButton.imageScaling = .scaleProportionallyDown
        showInFinderButton.image = NSImage(named: "finder_icon")
        showInFinderButton.target = self
        showInFinderButton.action = #selector(showInFinderAction(_:))
        container.addSubview(showInFinderButton)
        pathBarView.isHidden = true
        showInFinderButton.isHidden = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    @objc func showInFinderAction(_ sender: Any?) {
        guard let item = resultItem, let path = item.path ?? item.originPath else { return }
        NSWorkspace.shared.selectFile(path, inFileViewerRootedAtPath: (path as NSString).deletingLastPathComponent)
    }

    override func setCellData(_ item: FMBaseItem) {
        super.setCellData(item)
        guard let item = item as? FMResultItem else { return }
        resultItem = item
        let path = item.originPath ?? item.path ?? ""
        let image = NSWorkspace.shared.icon(forFile: path)
        pathBarView.path = path
        checkButton.state = item.selecteState == .on ? .on : .off
        iconView.image = image
        KXAppThemeHelper.setTitleColorForTextField(titleLabel)
        KXAppThemeHelper.setTitleColorForTextField(sizeLabel)
    }

    override func refreshDisplayState(_ hight: Bool) {
        pathBarView.isHidden = !hight
        needsDisplay = true
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        showInFinderButton.isHidden = false
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        showInFinderButton.isHidden = true
    }
}

/// Shared behaviour of KXFileMoveRowView / KXFileMoveResultFailureRowView: theme background and
/// selection, the disclosure triangle restyled and kept above the cell.
class FMOutlineRowView: NSTableRowView {
    private let selectedColor = KXAppThemeHelper.getTableViewRowSelectedColor()

    /// Positions the disclosure button; override per table.
    func layoutDisclosureButton(_ button: NSButton) {}

    override func addSubview(_ view: NSView) {
        super.addSubview(view)
        if let cell = view as? NSTableCellView {
            cell.setFrameSize(NSSize(width: frame.width - cell.frame.minX, height: cell.frame.height))
        }
        if let button = view as? NSButton {
            if let image = NSImage(named: "fm_triangleButton") { button.image = image }
            if let image = NSImage(named: "fm_triangleButtonSelected") { button.alternateImage = image }
            layoutDisclosureButton(button)
        }
        moveExpandButtonToFront()
    }

    /// Re-added cell views would otherwise cover the disclosure button.
    private func moveExpandButtonToFront() {
        sortSubviews({ first, _, _ in
            first is NSButton ? .orderedDescending : .orderedAscending
        }, context: nil)
    }

    override func drawBackground(in dirtyRect: NSRect) {
        KXAppThemeHelper.getMainBgColor().set()
        NSBezierPath(rect: bounds).fill()
    }

    override func drawSelection(in dirtyRect: NSRect) {
        selectedColor.set()
        NSBezierPath(rect: bounds).fill()
    }
}

/// Port of KXFileMoveRowView.
final class FMFileMoveRowView: FMOutlineRowView {
    override func layoutDisclosureButton(_ button: NSButton) {
        guard button.constraints.first(where: { $0.identifier == "fmDisclosure" }) == nil else { return }
        button.translatesAutoresizingMaskIntoConstraints = false
        let width = button.widthAnchor.constraint(equalToConstant: 13)
        width.identifier = "fmDisclosure"
        NSLayoutConstraint.activate([
            width,
            button.heightAnchor.constraint(equalToConstant: 30),
            button.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -55),
            button.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    override var isSelected: Bool {
        didSet {
            if numberOfColumns > 0, let cell = view(atColumn: 0) as? FMFileMoveBaseCell {
                cell.setHightLightStyle(isSelected)
            }
        }
    }
}

// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of RowViewDelegate.
@MainActor
protocol BFRowViewDelegate: AnyObject {
    var isPreviewing: Bool { get }
}

/// Port of KXBigResultTableRowView: plain background, flat selection colour and the
/// disclosure triangle moved to the right edge.
final class BFResultTableRowView: NSTableRowView {
    weak var rowViewDelegate: BFRowViewDelegate?
    private let selectedColor = KXAppThemeHelper.getTableViewRowSelectedColor()
    private weak var disclosureButton: NSButton?

    override func didAddSubview(_ subview: NSView) {
        super.didAddSubview(subview)
        guard let button = subview as? NSButton else { return }
        disclosureButton = button
        button.image = NSImage(named: "triangleButton")
        button.alternateImage = NSImage(named: "triangleButtonSelected")
        needsLayout = true
    }

    /// NSOutlineView reuses the disclosure button across rows, so place it by frame:
    /// right edge -25, vertically centred, 13×64.
    override func layout() {
        super.layout()
        guard let button = disclosureButton, button.superview === self else { return }
        button.frame = NSRect(x: bounds.width - 25 - 13, y: bounds.midY - 32, width: 13, height: 64)
    }

    override func drawBackground(in dirtyRect: NSRect) {
        KXAppThemeHelper.getMainBgColor().setFill()
        bounds.fill()
    }

    override func drawSelection(in dirtyRect: NSRect) {
        selectedColor.setFill()
        bounds.fill()
    }
}

/// Port of KXRootCellView (size range header row, 60 pt).
final class BFRootCellView: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("KXRootCellView")

    let titleLabel: NSTextField
    let descLabel: NSTextField

    override init(frame frameRect: NSRect) {
        titleLabel = BFMakeLabel(NSRect(x: 20, y: 32, width: 200, height: 17), "", font: .systemFont(ofSize: 13),
                                 color: NSColor(hex: 0x515151), lineBreak: .byTruncatingTail)
        descLabel = BFMakeLabel(NSRect(x: 20, y: 10, width: 250, height: 18), "", font: NSFontHelper.getLightSystemFont(12),
                                color: NSColor(hex: 0x94979B), lineBreak: .byTruncatingTail)
        super.init(frame: NSRect(x: 0, y: 0, width: 777, height: 60))
        identifier = Self.identifier
        autoresizingMask = [.width, .height]
        addSubview(titleLabel)
        addSubview(descLabel)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func setCellData(_ rootItem: BFLargeOldResultRoot) {
        let table = "BigFile"
        let totalFileSizeStr = String.stringFromDiskSize(rootItem.totalSize)
        let detail = KXLF("KXRootCellView_setCellData_NSString_1", table, rootItem.subItemArray.count, totalFileSizeStr)
        var selectedSize: UInt64 = 0
        var selectedCount = 0
        for item in rootItem.subItemArray where item.isSelected {
            selectedSize += item.fileSize
            selectedCount += 1
        }
        descLabel.font = NSFontHelper.getLightSystemFont(12)
        titleLabel.stringValue = rootItem.typeName
        KXAppThemeHelper.setTitleColorForTextField(titleLabel)
        if selectedCount > 0 {
            let preStr = KXLF("KXRootCellView_setCellData_NSString_2", table, totalFileSizeStr)
            let font = NSFontHelper.getLightSystemFont(12)
            let attributed = NSMutableAttributedString(string: preStr, attributes: [.font: font, .foregroundColor: NSColor(hex: 0x94979B)])
            attributed.append(NSAttributedString(string: String.stringFromDiskSize(selectedSize),
                                                 attributes: [.font: font, .foregroundColor: NSColor(hex: 0xffaa09)]))
            descLabel.attributedStringValue = attributed
        } else {
            descLabel.stringValue = detail
        }
    }
}

/// Port of KXSubItemCellView (one file row, 40 pt). Path bar and Finder button appear on hover.
final class BFSubItemCellView: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("KXSubItemCellView")

    let checkButton = KXCheckboxButton(frame: NSRect(x: 6, y: 13, width: 14, height: 14))
    let iconView = NSImageView(frame: NSRect(x: 30, y: 9, width: 24, height: 24))
    let titleLabel: NSTextField
    let pathBarView = KXPathBarView(frame: NSRect(x: 360, y: 10, width: 248, height: 20))
    let finderButton = NSButton(frame: NSRect(x: 620, y: 11, width: 18, height: 18))
    let sizeLabel: NSTextField
    private var trackingArea: NSTrackingArea?
    private var resultItem: BFLargeOldResultItem?

    override init(frame frameRect: NSRect) {
        titleLabel = BFMakeLabel(NSRect(x: 62, y: 11, width: 220, height: 17), "", font: .systemFont(ofSize: 12),
                                 color: NSColor(hex: 0x515151), lineBreak: .byTruncatingMiddle)
        sizeLabel = BFMakeLabel(NSRect(x: 638, y: 11.5, width: 70, height: 17), "", font: .systemFont(ofSize: 14),
                                color: NSColor(hex: 0x515151), alignment: .right)
        super.init(frame: NSRect(x: 0, y: 0, width: 777, height: 40))
        identifier = Self.identifier
        autoresizingMask = [.width, .height]

        checkButton.title = ""
        checkButton.setButtonType(.switch)
        checkButton.state = .on
        checkButton.autoresizingMask = [.maxXMargin, .minYMargin]
        addSubview(checkButton)
        iconView.imageScaling = .scaleProportionallyDown
        iconView.autoresizingMask = [.maxXMargin, .minYMargin]
        addSubview(iconView)
        addSubview(titleLabel)
        pathBarView.autoresizingMask = [.maxXMargin, .minYMargin]
        addSubview(pathBarView)
        finderButton.image = NSImage(named: "BF_reveal_finder")
        finderButton.imageScaling = .scaleProportionallyUpOrDown
        finderButton.bezelStyle = .shadowlessSquare
        finderButton.isBordered = false
        finderButton.title = ""
        finderButton.imagePosition = .imageOverlaps
        finderButton.autoresizingMask = [.maxXMargin, .minYMargin]
        addSubview(finderButton)
        addSubview(sizeLabel)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func setCellData(_ item: BFLargeOldResultItem) {
        resultItem = item
        pathBarView.isHidden = true
        finderButton.isHidden = true
        titleLabel.stringValue = FileManager.default.displayName(atPath: item.filePath)
        sizeLabel.font = NSFontHelper.getLightSystemFont(12)
        KXAppThemeHelper.setTitleColorForTextField(titleLabel)
        pathBarView.path = item.filePath
        iconView.image = item.iconImage
        checkButton.state = item.isSelected ? .on : .off
        checkButton.imageScaling = .scaleProportionallyUpOrDown
        sizeLabel.stringValue = String.stringFromDiskSize(item.fileSize)
        KXAppThemeHelper.setTitleColorForTextField(sizeLabel)
        finderButton.target = self
        finderButton.action = #selector(finderAction(_:))
    }

    @objc private func finderAction(_ sender: Any?) {
        guard let path = resultItem?.filePath else { return }
        NSWorkspace.shared.selectFile(path, inFileViewerRootedAtPath: (path as NSString).deletingLastPathComponent)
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

    private var rowView: BFResultTableRowView? { superview as? BFResultTableRowView }

    override func mouseEntered(with event: NSEvent) {
        updateRowViewSelectState(true)
        if rowView?.rowViewDelegate?.isPreviewing != true {
            pathBarView.isHidden = false
            finderButton.isHidden = false
        }
    }

    override func mouseExited(with event: NSEvent) {
        updateRowViewSelectState(false)
        if rowView?.rowViewDelegate?.isPreviewing != true {
            pathBarView.isHidden = true
            finderButton.isHidden = true
        }
    }

    private func updateRowViewSelectState(_ selected: Bool) {
        guard let rowView, rowView.rowViewDelegate?.isPreviewing != true else { return }
        rowView.isSelected = selected
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        get { super.backgroundStyle }
        set { super.backgroundStyle = .normal }
    }
}

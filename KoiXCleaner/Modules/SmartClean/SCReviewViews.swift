// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

// Ports of View/CleanBigViewCell (BigCleanParaentCellView, CategoryCellView, SubCategoryCellView,
// ActionItemCellView, ResultCellView, KXResultTableRowView), View/CustomView/CategoryProgressView +
// CategorySmallProgressView and Util/KXCleanerScroller, rebuilt from KXCleanBigViewController.xib.

enum SCCellIdentifier {
    static let category = NSUserInterfaceItemIdentifier("CategoryCellView")
    static let subCategory = NSUserInterfaceItemIdentifier("SubCategoryCellView")
    static let action = NSUserInterfaceItemIdentifier("ActionCellView")
    static let result = NSUserInterfaceItemIdentifier("ResultCellView")
}

/// KXDataConst ProgressViewType.
enum SCProgressViewType {
    case sys, app, int
}

func SCDiskSize(_ size: UInt64) -> String {
    String.stringFromDiskSize(size)
}

@MainActor private func SCLabel(_ frame: NSRect, font: NSFont, color: NSColor, alignment: NSTextAlignment = .left,
                     lineBreak: NSLineBreakMode = .byClipping) -> NSTextField {
    let field = NSTextField(frame: frame)
    field.isBordered = false
    field.isEditable = false
    field.isSelectable = false
    field.drawsBackground = false
    field.font = font
    field.textColor = color
    field.alignment = alignment
    field.lineBreakMode = lineBreak
    field.cell?.isScrollable = lineBreak == .byClipping
    return field
}

/// metaFont="cellTitle".
private nonisolated(unsafe) let SCCellTitleFont = NSFont.systemFont(ofSize: 12)

// MARK: - KXCleanerScroller

/// Always an overlay scroller (needs isCompatibleWithOverlayScrollers, else it can't be dragged).
final class SCCleanerScroller: NSScroller {
    override class var isCompatibleWithOverlayScrollers: Bool { true }
    override var scrollerStyle: NSScroller.Style {
        get { .overlay }
        set {}
    }
}

// MARK: - CategoryProgressView / CategorySmallProgressView

/// Rotating ring around the category icon while scanning or cleaning.
final class SCCategorySmallProgressView: NSImageView {
    private(set) var type: SCProgressViewType = .sys
    private var offset: CGFloat = 0
    // Also read by the nonisolated deinit, after the last reference is gone.
    private nonisolated(unsafe) var timer: Timer?
    /// tag 1: the rotating ring.
    let animateImageView = NSImageView(frame: NSRect(x: 4, y: 4, width: 30, height: 30))
    /// tag 2: the category icon (also the cell's `iconView`).
    let iconImageView = NSImageView(frame: NSRect(x: 10, y: 10, width: 18, height: 18))

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        animateImageView.tag = 1
        animateImageView.imageScaling = .scaleNone
        animateImageView.wantsLayer = true
        iconImageView.tag = 2
        iconImageView.imageScaling = .scaleNone
        iconImageView.image = NSImage(named: "result_big_sys")
        addSubview(animateImageView)
        addSubview(iconImageView)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    deinit { timer?.invalidate() }

    override var isFlipped: Bool { true }

    func setProgressType(_ type: SCProgressViewType) { self.type = type }

    private func processAnimate() {
        offset += 10
        guard let layer = animateImageView.layer else { return }
        layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        layer.position = CGPoint(x: animateImageView.frame.midX, y: animateImageView.frame.midY)
        layer.setAffineTransform(CGAffineTransform(rotationAngle: offset * .pi / 180))
    }

    func startAni() {
        guard timer == nil else { return }
        animateImageView.image = NSImage(named: "small_round_circle")
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.processAnimate() }
        }
        RunLoop.current.add(timer, forMode: .common)
        self.timer = timer
    }

    func stopAni() {
        guard let timer else { return }
        timer.invalidate()
        self.timer = nil
        animateImageView.image = nil
        animateImageView.layer?.setAffineTransform(.identity)
    }
}

// MARK: - BigCleanParaentCellView

class SCBaseCellView: NSTableCellView {
    var checkButton: KXCheckboxButton?
    let iconView = NSImageView(frame: .zero)
    let titleLabel = SCLabel(.zero, font: SCCellTitleFont, color: KXAppThemeHelper.getTitleColor())
    let sizeLabel = SCLabel(.zero, font: NSFontHelper.getLightSystemFont(12), color: KXAppThemeHelper.getTitleColor())
    /// The xib's fixed-frame container (top-left anchored).
    let container = NSView(frame: .zero)
    private var tracking: NSTrackingArea?
    private var highlighted = false

    init(identifier: NSUserInterfaceItemIdentifier, size: NSSize, containerFrame: NSRect) {
        super.init(frame: NSRect(origin: .zero, size: size))
        self.identifier = identifier
        autoresizingMask = [.width, .height]
        container.frame = containerFrame
        container.autoresizingMask = [.maxXMargin, .minYMargin]
        addSubview(container)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func makeCheckButton(_ frame: NSRect) -> KXCheckboxButton {
        let button = KXCheckboxButton(frame: frame)
        button.title = ""
        button.allowsMixedState = true
        button.state = .on
        button.imageScaling = .scaleProportionallyUpOrDown
        button.autoresizingMask = [.maxXMargin, .minYMargin]
        checkButton = button
        return button
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if tracking == nil {
            tracking = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeAlways, .mouseEnteredAndExited], owner: self, userInfo: nil)
        }
        if let tracking, !trackingAreas.contains(tracking) { addTrackingArea(tracking) }
    }

    override func mouseEntered(with event: NSEvent) { updateRowViewSelectState(true) }
    override func mouseExited(with event: NSEvent) { updateRowViewSelectState(false) }

    private func updateRowViewSelectState(_ selected: Bool) {
        guard let rowView = superview as? NSTableRowView else { return }
        rowView.isSelected = selected
        setHightLightStyle(selected)
    }

    func setCellData(_ item: SCBaseItem) {
        iconView.imageScaling = .scaleAxesIndependently
        if let title = SCTitle(item) { titleLabel.stringValue = title }
        sizeLabel.stringValue = getSizeStr(item)
    }

    func getSizeStr(_ item: SCBaseItem) -> String {
        SCDiskSize(item.resultSelectedFileSize())
    }

    func setHightLightStyle(_ hight: Bool) {
        if highlighted == hight { return }
        highlighted = hight
        refreshDisplayState(hight)
    }

    func refreshDisplayState(_ hight: Bool) {}

    /// Places `label` with its natural width at `x`, vertically centered on `centerY`.
    func place(_ label: NSTextField, x: CGFloat, centerY: CGFloat) {
        let size = label.intrinsicContentSize
        let height = ceil(max(size.height, 16))
        label.frame = NSRect(x: x, y: round(centerY - height / 2), width: ceil(size.width), height: height)
    }

    /// Places `label` with its right edge at `right`.
    func place(_ label: NSTextField, right: CGFloat, centerY: CGFloat) {
        let size = label.intrinsicContentSize
        let height = ceil(max(size.height, 16))
        let width = ceil(size.width)
        label.frame = NSRect(x: right - width, y: round(centerY - height / 2), width: width, height: height)
    }
}

func SCTitle(_ item: SCBaseItem) -> String? {
    switch item {
    case let item as SCCategoryItem: return item.title
    case let item as SCCategorySubItem: return item.title
    case let item as SCActionItem: return item.title
    case let item as SCResultItem: return item.title
    default: return nil
    }
}

// MARK: - CategoryCellView

final class SCCategoryCellView: SCBaseCellView {
    let progressView = SCCategorySmallProgressView(frame: NSRect(x: -4, y: 9, width: 38, height: 38))
    let sizeSelectLabel = SCLabel(.zero, font: NSFontHelper.getLightSystemFont(14), color: NSColor(hex: 0xFFBE46))

    init() {
        super.init(identifier: SCCellIdentifier.category, size: NSSize(width: 977, height: 40),
                   containerFrame: NSRect(x: 40, y: -10, width: 847, height: 50))
        titleLabel.font = .systemFont(ofSize: 14)
        titleLabel.textColor = KXAppThemeHelper.getTitleColor()
        sizeLabel.textColor = NSColor(hex: 0x94979B)
        container.addSubview(progressView)
        addSubview(titleLabel)
        addSubview(sizeLabel)
        addSubview(sizeSelectLabel)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layout() {
        super.layout()
        // Title: 12 pt right of the icon, centered on the cell; size labels follow it.
        let iconRight = convert(progressView.iconImageView.frame, from: progressView).maxX
        place(titleLabel, x: iconRight + 12, centerY: bounds.midY)
        place(sizeLabel, x: titleLabel.frame.maxX + 7, centerY: titleLabel.frame.midY)
        place(sizeSelectLabel, x: sizeLabel.frame.maxX + 5, centerY: sizeLabel.frame.midY)
    }

    override func setCellData(_ item: SCBaseItem) {
        guard let item = item as? SCCategoryItem else { return }
        if !item.isScanning { super.setCellData(item) }
        let id = item.categoryID
        if id == "1" { progressView.setProgressType(.sys) }
        else if id == "2" { progressView.setProgressType(.app) }
        else if id == "3" { progressView.setProgressType(.int) }

        let icon = progressView.iconImageView
        let suffix = item.showHighlight ? "enable" : "disable"
        if id == "1" { icon.image = NSImage(named: "sys_\(suffix)") }
        else if id == "2" { icon.image = NSImage(named: "app_\(suffix)") }
        else if id == "3" { icon.image = NSImage(named: "int_\(suffix)") }
        titleLabel.textColor = item.showHighlight ? NSColor(hex: 0xFFBE46) : KXAppThemeHelper.getTitleColor()

        if item.isScanning {
            titleLabel.stringValue = item.title ?? ""
            sizeLabel.stringValue = KXL("正在扫描垃圾…", "Cleaner")
            sizeSelectLabel.isHidden = true
            progressView.startAni()
        } else if item.isCleanning {
            sizeLabel.stringValue = KXL("正在清理垃圾…", "Cleaner")
            sizeSelectLabel.isHidden = true
            progressView.startAni()
        } else {
            sizeLabel.stringValue = String(format: KXL("共 %@，已选择", "Cleaner"), SCDiskSize(item.resultFileSize()))
            sizeSelectLabel.isHidden = false
            sizeSelectLabel.stringValue = getSizeStr(item)
            progressView.stopAni()
        }
        needsLayout = true
    }
}

// MARK: - SubCategoryCellView

final class SCSubCategoryCellView: SCBaseCellView {
    let descLabel = SCLabel(.zero, font: NSFontHelper.getLightSystemFont(12), color: NSColor(hex: 0x94979B))
    private var noPrivacyBtn: NSButton?
    private var signImageView: NSImageView?
    /// Opens the Full Disk Access window (START_TO_SHOW_FULL_DISK_PRIVACY_SETTING).
    var showFullDiskAccess: (() -> Void)?

    init() {
        super.init(identifier: SCCellIdentifier.subCategory, size: NSSize(width: 977, height: 63),
                   containerFrame: NSRect(x: 26, y: 34, width: 854, height: 29))
        container.addSubview(makeCheckButton(NSRect(x: 34, y: 6, width: 14, height: 14)))
        KXAppThemeHelper.setTitleColorForTextField(titleLabel)
        sizeLabel.alignment = .right
        addSubview(titleLabel)
        addSubview(descLabel)
        addSubview(sizeLabel)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layout() {
        super.layout()
        guard let checkButton else { return }
        let checkRight = convert(checkButton.frame, from: container).maxX
        place(titleLabel, x: checkRight + 10, centerY: bounds.midY)
        if let signImageView, signImageView.superview != nil {
            signImageView.frame = NSRect(x: titleLabel.frame.maxX + 10, y: round(bounds.midY - 2.5), width: 5, height: 5)
            place(descLabel, x: signImageView.frame.maxX + 6, centerY: bounds.midY)
        } else {
            place(descLabel, x: titleLabel.frame.maxX + 10, centerY: bounds.midY)
        }
        place(sizeLabel, right: bounds.width - 95, centerY: titleLabel.frame.midY)
    }

    override func getSizeStr(_ item: SCBaseItem) -> String {
        guard let item = item as? SCCategorySubItem, item.isScaned else { return "" }
        return SCDiskSize(item.resultFileSize())
    }

    private func isReadableDownloadPath() -> Bool {
        guard let downloads = NSSearchPathForDirectoriesInDomains(.downloadsDirectory, .userDomainMask, true).first else { return false }
        return FileManager.default.isReadableFile(atPath: downloads)
    }

    private func shouldShowPrivacyAlert(_ item: SCCategorySubItem) -> Bool {
        if KXFullDiskAccessManager.getFullDiskAuthorationStatusWithoutLog() == .authorized { return false }
        if !item.isScaned { return false }
        let id = item.subCategoryID ?? ""
        if id == "301" { return true }                                   // Mail
        if id == "1006" { return true }                                  // Trash (macOS 10.15+)
        if id == "1007" && !isReadableDownloadPath() && item.resultFileSize() == 0 { return true } // Downloads
        return false
    }

    override func setCellData(_ item: SCBaseItem) {
        super.setCellData(item)
        guard let item = item as? SCCategorySubItem else { return }
        signImageView?.removeFromSuperview()
        if let tips = item.tips { descLabel.stringValue = tips }
        let featureTip = UserDefaults.standard.bool(forKey: "kNewFeatureTip500")
        if !featureTip && (item.subCategoryID == "20402" || item.subCategoryID == "20401") {
            let sign = NSImageView(frame: NSRect(x: 0, y: 0, width: 5, height: 5))
            sign.image = NSImage(named: "Ellipse")
            addSubview(sign)
            signImageView = sign
        } else {
            signImageView = nil
        }
        needsLayout = true

        if shouldShowPrivacyAlert(item) {
            sizeLabel.textColor = NSColor(hex: 0xFF9600)
            sizeLabel.stringValue = ""
            if noPrivacyBtn == nil {
                let button = KXViewHelper.createNormalTextButton(12, title: KXL("获取扫描权限", "Cleaner"),
                                                                 textColor: NSColor(hex: 0xFF9600), alignment: .right)
                button.frame = NSRect(x: 775, y: 5, width: 100, height: 19)
                button.target = self
                button.action = #selector(clickNoFullDiskPrivacyBtn)
                addSubview(button)
                noPrivacyBtn = button
            }
            return
        }
        noPrivacyBtn?.removeFromSuperview()
        noPrivacyBtn = nil

        let sizeStr = getSizeStr(item)
        if item.isCleanning {
            KXAppThemeHelper.setTitleColorForTextField(sizeLabel)
            sizeLabel.stringValue = KXL("正在清理...", "Cleaner")
        } else if item.isScanning {
            KXAppThemeHelper.setTitleColorForTextField(sizeLabel)
            sizeLabel.stringValue = KXL("正在扫描...", "Cleaner")
        } else if sizeStr == "0 B" {
            if item.showAction {
                sizeLabel.stringValue = sizeStr
            } else {
                sizeLabel.textColor = NSColor(hex: 0x33D39D)
                sizeLabel.stringValue = KXL("很干净", "Cleaner")
            }
            if item.tips == KXL("默认清理缓存及日志，展开查看更多可清理项", "Cleaner") { descLabel.stringValue = "" }
        } else if item.isScaned {
            if item.showAction {
                KXAppThemeHelper.setTitleColorForTextField(sizeLabel)
                sizeLabel.stringValue = sizeStr
            } else if item.isCautious {
                KXAppThemeHelper.setTitleColorForTextField(sizeLabel)
                sizeLabel.stringValue = String(format: KXL("共 %@，建议清理", "Cleaner"), sizeStr)
            } else {
                sizeLabel.textColor = NSColor(hex: 0xE6704C)
                sizeLabel.stringValue = String(format: KXL("共 %@，谨慎清理", "Cleaner"), sizeStr)
            }
        } else {
            KXAppThemeHelper.setTitleColorForTextField(sizeLabel)
            sizeLabel.stringValue = "0 B"
        }
    }

    @objc private func clickNoFullDiskPrivacyBtn() {
        showFullDiskAccess?()
    }
}

// MARK: - ActionItemCellView

final class SCActionItemCellView: SCBaseCellView {
    init() {
        super.init(identifier: SCCellIdentifier.action, size: NSSize(width: 977, height: 63),
                   containerFrame: NSRect(x: 26, y: 34, width: 838, height: 29))
        container.addSubview(makeCheckButton(NSRect(x: 43, y: 6, width: 14, height: 14)))
        titleLabel.frame = NSRect(x: 62, y: 3, width: 345, height: 18)
        titleLabel.textColor = KXAppThemeHelper.getTitleColor()
        container.addSubview(titleLabel)
        sizeLabel.alignment = .right
        addSubview(sizeLabel)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layout() {
        super.layout()
        let titleFrame = convert(titleLabel.frame, from: container)
        place(sizeLabel, right: bounds.width - 95, centerY: titleFrame.midY)
    }

    override func getSizeStr(_ item: SCBaseItem) -> String {
        let size = item.resultFileSize()
        return size > 0 ? SCDiskSize(size) : KXL("很干净", "Cleaner")
    }

    override func setCellData(_ item: SCBaseItem) {
        super.setCellData(item)
        let sizeStr = getSizeStr(item)
        if sizeStr == KXL("很干净", "Cleaner") {
            sizeLabel.textColor = NSColor(hex: 0x33D39D)
        } else if (item as? SCActionItem)?.recommend == true {
            sizeLabel.textColor = KXAppThemeHelper.getTitleColor()
            sizeLabel.stringValue = String(format: KXL("共 %@，建议清理", "Cleaner"), sizeStr)
        } else {
            sizeLabel.textColor = NSColor(hex: 0xE6704C)
            sizeLabel.stringValue = String(format: KXL("共 %@，谨慎清理", "Cleaner"), sizeStr)
        }
        titleLabel.textColor = KXAppThemeHelper.getTitleColor()
        needsLayout = true
    }
}

// MARK: - ResultCellView

final class SCResultCellView: SCBaseCellView {
    let pathBarView = KXPathBarView(frame: NSRect(x: 374, y: 3, width: 299, height: 20))
    let showInFinderButton = NSButton(frame: NSRect(x: 689, y: 7, width: 12, height: 12))
    private(set) var resultItem: SCResultItem?

    init() {
        super.init(identifier: SCCellIdentifier.result, size: NSSize(width: 977, height: 59),
                   containerFrame: NSRect(x: 52, y: 31, width: 808, height: 27))
        showInFinderButton.bezelStyle = .shadowlessSquare
        showInFinderButton.isBordered = false
        showInFinderButton.setButtonType(.momentaryChange)
        showInFinderButton.image = NSImage(named: "reveal_finder")
        showInFinderButton.imagePosition = .imageOnly
        showInFinderButton.imageScaling = .scaleProportionallyDown
        showInFinderButton.target = self
        showInFinderButton.action = #selector(showInFinderAction(_:))
        showInFinderButton.isHidden = true
        container.addSubview(showInFinderButton)
        container.addSubview(makeCheckButton(NSRect(x: 18, y: 7, width: 14, height: 14)))
        iconView.frame = NSRect(x: 38, y: 3, width: 20, height: 20)
        iconView.imageScaling = .scaleProportionallyDown
        container.addSubview(iconView)
        titleLabel.frame = NSRect(x: 64, y: 1, width: 287, height: 20)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.cell?.isScrollable = false
        container.addSubview(titleLabel)
        sizeLabel.frame = NSRect(x: 699, y: 4, width: 105, height: 18)
        sizeLabel.alignment = .right
        container.addSubview(sizeLabel)
        pathBarView.isHidden = true
        container.addSubview(pathBarView)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    @objc private func showInFinderAction(_ sender: Any?) {
        guard let path = resultItem?.path else { return }
        NSWorkspace.shared.selectFile(path, inFileViewerRootedAtPath: (path as NSString).deletingLastPathComponent)
    }

    override func setCellData(_ item: SCBaseItem) {
        super.setCellData(item)
        guard let item = item as? SCResultItem else { return }
        resultItem = item
        if item.showHierarchyType == 3 {
            sizeLabel.frame = NSRect(x: 699, y: 4, width: 105, height: 18)
            pathBarView.frame = NSRect(x: 374, y: 3, width: 299, height: 20)
        } else if item.showHierarchyType == 4 {
            sizeLabel.frame = NSRect(x: 702, y: 4, width: 87, height: 18)
            pathBarView.frame = NSRect(x: 354, y: 3, width: 299, height: 20)
        }
        iconView.image = item.iconImage
        pathBarView.path = item.path
        KXAppThemeHelper.setTitleColorForTextField(titleLabel)
        KXAppThemeHelper.setTitleColorForTextField(sizeLabel)
    }

    override func getSizeStr(_ item: SCBaseItem) -> String {
        let size = item.resultFileSize()
        return size > 0 ? SCDiskSize(size) : "1 kB"
    }

    override func refreshDisplayState(_ hight: Bool) {
        pathBarView.isHidden = !hight
        needsDisplay = true
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        if resultItem?.cleanType == .removeLanguage && resultItem?.showHierarchyType == 3 { return }
        showInFinderButton.isHidden = false
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        showInFinderButton.isHidden = true
    }
}

// MARK: - KXResultTableRowView

final class SCResultTableRowView: NSTableRowView {

    override func didAddSubview(_ subview: NSView) {
        super.didAddSubview(subview)
        if subview is SCCategoryCellView || subview is SCSubCategoryCellView {
            // Category and sub category cells span the rest of the row.
            let left = subview.frame.origin.x
            subview.setFrameSize(NSSize(width: frame.width - left, height: subview.frame.height))
        }
        if let button = subview as? NSButton {
            // The disclosure triangle sits on the right side of the row. NSOutlineView reuses
            // this button across rows, so it is placed by frame (see layout()), not constraints.
            button.image = NSImage(named: "triangleButton")
            button.alternateImage = NSImage(named: "triangleButtonSelected")
            placeExpandButton(button)
            needsLayout = true
        }
        moveExpandButtonToFront()
    }

    private func placeExpandButton(_ button: NSButton) {
        let rect = NSRect(x: bounds.width - 70 - 13, y: bounds.midY - 15, width: 13, height: 30)
        if button.frame != rect { button.frame = rect }
    }

    override func layout() {
        super.layout()
        for case let button as NSButton in subviews { placeExpandButton(button) }
        for case let cell as SCBaseCellView in subviews where cell is SCCategoryCellView || cell is SCSubCategoryCellView {
            let left = cell.frame.origin.x
            let size = NSSize(width: bounds.width - left, height: cell.frame.height)
            if cell.frame.size != size { cell.setFrameSize(size) }
        }
    }

    /// Keeps the disclosure button above reloaded cell views so it still gets clicks.
    func moveExpandButtonToFront() {
        sortSubviews({ first, _, _ in
            (first is NSButton) ? .orderedDescending : .orderedAscending
        }, context: nil)
    }

    override func drawBackground(in dirtyRect: NSRect) {
        KXAppThemeHelper.getMainBgColor().setFill()
        bounds.fill()
    }

    override func drawSelection(in dirtyRect: NSRect) {
        KXAppThemeHelper.getTableViewRowSelectedColor().setFill()
        bounds.fill()
    }

    override var isSelected: Bool {
        didSet {
            guard numberOfColumns > 0 else { return }
            (view(atColumn: 0) as? SCBaseCellView)?.setHightLightStyle(isSelected)
        }
    }
}

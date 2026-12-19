// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of KXSoftwareHelp (dateDistance / getVersionOfBundlePath).
enum UNSoftwareHelp {
    static func dateDistance(_ date: Date?) -> String {
        guard let date else { return UNString("KXSoftwareHelp_dateDistance_1553153166_2") }
        let interval = date.timeIntervalSinceNow
        if interval < -90 * 24 * 60 * 60 { return UNString("KXSoftwareHelp_dateDistance_1553153166_3") }
        if interval < -30 * 24 * 60 * 60 { return UNString("KXSoftwareHelp_dateDistance_1553153166_4") }
        if interval < -7 * 24 * 60 * 60 { return UNString("KXSoftwareHelp_dateDistance_1553153166_5") }
        return UNString("KXSoftwareHelp_dateDistance_showString _1")
    }

    static func versionOfBundle(atPath path: String) -> String? {
        let info = Bundle(path: path)?.infoDictionary
        if let s = info?["CFBundleShortVersionString"] as? String, !s.isEmpty, let v = UNPath.versionString(s) { return v }
        if let s = info?[kCFBundleVersionKey as String] as? String, !s.isEmpty { return UNPath.versionString(s) }
        return nil
    }
}

/// Port of KXVerticalTextFieldCell: vertically centered title.
final class UNVerticalTextFieldCell: NSTextFieldCell {
    override func titleRect(forBounds rect: NSRect) -> NSRect {
        let height = attributedStringValue.size().height
        var title = super.titleRect(forBounds: rect)
        title.origin.y = rect.origin.y + (rect.height - height) / 2 - 1
        title.size.height -= title.origin.y - rect.origin.y
        return title
    }

    override func drawInterior(withFrame cellFrame: NSRect, in controlView: NSView) {
        super.drawInterior(withFrame: titleRect(forBounds: cellFrame), in: controlView)
    }
}

/// Port of KXOutlineRowView: full-width cells, disclosure triangle on the right, hover highlight.
final class UNOutlineRowView: NSTableRowView {
    private let selectedColor = KXAppThemeHelper.getTableViewRowSelectedColor()

    override func didAddSubview(_ subview: NSView) {
        super.didAddSubview(subview)
        if let button = subview as? NSButton {
            button.image = NSImage(named: "triangleButton")
            button.alternateImage = NSImage(named: "triangleButtonSelected")
        }
        needsLayout = true
    }

    override func layout() {
        super.layout()
        for subview in subviews {
            if subview is NSButton {
                // Right edge -25, vertically centered, 13×64 like the original constraints.
                subview.frame = NSRect(x: bounds.width - 25 - 13, y: bounds.midY - 32, width: 13, height: 64)
            } else {
                subview.frame = NSRect(x: 0, y: 0, width: 700, height: subview.frame.height)
            }
        }
    }

    override func drawBackground(in dirtyRect: NSRect) {
        KXAppThemeHelper.getMainBgColor().set()
        bounds.fill()
    }

    override func drawSelection(in dirtyRect: NSRect) {
        selectedColor.set()
        bounds.fill()
    }
}

/// Port of McDetailOutlineGroupCellView (700×46).
final class UNDetailGroupCellView: NSTableCellView {
    let groupName = NSTextField(labelWithString: "")
    let checkButton = KXCheckboxButton(frame: NSRect(x: 0, y: 16, width: 14, height: 14))

    override init(frame frameRect: NSRect) {
        super.init(frame: NSRect(x: 0, y: 0, width: 700, height: 46))
        autoresizingMask = [.width, .height]
        groupName.frame = NSRect(x: 30, y: 13, width: 544, height: 20)
        groupName.font = .systemFont(ofSize: 14)
        groupName.textColor = NSColor(hex: 0x94979B)
        groupName.lineBreakMode = .byTruncatingTail
        groupName.autoresizingMask = [.width, .minYMargin]
        checkButton.setButtonType(.switch)
        checkButton.allowsMixedState = true
        checkButton.title = ""
        checkButton.autoresizingMask = [.maxXMargin, .minYMargin]
        addSubview(groupName)
        addSubview(checkButton)
        textField = groupName
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}

/// Port of McDetailOutlineItemCellView (700×36): path bar and Finder button appear on hover.
final class UNDetailItemCellView: NSTableCellView {
    let checkButton = KXCheckboxButton(frame: NSRect(x: 30, y: 11, width: 14, height: 14))
    let icon = NSImageView(frame: NSRect(x: 60, y: 5, width: 20, height: 24))
    let textFileName = NSTextField(labelWithString: "")
    let textVersion = NSTextField(frame: NSRect(x: 254, y: 11, width: 58, height: 18))
    let textSize = NSTextField(labelWithString: "")
    let pathBarView = KXPathBarView(frame: NSRect(x: 320, y: 8, width: 250, height: 20))
    let btnShowFinder = NSButton(frame: NSRect(x: 590, y: 9, width: 18, height: 18))
    var path = ""
    var needShowPath = false
    private var hoverArea: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: NSRect(x: 0, y: 0, width: 700, height: 36))
        autoresizingMask = [.width, .height]
        checkButton.setButtonType(.switch)
        checkButton.title = ""
        icon.imageScaling = .scaleProportionallyUpOrDown
        textFileName.frame = NSRect(x: 95, y: 8, width: 132, height: 20)
        textFileName.font = .systemFont(ofSize: 14)
        textFileName.textColor = NSColor(hex: 0x333333)
        textFileName.lineBreakMode = .byTruncatingTail
        let versionCell = UNVerticalTextFieldCell(textCell: "")
        versionCell.font = .systemFont(ofSize: 10)
        versionCell.lineBreakMode = .byClipping
        versionCell.isBezeled = false
        versionCell.drawsBackground = false
        textVersion.cell = versionCell
        textVersion.isEditable = false
        textVersion.isSelectable = false
        textVersion.textColor = NSColor(hex: 0x94979B)
        textSize.frame = NSRect(x: 604, y: 6.5, width: 96, height: 22)
        textSize.font = .systemFont(ofSize: 14)
        textSize.textColor = NSColor(hex: 0x333333)
        textSize.alignment = .right
        textSize.lineBreakMode = .byClipping
        btnShowFinder.image = NSImage(named: "filter_normal")
        btnShowFinder.imageScaling = .scaleProportionallyUpOrDown
        btnShowFinder.isBordered = false
        btnShowFinder.bezelStyle = .shadowlessSquare
        btnShowFinder.setButtonType(.momentaryChange)
        btnShowFinder.target = self
        btnShowFinder.action = #selector(showFinder(_:))
        btnShowFinder.isHidden = true
        [checkButton, icon, textFileName, pathBarView, btnShowFinder, textSize, textVersion].forEach(addSubview)
        textField = textFileName
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Recomputes the layout the original expressed with Masonry constraints.
    func layoutFor(type: UNFileType) {
        let maxName: CGFloat = type == .bundle ? 160 : 200
        textFileName.sizeToFit()
        let nameWidth = min(ceil(textFileName.frame.width), maxName)
        let nameHeight = max(textFileName.frame.height, 17)
        textFileName.frame = NSRect(x: icon.frame.maxX + 14, y: (bounds.height - nameHeight) / 2, width: nameWidth, height: nameHeight)
        let right = bounds.width - 120
        if type == .bundle {
            let width = (textVersion.stringValue as NSString).size(withAttributes: [.font: textVersion.font ?? NSFont.systemFont(ofSize: 10)]).width + 10
            // Baseline-aligned with the name in the original: the 18pt tag sits slightly below its center.
            textVersion.frame = NSRect(x: textFileName.frame.maxX + 20, y: textFileName.frame.midY - 10, width: width, height: 18)
            let x = textVersion.frame.maxX + 20
            pathBarView.frame = NSRect(x: x, y: textFileName.frame.midY - 10, width: max(right - x, 0), height: 20)
        } else {
            pathBarView.frame = NSRect(x: 310, y: textFileName.frame.midY - 10, width: max(right - 310, 0), height: 20)
        }
        pathBarView.needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if hoverArea == nil {
            hoverArea = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeAlways, .mouseEnteredAndExited], owner: self, userInfo: nil)
        }
        if let hoverArea, !trackingAreas.contains(hoverArea) { addTrackingArea(hoverArea) }
    }

    override func mouseEntered(with event: NSEvent) {
        (superview as? UNOutlineRowView)?.isSelected = true
        if needShowPath {
            pathBarView.isHidden = false
            btnShowFinder.isHidden = false
        }
    }

    override func mouseExited(with event: NSEvent) {
        (superview as? UNOutlineRowView)?.isSelected = false
        pathBarView.isHidden = true
        btnShowFinder.isHidden = true
    }

    @objc private func showFinder(_ sender: Any?) {
        NSWorkspace.shared.selectFile(path, inFileViewerRootedAtPath: UNPath.deletingLast(path))
    }
}

/// Port of McUninstallDetailViewController (+ xib, 780×482): the files of one app, grouped by kind.
final class UNDetailViewController: KXBaseViewController, NSOutlineViewDataSource, NSOutlineViewDelegate {
    private let appIcon = NSImageView(frame: NSRect(x: 39, y: 363, width: 56, height: 56))
    private let appName = NSTextField(labelWithString: "")
    private let lastUsed = NSTextField(labelWithString: "")
    private let totalSize = NSTextField(labelWithString: "")
    private let topLine = NSView(frame: NSRect(x: 41, y: 342, width: 710, height: 1))
    private let bottomLine = NSView(frame: NSRect(x: 40, y: 58, width: 710, height: 1))
    private let checkAll = KXCheckboxButton(frame: NSRect(x: 40, y: 20, width: 14, height: 14))
    private let selectAll = NSTextField(labelWithString: "")
    private let cancelBtn = KXBorderButton(frame: NSRect(x: 589, y: 16, width: 60, height: 24))
    private let okBtn = KXRectangleButton(frame: NSRect(x: 669, y: 16, width: 80, height: 24))
    private let scrollView = MMScrollView(frame: NSRect(x: 39, y: 59, width: 725, height: 283))
    private let outlineView = KXMoveOutlineView(frame: NSRect(x: 0, y: 0, width: 725, height: 283))
    private var _soft: UNLocalApp?

    var soft: UNLocalApp? {
        get { _soft }
        set {
            _soft = newValue
            _ = view
            guard let soft = newValue else { return }
            appIcon.image = soft.icon
            appName.stringValue = soft.showName
            lastUsed.stringValue = UNSoftwareHelp.dateDistance(soft.lastUsedDate)
            totalSize.stringValue = String.stringFromDiskSize(UInt64(max(soft.totalSize, 0)))
            outlineView.reloadData()
            outlineView.expandItem(nil, expandChildren: true)
            updateCheckAllBtn()
            updateOkBtnState()
        }
    }

    override func loadView() {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 780, height: 482))
        appIcon.imageScaling = .scaleProportionallyUpOrDown
        appName.frame = NSRect(x: 120, y: 386, width: 574, height: 29)
        appName.font = .systemFont(ofSize: 24)
        appName.lineBreakMode = .byTruncatingTail
        lastUsed.frame = NSRect(x: 120, y: 364, width: 204, height: 22)
        lastUsed.font = .systemFont(ofSize: 14)
        lastUsed.lineBreakMode = .byClipping
        totalSize.frame = NSRect(x: 675, y: 364, width: 68, height: 22)
        totalSize.font = .systemFont(ofSize: 14)
        totalSize.alignment = .right
        totalSize.lineBreakMode = .byClipping
        checkAll.setButtonType(.switch)
        checkAll.title = ""
        checkAll.target = self
        checkAll.action = #selector(checkAllClicked(_:))
        selectAll.frame = NSRect(x: 70, y: 19, width: 37, height: 17)
        selectAll.font = .systemFont(ofSize: 13)
        selectAll.lineBreakMode = .byClipping
        cancelBtn.target = self
        cancelBtn.action = #selector(cancelClicked(_:))
        okBtn.target = self
        okBtn.action = #selector(okClicked(_:))

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("column"))
        column.width = 700
        column.minWidth = 40
        column.maxWidth = 1000
        outlineView.addTableColumn(column)
        outlineView.outlineTableColumn = column
        outlineView.headerView = nil
        outlineView.rowHeight = 46
        outlineView.intercellSpacing = NSSize(width: 3, height: 2)
        outlineView.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        outlineView.allowsMultipleSelection = false
        outlineView.floatsGroupRows = false
        outlineView.indentationMarkerFollowsCell = false
        outlineView.autoresizingMask = [.width, .height]
        outlineView.dataSource = self
        outlineView.delegate = self
        scrollView.borderType = .noBorder
        scrollView.autohidesScrollers = true
        scrollView.documentView = outlineView

        [appIcon, appName, lastUsed, totalSize, topLine, bottomLine, checkAll, selectAll, cancelBtn, okBtn, scrollView].forEach(view.addSubview)
        self.view = view
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        lastUsed.stringValue = UNString("McUninstallDetailViewController_initViewText_lastUsed_1")
        selectAll.stringValue = UNString("McUninstallDetailViewController_initViewText_selectAll_2")
        cancelBtn.title = UNString("McUninstallDetailViewController_initViewText_cancelBtn_3")
        okBtn.title = UNString("McUninstallDetailViewController_initViewText_okBtn_4")
        KXToolUI.banner(in: view, top: 44, height: 88, starX: 0)
        KXToolUI.panel(scrollView)
        KXToolUI.style(okBtn)
        // Built for the 780 × 482 window: centre it across the tool and let the file list take the extra height.
        let top: NSView.AutoresizingMask = [.minXMargin, .maxXMargin, .minYMargin]
        [appIcon, appName, lastUsed, totalSize, topLine].forEach { $0.autoresizingMask = top }
        scrollView.autoresizingMask = [.minXMargin, .maxXMargin, .height]
        [bottomLine, checkAll, selectAll, cancelBtn, okBtn].forEach { $0.autoresizingMask = [.minXMargin, .maxXMargin] }
        KXToolPage.fit(view, raise: 44 - KXToolPage.top)

        appName.textColor = KXAppThemeHelper.getTitleColor()
        lastUsed.textColor = NSColor(hex: 0x94979B)
        totalSize.textColor = KXAppThemeHelper.getTitleColor()
        selectAll.textColor = NSColor(hex: 0x7e7e7e)
        outlineView.target = self
        outlineView.action = #selector(clickOutlineView(_:))
        outlineView.hiddenMoveButton()
        outlineView.backgroundColor = KXAppThemeHelper.getMainBgColor()
        outlineView.style = .fullWidth
        scrollView.verticalScroller = MMScroller()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
    }

    override func viewWillLayout() {
        super.viewWillLayout()
        KXAppThemeHelper.setDivideLineColorFor(topLine)
        KXAppThemeHelper.setDivideLineColorFor(bottomLine)
    }

    @objc private func cancelClicked(_ sender: Any?) {
        (view.kxToolController as? UNToolController)?.showUninstallListView()
    }

    @objc private func okClicked(_ sender: Any?) {
        guard let soft else { return }
        (view.kxToolController as? UNToolController)?.uninstallSoft(soft)
    }

    // MARK: NSOutlineView

    func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat { item is UNFileGroup ? 46 : 36 }

    func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? { UNOutlineRowView() }

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        if item == nil { return soft?.validFileItemGroup.count ?? 0 }
        return (item as? UNFileGroup)?.filePaths.count ?? 0
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        if item == nil { return soft?.validFileItemGroup[index] as Any }
        return (item as? UNFileGroup)?.filePaths[index] as Any
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool { item is UNFileGroup }

    func outlineView(_ outlineView: NSOutlineView, objectValueFor tableColumn: NSTableColumn?, byItem item: Any?) -> Any? { item }

    func outlineView(_ outlineView: NSOutlineView, isGroupItem item: Any) -> Bool { false }

    func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool { !(item is UNFileGroup) }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        if let group = item as? UNFileGroup {
            let id = NSUserInterfaceItemIdentifier("groupCell")
            let cell = outlineView.makeView(withIdentifier: id, owner: self) as? UNDetailGroupCellView ?? {
                let created = UNDetailGroupCellView(frame: .zero)
                created.identifier = id
                return created
            }()
            cell.groupName.textColor = NSColor(hex: 0x94979B)
            cell.groupName.stringValue = UNFileItem.typeName(group.fileType)
            cell.checkButton.state = group.selectedState
            cell.checkButton.target = self
            cell.checkButton.action = #selector(checkClick(_:))
            return cell
        }
        guard let fileItem = item as? UNFileItem else { return nil }
        let id = NSUserInterfaceItemIdentifier("itemCell")
        let cell = outlineView.makeView(withIdentifier: id, owner: self) as? UNDetailItemCellView ?? {
            let created = UNDetailItemCellView(frame: .zero)
            created.identifier = id
            return created
        }()
        cell.textFileName.textColor = KXAppThemeHelper.getTitleColor()
        cell.textSize.textColor = KXAppThemeHelper.getTitleColor()
        cell.textVersion.textColor = NSColor(hex: 0x94979B)
        cell.textFileName.stringValue = fileItem.name
        cell.textSize.stringValue = String.stringFromDiskSize(UInt64(max(fileItem.size, 0)))
        cell.icon.image = fileItem.icon
        cell.btnShowFinder.isHidden = true
        cell.pathBarView.isHidden = true
        cell.textSize.isHidden = false
        if UNFileItem.needShowPath(fileItem) {
            cell.pathBarView.path = fileItem.path
            cell.needShowPath = true
        } else {
            cell.textSize.isHidden = true
            cell.needShowPath = false
        }
        cell.checkButton.state = fileItem.isSelected ? .on : .off
        cell.path = fileItem.path
        cell.checkButton.target = self
        cell.checkButton.action = #selector(checkClick(_:))
        if fileItem.type == .bundle {
            cell.textVersion.isHidden = false
            // Some bundles (python…) have no Info.plist version.
            cell.textVersion.stringValue = UNSoftwareHelp.versionOfBundle(atPath: fileItem.path) ?? UNString("String_UnKnown")
            cell.textVersion.wantsLayer = true
            cell.textVersion.isBordered = true
            cell.textVersion.layer?.borderColor = NSColor(hex: 0xd8d8d8).cgColor
            cell.textVersion.layer?.borderWidth = 1
            cell.textVersion.alignment = .center
        } else {
            cell.textVersion.isHidden = true
        }
        cell.layoutFor(type: fileItem.type)
        return cell
    }

    @objc private func clickOutlineView(_ sender: Any?) {
        let row = outlineView.clickedRow
        guard row >= 0, let group = outlineView.item(atRow: row) as? UNFileGroup else { return }
        if outlineView.isItemExpanded(group) { outlineView.animator().collapseItem(group) } else { outlineView.animator().expandItem(group) }
    }

    @objc private func checkClick(_ sender: NSButton) {
        let row = outlineView.row(for: sender)
        guard row >= 0 else { return }
        let item = outlineView.item(atRow: row)
        if let fileItem = item as? UNFileItem {
            fileItem.isSelected.toggle()
            outlineView.reloadItem(fileItem)
            outlineView.reloadItem(outlineView.parent(forItem: fileItem))
        } else if let group = item as? UNFileGroup {
            let select = group.selectedState == .off
            group.filePaths.forEach { $0.isSelected = select }
            outlineView.reloadData()
        }
        updateCheckAllBtn()
        updateOkBtnState()
    }

    private var isAllItemCheck: Bool {
        (soft?.fileItemGroup ?? []).allSatisfy { $0.filePaths.isEmpty || $0.selectedState == .on }
    }

    private var isAllItemUnCheck: Bool {
        (soft?.fileItemGroup ?? []).allSatisfy { $0.filePaths.isEmpty || $0.selectedState == .off }
    }

    private func updateOkBtnState() { okBtn.isEnabled = !isAllItemUnCheck }

    private func updateCheckAllBtn() { checkAll.state = isAllItemCheck ? .on : .off }

    @objc private func checkAllClicked(_ sender: Any?) {
        let on = checkAll.state == .on
        soft?.fileItemGroup.forEach { $0.filePaths.forEach { $0.isSelected = on } }
        outlineView.reloadData()
        updateOkBtnState()
    }
}

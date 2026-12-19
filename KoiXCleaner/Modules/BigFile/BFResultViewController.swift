// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of KXResultViewController (+ KXResultViewController.xib): grouped result outline with
/// type filters, check boxes and an optional preview pane.
final class BFResultViewController: BFBaseViewController, NSOutlineViewDataSource, NSOutlineViewDelegate, BFRowViewDelegate {
    private let table = "BigFile"
    private static let filterColorNoSel = 0x94979b

    private var resultAllArray: [BFLargeOldResultItem] = []
    private var resultArray: [AnyObject] = []
    private var selectedItem: BFLargeOldResultItem?
    private var filterBtnSelected: NSButton?
    private var previewing = false
    private var loading = false
    private var filePreviewView: KXFilePreviewView!

    private var resultView: NSView!
    private var totalSizeText: NSTextField!
    private var selectedSizeText: NSTextField!
    private var cleanBtn: KXRectangleButton!
    private var backBtn: KXBorderButton!
    private var titleView: NSView!
    private var filterButtons: [NSButton] = []
    private var previewBtn: COSwitch!
    private var outlineScrollView: MMScrollView!
    private var outlineView: NSOutlineView!
    private var previewFrame: NSView!
    private var previewContainer: NSView!
    private var previewItemName: NSTextField!
    private var previewItemSize: NSTextField!
    private var previewItemPath: KXPathBarView!
    private var topLineView: NSView!
    private var bottomLineView: NSView!
    private var previewLineView: NSView!
    private var noFileView: NSView!
    private var noFileDescLabel: NSTextField!
    private var previewDescText: NSTextField!

    var isPreviewing: Bool { previewing }

    // MARK: view

    override func loadView() {
        let view = NSView(frame: NSRect(origin: .zero, size: KXToolPage.size))
        self.view = view
        // Laid out for the 780 × 482 window, then fitted to the tool in viewDidLoad.
        resultView = NSView(frame: NSRect(x: 0, y: 0, width: 780, height: 482))
        resultView.autoresizingMask = [.maxXMargin, .minYMargin]
        view.addSubview(resultView)
        let fixed: NSView.AutoresizingMask = [.maxXMargin, .minYMargin]

        let icon = NSImageView(frame: NSRect(x: 48, y: 380, width: 72, height: 72))
        icon.image = NSImage(named: "big_file_icon_small")
        icon.imageScaling = .scaleProportionallyDown
        icon.autoresizingMask = fixed
        resultView.addSubview(icon)

        totalSizeText = BFMakeLabel(NSRect(x: 134, y: 410, width: 227, height: 33), "", font: .systemFont(ofSize: 24),
                                    color: NSColor(calibratedWhite: 0.2, alpha: 1))
        resultView.addSubview(totalSizeText)

        backBtn = KXBorderButton(frame: NSRect(x: 370, y: 416, width: 60, height: 24))
        backBtn.title = KXL("KXResultViewController_initViewText_backBtn_1", table)
        backBtn.target = self
        backBtn.action = #selector(backAction(_:))
        resultView.addSubview(backBtn)

        selectedSizeText = BFMakeLabel(NSRect(x: 134, y: 387, width: 404, height: 20), "", font: .systemFont(ofSize: 14),
                                       color: NSColor(hex: 0x94979B))
        resultView.addSubview(selectedSizeText)

        cleanBtn = KXRectangleButton(frame: NSRect(x: 600, y: 393, width: 148, height: 48))
        cleanBtn.focusRingType = .none
        cleanBtn.bezelStyle = .shadowlessSquare
        cleanBtn.imagePosition = .imageOverlaps
        cleanBtn.font = .systemFont(ofSize: 20)
        cleanBtn.title = KXL("KXResultViewController_initViewText_cleanBtn_10", table)
        cleanBtn.target = self
        cleanBtn.action = #selector(cleanAction(_:))
        cleanBtn.autoresizingMask = fixed
        resultView.addSubview(cleanBtn)

        topLineView = NSView(frame: NSRect(x: 38, y: 373, width: 710, height: 1))
        topLineView.autoresizingMask = fixed
        resultView.addSubview(topLineView)

        titleView = NSView(frame: NSRect(x: 0, y: 332, width: 780, height: 40))
        titleView.autoresizingMask = fixed
        resultView.addSubview(titleView)
        let filterKeys = ["KXResultViewController_initViewText_filterBtnAll_2", "KXResultViewController_initViewText_filterBtnMusic_3",
                          "KXResultViewController_initViewText_filterBtnVideo_4", "KXResultViewController_initViewText_filterBtnDocument_5",
                          "KXResultViewController_initViewText_filterBtnInstall_6", "KXResultViewController_initViewText_filterBtnOther_7"]
        let filterTags: [KXFileTypeEnum] = [.all, .music, .video, .document, .install, [.other, .archive, .folder, .picture]]
        var previous: NSButton?
        for (key, type) in zip(filterKeys, filterTags) {
            let button = NSButton(frame: .zero)
            button.setButtonType(.momentaryPushIn)
            button.bezelStyle = .rounded
            button.isBordered = false
            button.alignment = .left
            button.font = .systemFont(ofSize: 14)
            button.title = KXL(key, table)
            button.tag = type.rawValue
            button.target = self
            button.action = #selector(filterAction(_:))
            button.translatesAutoresizingMaskIntoConstraints = false
            titleView.addSubview(button)
            NSLayoutConstraint.activate([
                button.leftAnchor.constraint(equalTo: previous?.rightAnchor ?? titleView.leftAnchor, constant: previous == nil ? 38 : 36),
                button.centerYAnchor.constraint(equalTo: titleView.centerYAnchor),
            ])
            filterButtons.append(button)
            previous = button
        }
        previewDescText = BFMakeLabel(NSRect(x: 655, y: 12, width: 54, height: 16),
                                      KXL("KXResultViewController_initViewText_previewDescText_8", table),
                                      font: NSFontHelper.getLightSystemFont(12), color: NSColor(hex: 0x94979B))
        titleView.addSubview(previewDescText)
        previewBtn = COSwitch(frame: NSRect(x: 714, y: 11, width: 33, height: 17))
        previewBtn.autoresizingMask = fixed
        titleView.addSubview(previewBtn)

        bottomLineView = NSView(frame: NSRect(x: 38, y: 331, width: 710, height: 1))
        bottomLineView.autoresizingMask = fixed
        resultView.addSubview(bottomLineView)

        outlineScrollView = MMScrollView(frame: NSRect(x: 0, y: 0, width: 780, height: 331))
        outlineScrollView.borderType = .noBorder
        outlineScrollView.drawsBackground = false
        outlineScrollView.autoresizingMask = fixed
        outlineView = NSOutlineView(frame: NSRect(x: 0, y: 0, width: 780, height: 331))
        outlineView.headerView = nil
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("kzW-zT-UWO"))
        column.width = 777
        column.minWidth = 40
        column.maxWidth = 1000
        outlineView.addTableColumn(column)
        outlineView.outlineTableColumn = column
        outlineView.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        outlineView.allowsMultipleSelection = false
        outlineView.rowHeight = 60
        outlineView.indentationPerLevel = 16
        outlineView.intercellSpacing = NSSize(width: 3, height: 2)
        outlineView.dataSource = self
        outlineView.delegate = self
        outlineScrollView.documentView = outlineView
        resultView.addSubview(outlineScrollView)

        previewFrame = NSView(frame: NSRect(x: 360, y: 0, width: 400, height: 331))
        previewFrame.autoresizingMask = fixed
        resultView.addSubview(previewFrame)
        previewLineView = NSView(frame: NSRect(x: 0, y: 10, width: 1, height: 321))
        previewLineView.autoresizingMask = fixed
        previewFrame.addSubview(previewLineView)
        previewContainer = NSView(frame: NSRect(x: 10, y: 99, width: 375, height: 232))
        previewContainer.autoresizingMask = fixed
        previewFrame.addSubview(previewContainer)
        previewItemName = BFMakeLabel(NSRect(x: 12, y: 68, width: 280, height: 18), "", font: .systemFont(ofSize: 14),
                                      color: NSColor(hex: 0x515151), lineBreak: .byTruncatingMiddle)
        previewFrame.addSubview(previewItemName)
        previewItemSize = BFMakeLabel(NSRect(x: 315, y: 68, width: 70, height: 18), "", font: .systemFont(ofSize: 14),
                                      color: NSColor(hex: 0x515151), alignment: .right)
        previewFrame.addSubview(previewItemSize)
        previewItemPath = KXPathBarView(frame: NSRect(x: 12, y: 38, width: 350, height: 20))
        previewItemPath.autoresizingMask = fixed
        previewFrame.addSubview(previewItemPath)
        let reveal = NSButton(frame: NSRect(x: 369, y: 39, width: 16, height: 16))
        reveal.image = NSImage(named: "BF_reveal_finder")
        reveal.imageScaling = .scaleProportionallyDown
        reveal.imagePosition = .imageOnly
        reveal.bezelStyle = .shadowlessSquare
        reveal.isBordered = false
        reveal.target = self
        reveal.action = #selector(showInFinderPreviewAction(_:))
        reveal.autoresizingMask = fixed
        previewFrame.addSubview(reveal)

        noFileView = NSView(frame: NSRect(x: 0, y: 0, width: 780, height: 331))
        noFileView.autoresizingMask = fixed
        resultView.addSubview(noFileView)
        let noFileImage = NSImageView(frame: NSRect(x: 318, y: 138, width: 144, height: 144))
        noFileImage.image = NSImage(named: "icon_no_file")
        noFileImage.imageScaling = .scaleProportionallyDown
        noFileImage.autoresizingMask = fixed
        noFileView.addSubview(noFileImage)
        // Centred on the xib label (320, 102, 139 × 16) but wide enough for English.
        noFileDescLabel = BFMakeLabel(NSRect(x: 190, y: 102, width: 400, height: 16),
                                      KXL("KXResultViewController_initViewText_noFileDescLabel_9", table),
                                      font: NSFontHelper.getLightSystemFont(12), color: NSColor(hex: 0x94979B), alignment: .center)
        noFileView.addSubview(noFileDescLabel)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupViews()
        outlineView.headerView = nil
        outlineView.target = self
        outlineView.action = #selector(clickOutlineView)

        // totalSizeText sits 35 pt above the selected text (4 pt further left in English).
        totalSizeText.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            totalSizeText.topAnchor.constraint(equalTo: selectedSizeText.topAnchor, constant: -35),
            totalSizeText.leftAnchor.constraint(equalTo: selectedSizeText.leftAnchor, constant: KXLanguage.isChinese ? 0 : -4),
        ])
        setTitleColorForTextField(totalSizeText)

        setupPreview()
        filterBtnSelected = filterButtons.first

        previewBtn.onValueChanged = { [weak self] button in
            self?.previewAction(button)
        }
        topLineView.wantsLayer = true
        bottomLineView.wantsLayer = true
        bottomLineView.layer?.backgroundColor = NSColor(hex: 0xEDEDED).cgColor
        previewLineView.wantsLayer = true
        previewLineView.layer?.backgroundColor = NSColor(hex: 0xEDEDED).cgColor
        noFileView.isHidden = true
        backBtn.focusRingType = .none
        previewItemPath.rightAlignment = false
        backBtn.font = NSFontHelper.getLightSystemFont(12)
        selectedSizeText.font = NSFontHelper.getLightSystemFont(14)
        noFileDescLabel.font = NSFontHelper.getLightSystemFont(12)
        previewDescText.font = NSFontHelper.getLightSystemFont(12)
        for (i, button) in filterButtons.enumerated() {
            filterBtnSetFont(button, font: i == 0 ? NSFontHelper.getRegularSystemFont(14) : NSFontHelper.getLightSystemFont(14),
                             color: colorWithSelect(i == 0))
        }

        outlineScrollView.verticalScroller = MMScroller()
        outlineScrollView.hasHorizontalScroller = false
        outlineScrollView.hasVerticalScroller = true
        outlineView.backgroundColor = KXAppThemeHelper.getMainBgColor()

        let host = resultView!
        for child in host.subviews where child is NSImageView && child.frame.minY > host.bounds.height - 115 {
            child.isHidden = true
        }
        KXToolUI.banner(in: host, top: 35, height: 73, starX: 58)
        KXToolUI.style(cleanBtn)
        KXToolUI.panel(outlineScrollView)
        fitToTool()
    }

    /// The header keeps to the top (the Clean button and preview switch to the right) and the
    /// list and preview take the extra room.
    private func fitToTool() {
        cleanBtn.autoresizingMask = [.minXMargin, .minYMargin]
        [topLineView, titleView, bottomLineView].forEach { $0.autoresizingMask = [.width, .minYMargin] }
        previewDescText.autoresizingMask = [.minXMargin, .minYMargin]
        previewBtn.autoresizingMask = [.minXMargin, .minYMargin]
        outlineScrollView.autoresizingMask = [.width, .height]
        previewFrame.autoresizingMask = [.minXMargin, .height]
        previewLineView.autoresizingMask = [.height]
        previewContainer.autoresizingMask = [.height]
        for child in previewFrame.subviews where child !== previewLineView && child !== previewContainer {
            child.autoresizingMask = [.maxXMargin]
        }
        noFileView.autoresizingMask = [.width, .height]
        noFileView.subviews.forEach { $0.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin, .maxYMargin] }
        KXToolPage.fit(resultView, raise: 35 - KXToolPage.top)
        // Inset the list and preview to line up with the header banner.
        let width = resultView.bounds.width
        for list in [outlineScrollView!, noFileView!] {
            list.frame = NSRect(x: Self.inset, y: Self.inset, width: width - 2 * Self.inset, height: list.frame.maxY - Self.inset)
        }
        previewFrame.frame = NSRect(x: previewFrame.frame.minX, y: Self.inset,
                                    width: previewFrame.frame.width, height: previewFrame.frame.maxY - Self.inset)
    }

    /// Margin of the list and preview, matching the header banner.
    private static let inset: CGFloat = 20

    /// Port of `-setupViews`: back button right of the total size text.
    private func setupViews() {
        backBtn.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            backBtn.leftAnchor.constraint(equalTo: totalSizeText.rightAnchor, constant: 20),
            backBtn.centerYAnchor.constraint(equalTo: totalSizeText.centerYAnchor),
            backBtn.widthAnchor.constraint(equalToConstant: 60),
            backBtn.heightAnchor.constraint(equalToConstant: 24),
        ])
    }

    override func viewWillLayout() {
        super.viewWillLayout()
        KXAppThemeHelper.setDivideLineColorFor(topLineView)
        KXAppThemeHelper.setDivideLineColorFor(bottomLineView)
        KXAppThemeHelper.setDivideLineColorFor(previewLineView)
        KXAppThemeHelper.setLayerBackgroundWithMainBgColorFor(noFileView)
    }

    private func colorWithSelect(_ isSelect: Bool) -> NSColor {
        isSelect ? (NSColor(named: "title_color") ?? NSColor(hex: 0x087ff0)) : NSColor(hex: Self.filterColorNoSel)
    }

    private func setupPreview() {
        filePreviewView = KXFilePreviewView(frame: previewContainer.bounds)
        previewContainer.addSubview(filePreviewView)
        filePreviewView.autoresizingMask = [.height, .width]
        previewFrame.isHidden = true
    }

    private func privateReloadDataView(_ type: KXFileTypeEnum, orderType: BFResultOrder) {
        loading = true
        BFLargeOldManager.sharedManager().resultWithFilter(type, order: orderType) { [weak self] array, allArray in
            // A fresh display list built for this call; only the main queue uses it from here on.
            nonisolated(unsafe) let array = array
            DispatchQueue.main.async {
                guard let self else { return }
                self.resultArray = array
                self.resultAllArray = allArray
                if array.isEmpty {
                    self.selectedItem = nil
                    self.noFileView.isHidden = false
                } else {
                    self.noFileView.isHidden = true
                    if let root = array[0] as? BFLargeOldResultRoot {
                        self.selectedItem = root.subItemArray.first
                    } else {
                        self.selectedItem = array[0] as? BFLargeOldResultItem
                    }
                }
                self.showSelectedItemInfo(self.selectedItem)
                self.outlineView.reloadData()
                self.refreshDeleteStatus()
                self.outlineView.expandItem(nil, expandChildren: true)
                self.loading = false
            }
        }
    }

    func reloadDataView() {
        resultArray = []
        outlineView.reloadData()
        privateReloadDataView(KXFileTypeEnum(rawValue: filterBtnSelected?.tag ?? -1), orderType: .size)
    }

    private func refreshDeleteStatus() {
        var totalSize: UInt64 = 0
        var count = 0
        var removeSize: UInt64 = 0
        for item in resultAllArray {
            totalSize += item.fileSize
            if item.isSelected {
                count += 1
                removeSize += item.fileSize
            }
        }
        if count > 0 {
            let countStr = "\(count)"
            let sizeStr = String.stringFromDiskSize(removeSize)
            let totalStr = KXLF("KXResultViewController__refreshDeleteStatus_NSString_1", table, countStr, sizeStr)
            let attributed = NSMutableAttributedString(string: totalStr, attributes: [
                .font: NSFontHelper.getLightSystemFont(14), .foregroundColor: NSColor(hex: 0x94979B),
            ])
            let ns = totalStr as NSString
            attributed.addAttribute(.foregroundColor, value: NSColor(hex: 0x087ff0), range: ns.range(of: sizeStr))
            attributed.addAttribute(.foregroundColor, value: NSColor(hex: 0x087ff0), range: ns.range(of: countStr))
            selectedSizeText.attributedStringValue = attributed
            cleanBtn.isEnabled = true
        } else {
            selectedSizeText.stringValue = KXL("KXResultViewController__refreshDeleteStatus_selectedSizeText_2", table)
            cleanBtn.isEnabled = false
        }
        totalSizeText.stringValue = KXLF("KXResultViewController__refreshDeleteStatus_NSString_3", table,
                                         String.stringFromDiskSize(totalSize))
    }

    private func showSelectedItemInfo(_ item: BFLargeOldResultItem?) {
        guard let item, previewing else {
            previewFrame.isHidden = true
            filePreviewView.clearPreview()
            return
        }
        previewFrame.isHidden = false
        selectedItem = item
        previewItemName.stringValue = FileManager.default.displayName(atPath: item.filePath)
        setTitleColorForTextField(previewItemName)
        previewItemPath.path = item.filePath
        previewItemSize.stringValue = String.stringFromDiskSize(item.fileSize)
        setTitleColorForTextField(previewItemSize)
        filePreviewView.showPreviewForFilePath(item.filePath)
    }

    // MARK: NSOutlineView

    func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat {
        item is BFLargeOldResultRoot ? 60 : 40
    }

    func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
        let rowView = BFResultTableRowView(frame: .zero)
        rowView.rowViewDelegate = self
        return rowView
    }

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        guard let item else { return resultArray.count }
        return (item as? BFLargeOldResultRoot)?.subItemArray.count ?? 0
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        guard let item else { return resultArray[index] }
        return (item as! BFLargeOldResultRoot).subItemArray[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        item is BFLargeOldResultRoot
    }

    func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool {
        previewing && !(item is BFLargeOldResultRoot)
    }

    func outlineView(_ outlineView: NSOutlineView, objectValueFor tableColumn: NSTableColumn?, byItem item: Any?) -> Any? {
        item
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        let cellView: NSTableCellView
        if item is BFLargeOldResultRoot {
            cellView = outlineView.makeView(withIdentifier: BFRootCellView.identifier, owner: self) as? BFRootCellView
                ?? BFRootCellView(frame: .zero)
        } else {
            cellView = outlineView.makeView(withIdentifier: BFSubItemCellView.identifier, owner: self) as? BFSubItemCellView
                ?? BFSubItemCellView(frame: .zero)
        }
        refreshOutlineViewResult(item, cellView: cellView)
        return cellView
    }

    private func refreshOutlineViewResult(_ item: Any, cellView: NSTableCellView?) {
        if let root = item as? BFLargeOldResultRoot {
            (cellView as? BFRootCellView)?.setCellData(root)
        } else if let resultItem = item as? BFLargeOldResultItem, let subCell = cellView as? BFSubItemCellView {
            subCell.setCellData(resultItem)
            if resultItem === selectedItem && previewing {
                let row = outlineView.row(forItem: resultItem)
                if row >= 0 { outlineView.rowView(atRow: row, makeIfNecessary: false)?.isSelected = true }
            }
            subCell.checkButton.target = self
            subCell.checkButton.action = #selector(chooseSubItemAction(_:))
        }
    }

    @objc private func clickOutlineView() {
        let idx = outlineView.clickedRow
        guard idx >= 0, let item = outlineView.item(atRow: idx) else { return }
        if item is BFLargeOldResultRoot {
            if outlineView.isItemExpanded(item) {
                outlineView.animator().collapseItem(item)
            } else {
                outlineView.animator().expandItem(item)
            }
        } else if let resultItem = item as? BFLargeOldResultItem {
            showSelectedItemInfo(resultItem)
        }
    }

    // MARK: user action

    @objc private func backAction(_ sender: Any?) {
        bfTool?.showMainView()
    }

    @objc private func cleanAction(_ sender: Any?) {
        let needRemoveArray = BFLargeOldManager.sharedManager().needRemoveItem()
        if needRemoveArray.isEmpty || loading { return }
        bfTool?.showCleanView()
    }

    @objc private func chooseSubItemAction(_ sender: NSView) {
        let row = outlineView.row(for: sender)
        guard row >= 0, let item = outlineView.item(atRow: row) as? BFLargeOldResultItem, !loading else { return }
        item.isSelected.toggle()
        refreshDeleteStatus()
        if let rootItem = outlineView.parent(forItem: item) {
            let rootRow = outlineView.row(forItem: rootItem)
            if rootRow >= 0, let rowView = outlineView.rowView(atRow: rootRow, makeIfNecessary: false) {
                refreshOutlineViewResult(rootItem, cellView: rowView.numberOfColumns > 0 ? rowView.view(atColumn: 0) as? NSTableCellView : nil)
            }
        }
    }

    private func previewAction(_ switchBtn: COSwitch) {
        if switchBtn.isOn {
            // `previewing` must change before the frame so the row views place the triangle right.
            previewing = true
            var frame = outlineScrollView.frame
            frame.size.width = previewFrame.frame.minX - Self.inset
            outlineScrollView.frame = frame
            // Select the first visible file row; expand the first group when none is visible.
            let range = outlineView.rows(in: outlineView.visibleRect)
            var noExpand = true
            for i in 0..<range.length {
                if let item = outlineView.item(atRow: i + range.location) as? BFLargeOldResultItem {
                    selectedItem = item
                    outlineView.rowView(atRow: i + range.location, makeIfNecessary: false)?.isSelected = true
                    noExpand = false
                    break
                }
            }
            if noExpand && range.length > 0 {
                let item = outlineView.item(atRow: range.location)
                outlineView.expandItem(item)
                outlineView.rowView(atRow: range.location + 1, makeIfNecessary: false)?.isSelected = true
            }
            showSelectedItemInfo(selectedItem)
        } else {
            previewing = false
            var frame = outlineScrollView.frame
            frame.size.width = resultView.bounds.width - 2 * Self.inset
            outlineScrollView.frame = frame
            previewFrame.isHidden = true
            filePreviewView.clearPreview()
            if let selectedItem {
                let row = outlineView.row(forItem: selectedItem)
                if row >= 0 { outlineView.rowView(atRow: row, makeIfNecessary: false)?.isSelected = false }
            }
        }
    }

    @objc private func filterAction(_ sender: NSButton) {
        if let filterBtnSelected {
            filterBtnSetFont(filterBtnSelected, font: NSFontHelper.getLightSystemFont(14), color: colorWithSelect(false))
        }
        filterBtnSelected = sender
        filterBtnSetFont(sender, font: NSFontHelper.getRegularSystemFont(14), color: colorWithSelect(true))
        privateReloadDataView(KXFileTypeEnum(rawValue: sender.tag), orderType: .size)
    }

    private func filterBtnSetFont(_ btn: NSButton, font: NSFont, color: NSColor) {
        btn.attributedTitle = NSAttributedString(string: btn.attributedTitle.string,
                                                 attributes: [.font: font, .foregroundColor: color])
    }

    @objc private func showInFinderPreviewAction(_ sender: Any?) {
        guard let selectedItem else { return }
        NSWorkspace.shared.selectFile(selectedItem.filePath,
                                      inFileViewerRootedAtPath: (selectedItem.filePath as NSString).deletingLastPathComponent)
    }
}

// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of KXDuplicateScanResultViewController: result outline with category filters,
/// smart selection, preview mode, check boxes and the clean button.
final class DFScanResultViewController: DFBaseViewController, NSTableViewDelegate, NSTableViewDataSource,
    NSOutlineViewDataSource, NSOutlineViewDelegate, DFExpandItemDelegate, DFCheckBoxUpdateDelegate {
    private let table = "Duplicate"
    private static let filterColorNoSel = 0x94979b
    private static let smartScanAlertShownKey = "duplicate_smart_scan_alert_show"

    var resultArray: [DFDuplicateBatch] = []
    /// Subset of `resultArray` for the selected category.
    private var currentItemArray: [DFDuplicateBatch] = []

    private var selectedDuplicateFile: DFDuplicateFile?
    private var selectedDuplicateBatch: DFDuplicateBatch?
    private var categoryArray: [String] = []
    private var clickTextViewArray: [NSButton] = []
    private var collapseItemSet: [DFDuplicateBatch] = []
    private var manualClickCollapseButton = false
    private var filterCategoryBtn: NSButton?
    private var previewFileNameLabel: NSTextField!
    private var previewFileSizeLabel: NSTextField!
    private let iconImageView = NSImageView()

    private let fileOutlineView = DFExpandOutlineView()
    private let outlineScrollView = MMScrollView()
    private let previewTableView = NSTableView()
    private var descTextField: NSTextField!
    private let topLineView = NSView()
    private let bottomLineView = NSView()
    private var cleanBtn: NSButton!
    private var previewView: KXFilePreviewView?
    private let previewContainer = NSView()
    private let outlineSplitLineView = NSView()
    private let noDataAlertView = NSView()
    private var showPreview = true
    private var autoSelect = true
    private var outlineConstraints: [NSLayoutConstraint] = []
    private var previewViewConstraints: [NSLayoutConstraint] = []

    /// Top of the header banner (35 in the tool window, below its title row).
    private static let headerTop = KXToolPage.top
    /// Margin of the list and preview, matching the header banner.
    private static let inset: CGFloat = 20

    override func loadView() {
        view = NSView(frame: NSRect(origin: .zero, size: KXToolPage.size))
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        currentItemArray = resultArray
        initView()
        updatePreviewState()
        updateAutoSelected()
        updateTitleSelectInfo()
    }

    private func pin(_ subview: NSView, in host: NSView? = nil, _ constraints: [NSLayoutConstraint]) {
        subview.translatesAutoresizingMaskIntoConstraints = false
        if subview.superview == nil { (host ?? view).addSubview(subview) }
        NSLayoutConstraint.activate(constraints)
    }

    private func initView() {
        setupTitleViews()
        setupCategoryViews()
        setupOutlineView()
        setupPreview()
        setupAlertView()
        let host = view
        for child in host.subviews where child is NSImageView && child.frame.minY > host.bounds.height - 115 {
            child.isHidden = true
        }
        KXToolUI.banner(in: host, top: Self.headerTop, height: 73, starX: 58)
        KXToolUI.style(cleanBtn)
        KXToolUI.panel(outlineScrollView)
        iconImageView.isHidden = true
    }

    private func setupTitleViews() {
        iconImageView.image = NSImage(named: "duplicate_small")
        iconImageView.imageScaling = .scaleProportionallyUpOrDown
        view.addSubview(iconImageView)

        let titleTextField = KXViewHelper.createNormalLabel(24, fontColor: KXAppThemeHelper.getTitleColor())
        titleTextField.stringValue = KXLF("KXDuplicateResultViewController_setupTitleViews_NSString_1", table,
                                          calculateTotalDuplicateFilesSize())
        view.addSubview(titleTextField)

        descTextField = KXViewHelper.createNormalLabel(14, fontColor: NSColor(hex: 0x94979B))
        descTextField.font = NSFontHelper.getLightSystemFont(14)
        descTextField.stringValue = KXL("KXDuplicateResultViewController_setupTitleViews_descTextField_2", table)
        view.addSubview(descTextField)

        let backBtn = KXBorderButton()
        backBtn.title = KXL("KXDuplicateResultViewController_setupTitleViews_backBtn_3", table)
        backBtn.font = .systemFont(ofSize: 12)
        backBtn.target = self
        backBtn.action = #selector(clickBackBtn)
        view.addSubview(backBtn)

        cleanBtn = KXViewHelper.createNormalGreenButton(20, title: KXL("KXDuplicateResultViewController_setupTitleViews_1553072147_4", table))
        cleanBtn.target = self
        cleanBtn.action = #selector(clickCleanBtn)
        cleanBtn.isEnabled = false
        view.addSubview(cleanBtn)

        pin(iconImageView, [
            iconImageView.widthAnchor.constraint(equalToConstant: 66),
            iconImageView.heightAnchor.constraint(equalToConstant: 66),
            iconImageView.leftAnchor.constraint(equalTo: view.leftAnchor, constant: 44),
            iconImageView.topAnchor.constraint(equalTo: view.topAnchor, constant: Self.headerTop),
        ])
        pin(titleTextField, [
            titleTextField.bottomAnchor.constraint(equalTo: view.topAnchor, constant: Self.headerTop + 32),
            titleTextField.leftAnchor.constraint(equalTo: iconImageView.rightAnchor, constant: 20),
        ])
        pin(descTextField, [
            descTextField.leftAnchor.constraint(equalTo: titleTextField.leftAnchor),
            descTextField.topAnchor.constraint(equalTo: titleTextField.bottomAnchor, constant: 2),
        ])
        pin(backBtn, [
            backBtn.widthAnchor.constraint(equalToConstant: 60),
            backBtn.heightAnchor.constraint(equalToConstant: 24),
            backBtn.leftAnchor.constraint(equalTo: titleTextField.rightAnchor, constant: 20),
            backBtn.centerYAnchor.constraint(equalTo: titleTextField.centerYAnchor),
        ])
        pin(cleanBtn, [
            cleanBtn.rightAnchor.constraint(equalTo: view.rightAnchor, constant: -31),
            cleanBtn.topAnchor.constraint(equalTo: view.topAnchor, constant: Self.headerTop + 6),
            cleanBtn.widthAnchor.constraint(equalToConstant: 148),
            cleanBtn.heightAnchor.constraint(equalToConstant: 48),
        ])
    }

    private func setupCategoryViews() {
        pin(topLineView, [
            topLineView.leftAnchor.constraint(equalTo: view.leftAnchor, constant: 38),
            topLineView.rightAnchor.constraint(equalTo: view.rightAnchor, constant: -32),
            topLineView.heightAnchor.constraint(equalToConstant: 1),
            topLineView.topAnchor.constraint(equalTo: view.topAnchor, constant: Self.headerTop + 73),
        ])

        categoryArray = [
            KXL("KXDuplicateResultViewController_setupCategoryViews_1553072448_1", table),
            KXL("KXDuplicateResultViewController_setupCategoryViews_1553072448_2", table),
            KXL("KXDuplicateResultViewController_setupCategoryViews_1553072448_3", table),
            KXL("KXDuplicateResultViewController_setupCategoryViews_1553072448_4", table),
            KXL("KXDuplicateResultViewController_setupCategoryViews_1553072591_1", table),
            KXL("KXDuplicateResultViewController_setupCategoryViews_1553072147_1", table),
        ]
        var previous: NSView?
        for (i, title) in categoryArray.enumerated() {
            let categoryButton = KXViewHelper.createNormalTextButton(14, title: "", textColor: NSColor(hex: 0x515151))
            categoryButton.tag = i
            categoryButton.title = title
            clickTextViewArray.append(categoryButton)
            pin(categoryButton, [
                categoryButton.leftAnchor.constraint(equalTo: previous?.rightAnchor ?? view.leftAnchor, constant: previous == nil ? 38 : 16),
                categoryButton.topAnchor.constraint(equalTo: topLineView.bottomAnchor, constant: 8),
                categoryButton.heightAnchor.constraint(equalToConstant: 24),
            ])
            previous = categoryButton
            if i == 0 {
                filterBtnSetFont(categoryButton, font: NSFontHelper.getRegularSystemFont(14), color: KXAppThemeHelper.getFixedTitleColor())
                filterCategoryBtn = categoryButton
            } else {
                filterBtnSetFont(categoryButton, font: NSFontHelper.getLightSystemFont(14), color: NSColor(hex: Self.filterColorNoSel))
            }
            categoryButton.target = self
            categoryButton.action = #selector(clickCategoryButton(_:))
        }

        pin(bottomLineView, [
            bottomLineView.leftAnchor.constraint(equalTo: topLineView.leftAnchor),
            bottomLineView.rightAnchor.constraint(equalTo: topLineView.rightAnchor),
            bottomLineView.heightAnchor.constraint(equalToConstant: 1),
            bottomLineView.topAnchor.constraint(equalTo: topLineView.bottomAnchor, constant: 41),
        ])

        let previewLabel = KXViewHelper.createNormalLabel(14, fontColor: NSColor(hex: 0x94979B))
        previewLabel.font = NSFontHelper.getLightSystemFont(14)
        previewLabel.stringValue = KXL("KXDuplicateResultViewController_setupCategoryViews_previewLabel_2", table)
        view.addSubview(previewLabel)
        let previewSwitch = COSwitch(frame: .zero)
        view.addSubview(previewSwitch)
        previewSwitch.isAnimator = false
        previewSwitch.on = showPreview
        previewSwitch.isAnimator = true
        previewSwitch.onValueChanged = { [weak self] _ in self?.clickPreviewButton() }
        pin(previewSwitch, [
            previewSwitch.widthAnchor.constraint(equalToConstant: 30),
            previewSwitch.heightAnchor.constraint(equalToConstant: 14),
            previewSwitch.centerYAnchor.constraint(equalTo: previewLabel.centerYAnchor),
            previewSwitch.rightAnchor.constraint(equalTo: view.rightAnchor, constant: -33),
        ])
        pin(previewLabel, [
            previewLabel.topAnchor.constraint(equalTo: topLineView.topAnchor, constant: 12),
            previewLabel.rightAnchor.constraint(equalTo: previewSwitch.leftAnchor, constant: -10),
        ])

        let autoSelectLabel = KXViewHelper.createNormalLabel(14, fontColor: NSColor(hex: 0x94979B))
        autoSelectLabel.font = NSFontHelper.getLightSystemFont(14)
        autoSelectLabel.stringValue = KXL("KXDuplicateResultViewController_setupCategoryViews_autoSelectLabel", table)
        view.addSubview(autoSelectLabel)
        let autoSelectSwitch = COSwitch(frame: .zero)
        view.addSubview(autoSelectSwitch)
        autoSelectSwitch.isAnimator = false
        autoSelectSwitch.on = autoSelect
        autoSelectSwitch.isAnimator = true
        autoSelectSwitch.onValueChanged = { [weak self] _ in self?.clickAutoSelectButton() }
        pin(autoSelectSwitch, [
            autoSelectSwitch.widthAnchor.constraint(equalToConstant: 30),
            autoSelectSwitch.heightAnchor.constraint(equalToConstant: 14),
            autoSelectSwitch.centerYAnchor.constraint(equalTo: previewLabel.centerYAnchor),
            autoSelectSwitch.rightAnchor.constraint(equalTo: previewLabel.leftAnchor, constant: -30),
        ])
        pin(autoSelectLabel, [
            autoSelectLabel.centerYAnchor.constraint(equalTo: autoSelectSwitch.centerYAnchor),
            autoSelectLabel.rightAnchor.constraint(equalTo: autoSelectSwitch.leftAnchor, constant: -10),
        ])
    }

    override func viewWillLayout() {
        super.viewWillLayout()
        KXAppThemeHelper.setDivideLineColorFor(topLineView)
        KXAppThemeHelper.setDivideLineColorFor(bottomLineView)
        KXAppThemeHelper.setDivideLineColorFor(outlineSplitLineView)
        // Button colours do not follow appearance changes by themselves.
        if let filterCategoryBtn {
            filterBtnSetFont(filterCategoryBtn, font: NSFontHelper.getRegularSystemFont(14), color: KXAppThemeHelper.getFixedTitleColor())
        }
    }

    private func filterBtnSetFont(_ btn: NSButton, font: NSFont, color: NSColor) {
        btn.attributedTitle = NSAttributedString(string: btn.attributedTitle.string, attributes: [.font: font, .foregroundColor: color])
    }

    private func setupPreview() {
        view.addSubview(previewContainer)
        previewContainer.isHidden = true

        previewFileNameLabel = KXViewHelper.createNormalLabel(14, fontColor: KXAppThemeHelper.getTitleColor())
        previewFileNameLabel.lineBreakMode = .byTruncatingHead
        previewFileSizeLabel = KXViewHelper.createNormalLabel(14, fontColor: KXAppThemeHelper.getTitleColor())

        let previewScrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        previewScrollView.drawsBackground = false
        previewScrollView.hasVerticalScroller = true
        previewScrollView.autohidesScrollers = true
        previewScrollView.verticalScroller = MMScroller()
        previewScrollView.documentView = previewTableView
        previewTableView.headerView = nil
        previewTableView.delegate = self
        previewTableView.dataSource = self
        previewTableView.backgroundColor = KXAppThemeHelper.getMainBgColor()
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("tableViewCol1"))
        column.resizingMask = .autoresizingMask
        column.isEditable = false
        previewTableView.addTableColumn(column)
        previewTableView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        previewTableView.sizeLastColumnToFit()

        pin(previewContainer, [
            previewContainer.leftAnchor.constraint(equalTo: view.leftAnchor, constant: 354),
            previewContainer.rightAnchor.constraint(equalTo: view.rightAnchor, constant: -Self.inset),
            previewContainer.topAnchor.constraint(equalTo: bottomLineView.topAnchor),
            previewContainer.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -Self.inset),
        ])
        pin(previewFileNameLabel, in: previewContainer, [
            previewFileNameLabel.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -121),
            previewFileNameLabel.leftAnchor.constraint(equalTo: previewContainer.leftAnchor, constant: 3),
            previewFileNameLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 280),
        ])
        pin(previewFileSizeLabel, in: previewContainer, [
            previewFileSizeLabel.centerYAnchor.constraint(equalTo: previewFileNameLabel.centerYAnchor),
            previewFileSizeLabel.rightAnchor.constraint(equalTo: previewContainer.rightAnchor, constant: -36),
        ])
        pin(previewScrollView, in: previewContainer, [
            previewScrollView.leftAnchor.constraint(equalTo: previewContainer.leftAnchor),
            previewScrollView.rightAnchor.constraint(equalTo: previewContainer.rightAnchor),
            previewScrollView.topAnchor.constraint(equalTo: previewFileNameLabel.bottomAnchor, constant: 9),
            previewScrollView.bottomAnchor.constraint(equalTo: previewContainer.bottomAnchor),
        ])
    }

    private func setupAlertView() {
        view.addSubview(noDataAlertView)
        noDataAlertView.isHidden = true
        let alertImageView = NSImageView()
        alertImageView.image = NSImage(named: "no_data_alert")
        alertImageView.imageScaling = .scaleProportionallyUpOrDown
        let alertLabel = KXViewHelper.createNormalLabel(12, fontColor: NSColor(hex: 0x94979B))
        alertLabel.stringValue = KXL("KXDuplicateResultViewController_setupAlertView_alertLabel_1", table)
        alertLabel.font = NSFontHelper.getLightSystemFont(12)
        pin(noDataAlertView, [
            noDataAlertView.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -Self.inset),
            noDataAlertView.heightAnchor.constraint(equalToConstant: 310),
            noDataAlertView.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -2 * Self.inset),
            noDataAlertView.leftAnchor.constraint(equalTo: view.leftAnchor, constant: Self.inset),
        ])
        pin(alertImageView, in: noDataAlertView, [
            alertImageView.widthAnchor.constraint(equalToConstant: 144),
            alertImageView.heightAnchor.constraint(equalToConstant: 144),
            alertImageView.bottomAnchor.constraint(equalTo: noDataAlertView.bottomAnchor, constant: -128),
            alertImageView.centerXAnchor.constraint(equalTo: noDataAlertView.centerXAnchor),
        ])
        pin(alertLabel, in: noDataAlertView, [
            alertLabel.bottomAnchor.constraint(equalTo: noDataAlertView.bottomAnchor, constant: -92),
            alertLabel.centerXAnchor.constraint(equalTo: noDataAlertView.centerXAnchor),
        ])
    }

    /// A fresh preview view for every file (the original works around stuck Quick Look states).
    private func resetPreview() {
        previewView?.removeFromSuperview()
        let preview = KXFilePreviewView(frame: .zero)
        previewView = preview
        pin(preview, in: previewContainer, [
            preview.topAnchor.constraint(equalTo: previewContainer.topAnchor),
            preview.leftAnchor.constraint(equalTo: previewContainer.leftAnchor),
            preview.rightAnchor.constraint(equalTo: previewContainer.rightAnchor, constant: -36),
            preview.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -155),
        ])
        if let path = selectedDuplicateFile?.filePath {
            preview.showPreviewForFilePath(path)
        }
    }

    private func showDefaultPreview() {
        // Reset when the selection is no longer in the filtered list.
        if !currentItemArray.isEmpty {
            if let batch = selectedDuplicateBatch, !currentItemArray.contains(where: { $0 === batch }) {
                selectedDuplicateFile = nil
                selectedDuplicateBatch = nil
            }
        } else {
            selectedDuplicateFile = nil
            selectedDuplicateBatch = nil
        }
        if selectedDuplicateFile == nil || selectedDuplicateBatch == nil, let first = currentItemArray.first {
            selectedDuplicateBatch = first
            selectedDuplicateFile = first.subItems.first
        }
        if let file = selectedDuplicateFile, let batch = selectedDuplicateBatch {
            previewContainer.isHidden = false
            showSelectedItemInfo(batch, subItem: file)
            let idx = fileOutlineView.row(forItem: batch)
            if idx >= 0 {
                fileOutlineView.selectRowIndexes(IndexSet(integer: idx), byExtendingSelection: false)
            }
        } else {
            previewContainer.isHidden = true
            previewView?.clearPreview()
        }
    }

    private func resetClickView(_ tag: Int) {
        switch tag {
        case 0: resetDataByType(.all)
        case 1: resetDataByType(.music)
        case 2: resetDataByType(.video)
        case 3: resetDataByType(.document)
        case 4: resetDataByType(.picture)
        case 5: resetDataByType([.other, .archive, .folder, .install])
        default: break
        }
    }

    private func resetDataByType(_ fileType: KXFileTypeEnum) {
        currentItemArray = resultArray.filter { fileType.isSuperset(of: $0.fileType) }
        privateReloadOutlineViewData()
        if showPreview { showDefaultPreview() }
    }

    private func setupOutlineView() {
        let resultColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("DuplicateCleanResult"))
        resultColumn.resizingMask = .autoresizingMask
        resultColumn.width = 200
        fileOutlineView.addTableColumn(resultColumn)
        fileOutlineView.outlineTableColumn = resultColumn
        fileOutlineView.delegate = self
        fileOutlineView.dataSource = self
        fileOutlineView.backgroundColor = KXAppThemeHelper.getMainBgColor()
        fileOutlineView.headerView = nil
        fileOutlineView.target = self
        fileOutlineView.action = #selector(clickOutlineView(_:))

        outlineScrollView.drawsBackground = false
        outlineScrollView.hasVerticalScroller = true
        outlineScrollView.autohidesScrollers = false
        outlineScrollView.documentView = fileOutlineView
        outlineScrollView.verticalScroller = MMScroller()
        view.addSubview(outlineScrollView)
        view.addSubview(outlineSplitLineView)
        outlineSplitLineView.isHidden = true

        outlineScrollView.translatesAutoresizingMaskIntoConstraints = false
        outlineConstraints = [
            outlineScrollView.topAnchor.constraint(equalTo: bottomLineView.bottomAnchor, constant: 2),
            outlineScrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            outlineScrollView.leftAnchor.constraint(equalTo: view.leftAnchor, constant: 38),
            outlineScrollView.rightAnchor.constraint(equalTo: view.rightAnchor, constant: -32),
        ]
        NSLayoutConstraint.activate(outlineConstraints)
        pin(outlineSplitLineView, [
            outlineSplitLineView.topAnchor.constraint(equalTo: outlineScrollView.topAnchor),
            outlineSplitLineView.heightAnchor.constraint(equalTo: outlineScrollView.heightAnchor),
            outlineSplitLineView.leftAnchor.constraint(equalTo: outlineScrollView.rightAnchor),
            outlineSplitLineView.widthAnchor.constraint(equalToConstant: 1),
        ])
    }

    // MARK: outline view

    func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
        DFRowView()
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        guard let batch = item as? DFDuplicateBatch else { return currentItemArray[index] }
        return batch.subItems[index]
    }

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        guard let item else { return currentItemArray.count }
        return (item as? DFDuplicateBatch)?.subItems.count ?? 0
    }

    /// Asked while drawing.
    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        if showPreview { return false }
        return item is DFDuplicateBatch
    }

    /// Asked on clicks / expand calls: keep the user's collapsed groups when switching modes.
    func outlineView(_ outlineView: NSOutlineView, shouldExpandItem item: Any) -> Bool {
        guard let batch = item as? DFDuplicateBatch else { return false }
        if collapseItemSet.contains(where: { $0 === batch }) && !manualClickCollapseButton { return false }
        return !batch.subItems.isEmpty
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        if let batch = item as? DFDuplicateBatch {
            let rootCellView = outlineView.makeView(withIdentifier: DFRootCellView.identifier, owner: self) as? DFRootCellView
                ?? DFRootCellView(frame: .zero)
            rootCellView.expandItemDelegate = self
            rootCellView.checkBoxUpdateDelegate = self
            rootCellView.item = batch
            rootCellView.updateViewsWithItem(batch, withPreview: showPreview)
            rootCellView.expandButton.state = outlineView.isItemExpanded(item) ? .off : .on
            return rootCellView
        }
        guard let file = item as? DFDuplicateFile else { return nil }
        let subItemCellView = outlineView.makeView(withIdentifier: DFSubItemCellView.outlineIdentifier, owner: self) as? DFSubItemCellView
            ?? DFSubItemCellView(identifier: DFSubItemCellView.outlineIdentifier)
        subItemCellView.checkBoxUpdateDelegate = self
        subItemCellView.item = file
        subItemCellView.updateViewsWithItem(file, withPreview: showPreview)
        return subItemCellView
    }

    func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat {
        item is DFDuplicateBatch ? 44 : 30
    }

    func expandOrCollapseItem(_ item: DFDuplicateBatch) {
        manualClickCollapseButton = true
        if fileOutlineView.isItemExpanded(item) {
            fileOutlineView.animator().collapseItem(item)
            if !collapseItemSet.contains(where: { $0 === item }) { collapseItemSet.append(item) }
        } else {
            fileOutlineView.animator().expandItem(item)
            collapseItemSet.removeAll { $0 === item }
        }
    }

    func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool {
        // Preview mode: arrow keys / clicks change the previewed group too.
        guard showPreview, let batch = item as? DFDuplicateBatch, let first = batch.subItems.first else { return false }
        showSelectedItemInfo(batch, subItem: first)
        return true
    }

    @objc private func clickOutlineView(_ sender: NSView) {
        let idx = fileOutlineView.clickedRow
        guard idx >= 0 else { return }
        // Ignore a mouse up that ends outside the clicked row (drag out).
        let point = NSEvent.mouseLocationInView(sender)
        guard fileOutlineView.rect(ofRow: idx).contains(point) else { return }
        guard let batch = fileOutlineView.item(atRow: idx) as? DFDuplicateBatch, !showPreview else { return }
        // Clicking a group toggles it.
        expandOrCollapseItem(batch)
        if let rootView = fileOutlineView.view(atColumn: 0, row: idx, makeIfNecessary: false) as? DFRootCellView {
            rootView.expandButton.setNextState()
        }
    }

    // MARK: preview table view

    func tableViewSelectionDidChange(_ notification: Notification) {
        let idx = previewTableView.selectedRow
        guard idx >= 0, let batch = selectedDuplicateBatch, idx < batch.subItems.count else { return }
        let subItem = batch.subItems[idx]
        previewFileNameLabel.stringValue = (subItem.filePath as NSString).lastPathComponent
        selectedDuplicateFile = subItem
        previewView?.showPreviewForFilePath(subItem.filePath)
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        DFRowView()
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat { 34 }

    func numberOfRows(in tableView: NSTableView) -> Int {
        selectedDuplicateBatch?.subItems.count ?? 0
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let batch = selectedDuplicateBatch, row < batch.subItems.count else { return nil }
        let cell = tableView.makeView(withIdentifier: DFSubItemCellView.tableIdentifier, owner: self) as? DFSubItemCellView
            ?? DFSubItemCellView(identifier: DFSubItemCellView.tableIdentifier)
        let file = batch.subItems[row]
        cell.checkBoxUpdateDelegate = self
        cell.item = file
        cell.updateViewsWithItem(file, withPreview: showPreview)
        return cell
    }

    // MARK: actions

    private func clickAutoSelectButton() {
        autoSelect.toggle()
        updateAutoSelected()
    }

    @objc private func clickBackBtn() {
        dfTool?.itemManager.removeAllResult()
        dfTool?.setContentController(DFSelectFoldersViewController())
    }

    @objc private func clickCleanBtn() {
        let shown = UserDefaults.standard.bool(forKey: Self.smartScanAlertShownKey)
        if shown || !autoSelect {
            innerClean()
            return
        }
        guard let window = view.window else { return }
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = KXL("KXDuplicateScanResultViewController_Alert_message", table)
        let cancelButton = alert.addButton(withTitle: KXL("KXDuplicateScanResultViewController_Alert_button_cancel", table))
        let okButton = alert.addButton(withTitle: KXL("KXDuplicateScanResultViewController_Alert_button_ok", table))
        // Return cancels, Escape confirms (as in the original).
        okButton.keyEquivalent = "\u{1b}"
        cancelButton.keyEquivalent = "\r"
        alert.beginSheetModal(for: window) { [weak self] returnCode in
            if returnCode != .alertFirstButtonReturn { self?.innerClean() }
        }
        UserDefaults.standard.set(true, forKey: Self.smartScanAlertShownKey)
    }

    private func innerClean() {
        guard let tool = dfTool else { return }
        let cleanProgressController = DFCleanViewController()
        tool.setContentController(cleanProgressController)
        tool.itemManager.delegate = cleanProgressController
        tool.itemManager.removeDuplicateItem(resultArray)
    }

    @objc private func clickCategoryButton(_ sender: NSButton) {
        if let filterCategoryBtn {
            filterBtnSetFont(filterCategoryBtn, font: NSFontHelper.getLightSystemFont(14), color: NSColor(hex: Self.filterColorNoSel))
        }
        filterCategoryBtn = sender
        filterBtnSetFont(sender, font: NSFontHelper.getRegularSystemFont(14), color: KXAppThemeHelper.getFixedTitleColor())
        resetClickView(sender.tag)
    }

    private func clickPreviewButton() {
        showPreview.toggle()
        updatePreviewState()
    }

    private func updatePreviewState() {
        NSLayoutConstraint.deactivate(outlineConstraints)
        outlineConstraints = [
            outlineScrollView.topAnchor.constraint(equalTo: bottomLineView.bottomAnchor),
            outlineScrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -Self.inset),
            outlineScrollView.leftAnchor.constraint(equalTo: view.leftAnchor, constant: Self.inset),
            showPreview ? outlineScrollView.rightAnchor.constraint(equalTo: previewContainer.leftAnchor, constant: -7)
                        : outlineScrollView.rightAnchor.constraint(equalTo: view.rightAnchor, constant: -Self.inset),
        ]
        NSLayoutConstraint.activate(outlineConstraints)
        privateReloadOutlineViewData()
        if showPreview {
            showDefaultPreview()
        } else {
            previewContainer.isHidden = true
            previewView?.clearPreview()
        }
    }

    private func updateAutoSelected() {
        if autoSelect {
            DFItemManager.autoSelectedResult(resultArray)
            resultArray.forEach { $0.selectState = .mixed }
        } else {
            for batch in resultArray {
                batch.subItems.forEach { $0.selected = false }
                batch.selectState = .off
            }
        }
        privateReloadOutlineViewData()
        previewTableView.reloadData()
        updateTitleSelectInfo()
    }

    private func calculateTotalDuplicateFilesSize() -> String {
        let totalSize = resultArray.reduce(0.0) { $0 + Double($1.fileSize) * Double($1.subItems.count) }
        return DFSizeHelper.getFileSizeStringBySize(totalSize)
    }

    private func updateTitleSelectInfo() {
        var selectedFileItemsCount = 0
        var selectedFolderItemsCount = 0
        var selectedItemsSize: Double = 0
        for batch in resultArray {
            for dupFile in batch.subItems where dupFile.selected {
                if batch.fileType == .folder {
                    selectedFolderItemsCount += 1
                } else {
                    selectedFileItemsCount += 1
                }
                selectedItemsSize += Double(dupFile.fileSize)
            }
        }
        if selectedFileItemsCount == 0 && selectedFolderItemsCount == 0 {
            cleanBtn.isEnabled = false
            descTextField.stringValue = KXL("KXDuplicateResultViewController_updateTitleMessage_descTextField_1", table)
            return
        }
        cleanBtn.isEnabled = true
        var fileStr = ""
        var folderStr = ""
        var fileStart = 0, fileLen = 0, folderStart = 0, folderLen = 0
        let prefixStr = KXL("KXDuplicateResultViewController_updateTitleMessage_prefixStr_2", table)
        if selectedFileItemsCount > 0 {
            let countStr = "\(selectedFileItemsCount)"
            fileStr = KXLF("KXDuplicateResultViewController_updateTitleMessage_NSString_3", table, countStr)
            fileStart = (prefixStr as NSString).length
            fileLen = (countStr as NSString).length
        }
        if selectedFolderItemsCount > 0 {
            let countStr = "\(selectedFolderItemsCount)"
            folderStr = KXLF("KXDuplicateResultViewController_updateTitleMessage_NSString_4", table, countStr)
            folderStart = (prefixStr as NSString).length + (fileStr as NSString).length
            folderLen = (countStr as NSString).length
        }
        let sizeString = DFSizeHelper.getFileSizeStringBySize(selectedItemsSize)
        let totalString = KXLF("KXDuplicateResultViewController_updateTitleMessage_NSString_5", table, prefixStr, fileStr, folderStr, sizeString)
        let colorAttributes: [NSAttributedString.Key: Any] = [.foregroundColor: NSColor(hex: 0x087ff0)]
        let attributed = NSMutableAttributedString(string: totalString, attributes: [
            .foregroundColor: NSColor(hex: 0x94979B), .font: NSFontHelper.getLightSystemFont(14),
        ])
        if fileStart > 0 { attributed.addAttributes(colorAttributes, range: NSRange(location: fileStart, length: fileLen)) }
        if folderStart > 0 { attributed.addAttributes(colorAttributes, range: NSRange(location: folderStart, length: folderLen)) }
        attributed.addAttributes(colorAttributes, range: (totalString as NSString).range(of: sizeString))
        descTextField.attributedStringValue = attributed
    }

    // MARK: DFCheckBoxUpdateDelegate

    func updateDupBatchSelectedState(_ dupBatch: DFDuplicateBatch, button sender: NSButton) {
        dupBatch.selectState = sender.state
        switch dupBatch.selectState {
        case .on:
            dupBatch.subItems.forEach { $0.selected = true }
        case .mixed:
            DFItemManager.autoSelectedResult([dupBatch])
        default:
            dupBatch.subItems.forEach { $0.selected = false }
        }

        if showPreview {
            previewTableView.reloadData()
        } else {
            for dupFile in dupBatch.subItems {
                let row = fileOutlineView.row(forItem: dupFile)
                if row >= 0, let subView = fileOutlineView.view(atColumn: 0, row: row, makeIfNecessary: false) as? DFSubItemCellView {
                    subView.updateViewsWithItem(dupFile, withPreview: showPreview)
                }
            }
        }

        let superItemRow = fileOutlineView.row(forItem: dupBatch)
        if superItemRow >= 0 {
            if let superCellView = fileOutlineView.view(atColumn: 0, row: superItemRow, makeIfNecessary: false) as? DFRootCellView {
                superCellView.updateViewsWithItem(dupBatch, withPreview: showPreview)
            }
            // Clicking the check box does not select the row: do it by hand in preview mode.
            if showPreview {
                _ = outlineView(fileOutlineView, shouldSelectItem: dupBatch)
                fileOutlineView.selectRowIndexes(IndexSet(integer: superItemRow), byExtendingSelection: false)
            }
        }
        updateTitleSelectInfo()
    }

    func updateDupFileSelectedState(_ item: DFDuplicateFile, button sender: NSButton) {
        item.selected = sender.state == .on
        let superItem: DFDuplicateBatch? = showPreview ? selectedDuplicateBatch : fileOutlineView.parent(forItem: item) as? DFDuplicateBatch
        if let superItem {
            let selectedNum = superItem.subItems.filter { $0.selected }.count
            if selectedNum == 0 {
                superItem.selectState = .off
            } else if selectedNum < superItem.subItems.count {
                superItem.selectState = .mixed
            } else {
                superItem.selectState = .on
            }
            let superItemRow = fileOutlineView.row(forItem: superItem)
            if superItemRow >= 0,
               let superCellView = fileOutlineView.view(atColumn: 0, row: superItemRow, makeIfNecessary: false) as? DFRootCellView {
                superCellView.updateViewsWithItem(superItem, withPreview: showPreview)
            }
        }
        updateTitleSelectInfo()
    }

    private func showSelectedItemInfo(_ parentItem: DFDuplicateBatch, subItem item: DFDuplicateFile) {
        selectedDuplicateFile = item
        selectedDuplicateBatch = parentItem
        if showPreview {
            resetPreview()
            previewFileNameLabel.stringValue = parentItem.fileName
            previewFileSizeLabel.stringValue = DFSizeHelper.getFileSizeStringBySize(Double(item.fileSize))
            previewTableView.reloadData()
        }
    }

    private func privateReloadOutlineViewData() {
        manualClickCollapseButton = false
        fileOutlineView.reloadData()
        fileOutlineView.animator().expandItem(nil, expandChildren: true)
        fileOutlineView.reloadData()
        if !currentItemArray.isEmpty {
            noDataAlertView.isHidden = true
            outlineSplitLineView.isHidden = !showPreview
        } else {
            noDataAlertView.isHidden = false
            outlineSplitLineView.isHidden = true
        }
    }
}

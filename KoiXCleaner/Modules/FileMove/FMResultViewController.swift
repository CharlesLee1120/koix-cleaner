// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

// Ports of KXFileMoveResultViewController, KXFileMoveResultSuccessView, KXFileMoveResultFailure*Cell
// and KXFileMoveResultFailureRowView.

/// Port of KXFileMoveResultSuccessView.
final class FMResultSuccessView: NSView {
    private let circleView = NSImageView()
    private let spaceLabel = NSTextField(labelWithString: "1GB")
    private let spaceDescLabel = NSTextField(labelWithString: "")
    private let moveDoneLabel = NSTextField(labelWithString: FML("Move File Done"))
    private let stackView = NSStackView()
    private let targetPathLabel = NSTextField(labelWithString: "")
    private let showInFinderLabel = NSTextField(labelWithString: FML("Show in Finder"))
    private let returnButton = KXBorderButton()

    var showInFinderLabelOnClickHandler: (() -> Void)?
    var returnButtonClickHandler: (() -> Void)?

    static func resultView(type: FMTargetPathType, releaseSpace: Int64, targetFilePath: String?) -> FMResultSuccessView {
        let view = FMResultSuccessView(frame: .zero)
        view.setupViews()
        view.update(type: type, releaseSpace: releaseSpace, targetFilePath: targetFilePath)
        return view
    }

    private func setupViews() {
        KXAppThemeHelper.setTitleColorForTextField(spaceLabel)
        spaceLabel.font = .systemFont(ofSize: 24)
        spaceLabel.alignment = .center

        spaceDescLabel.font = .systemFont(ofSize: 16)
        spaceDescLabel.alignment = .center
        let text = NSMutableAttributedString()
        text.fmAppendIcon(NSImage(named: "file_move_result_done_icon"), CGSize(width: 16, height: 16), FML(" Free up space"),
                          .systemFont(ofSize: 16), FMColorGray)
        spaceDescLabel.attributedStringValue = text

        KXAppThemeHelper.setTitleColorForTextField(moveDoneLabel)
        moveDoneLabel.font = .systemFont(ofSize: 24)
        moveDoneLabel.alignment = .center

        stackView.spacing = 8
        stackView.distribution = .fill
        targetPathLabel.font = .systemFont(ofSize: 14)
        targetPathLabel.textColor = FMColorGray
        stackView.addArrangedSubview(targetPathLabel)
        showInFinderLabel.font = .systemFont(ofSize: 14)
        showInFinderLabel.textColor = FMColorBlue
        showInFinderLabel.addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(showInFinderLabelOnClick(_:))))
        stackView.addArrangedSubview(showInFinderLabel)

        returnButton.title = FML("Back to Menu")
        returnButton.target = self
        returnButton.action = #selector(returnButtonOnClick(_:))
        returnButton.fontSize = 20
        returnButton.font = .systemFont(ofSize: 20)

        for subview in [circleView, moveDoneLabel, stackView, returnButton] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            addSubview(subview)
        }
        for subview in [spaceLabel, spaceDescLabel] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            circleView.addSubview(subview)
        }
        NSLayoutConstraint.activate([
            circleView.centerXAnchor.constraint(equalTo: centerXAnchor),
            circleView.topAnchor.constraint(equalTo: topAnchor, constant: 140),
            circleView.widthAnchor.constraint(equalToConstant: 192),
            circleView.heightAnchor.constraint(equalToConstant: 192),

            spaceLabel.centerXAnchor.constraint(equalTo: circleView.centerXAnchor),
            spaceLabel.topAnchor.constraint(equalTo: circleView.topAnchor, constant: 72),
            spaceLabel.widthAnchor.constraint(equalTo: circleView.widthAnchor),

            spaceDescLabel.centerXAnchor.constraint(equalTo: circleView.centerXAnchor),
            spaceDescLabel.topAnchor.constraint(equalTo: spaceLabel.bottomAnchor, constant: 2),
            spaceDescLabel.widthAnchor.constraint(equalToConstant: FMLocalizedCGFloat(108, 130)),

            moveDoneLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            moveDoneLabel.topAnchor.constraint(equalTo: circleView.bottomAnchor, constant: 48),
            moveDoneLabel.widthAnchor.constraint(equalTo: circleView.widthAnchor),

            stackView.centerXAnchor.constraint(equalTo: centerXAnchor),
            stackView.topAnchor.constraint(equalTo: moveDoneLabel.bottomAnchor, constant: 8),

            returnButton.centerXAnchor.constraint(equalTo: centerXAnchor),
            returnButton.topAnchor.constraint(equalTo: stackView.bottomAnchor, constant: 32),
            returnButton.widthAnchor.constraint(equalToConstant: 148),
            returnButton.heightAnchor.constraint(equalToConstant: 48),
        ])
    }

    private func update(type: FMTargetPathType, releaseSpace: Int64, targetFilePath: String?) {
        if type == .disk {
            // external storage
            circleView.image = NSImage(named: "file_move_result_circle_space")
            spaceLabel.stringValue = FMFileMoveManager.shareInstance.sizeNumChangeToStr(releaseSpace)
            spaceLabel.isHidden = false
            spaceDescLabel.isHidden = false
            targetPathLabel.stringValue = String(format: FML("Files were moved to %@"), targetFilePath ?? "")
        } else {
            // local folder
            circleView.image = NSImage(named: "file_move_result_circle_done")
            spaceLabel.isHidden = true
            spaceDescLabel.isHidden = true
            targetPathLabel.stringValue = FML("To free up your spaces, please move your files to external storage or cloud disks.")
        }
    }

    @objc private func returnButtonOnClick(_ sender: Any?) { returnButtonClickHandler?() }
    @objc private func showInFinderLabelOnClick(_ sender: Any?) { showInFinderLabelOnClickHandler?() }
}

/// Port of KXFileMoveResultFailureBaseCell.
class FMResultFailureBaseCell: NSTableCellView {
    class var cellID: NSUserInterfaceItemIdentifier { NSUserInterfaceItemIdentifier("KXFileMoveResultFailureBaseCell") }
    class var cellHeight: CGFloat { 32 }

    let iconView = NSImageView()
    let titleLabel = NSTextField(labelWithString: "")
    let sizeLabel = NSTextField(labelWithString: "")
    var titleWidth: NSLayoutConstraint!
    private var hight = false
    private var trackingArea: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupBaseViews()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func setupBaseViews() {
        iconView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(iconView)
        titleLabel.maximumNumberOfLines = 1
        titleLabel.lineBreakMode = .byTruncatingMiddle
        titleLabel.font = .systemFont(ofSize: 12)
        KXAppThemeHelper.setTitleColorForTextField(titleLabel)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(titleLabel)
        titleWidth = titleLabel.widthAnchor.constraint(equalToConstant: 124)
        NSLayoutConstraint.activate([
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 25),
            iconView.widthAnchor.constraint(equalToConstant: 18),
            iconView.heightAnchor.constraint(equalToConstant: 18),
            titleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 9),
            titleLabel.centerYAnchor.constraint(equalTo: iconView.centerYAnchor),
            titleWidth,
        ])
        sizeLabel.font = .systemFont(ofSize: 12)
        sizeLabel.alignment = .right
        KXAppThemeHelper.setTitleColorForTextField(sizeLabel)
        addSubview(sizeLabel)
    }

    func setCellData(_ item: FMBaseItem) {
        iconView.imageScaling = .scaleAxesIndependently
        titleLabel.stringValue = item.title
        var sizeStr = FMFileMoveManager.shareInstance.sizeNumChangeToStr(item.moveFailedFileSize)
        if !(item is FMResultItem) {
            sizeStr = String(format: FML("Total %@"), sizeStr)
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

/// Port of KXFileMoveResultFailureCategoryCell (app row).
final class FMResultFailureCategoryCell: FMResultFailureBaseCell {
    override class var cellID: NSUserInterfaceItemIdentifier { NSUserInterfaceItemIdentifier("KXFileMoveResultFailureCategoryCell") }
    override class var cellHeight: CGFloat { 42 }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        titleLabel.font = .systemFont(ofSize: 14)
        sizeLabel.frame = NSRect(x: 790, y: 12, width: 105, height: 18)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func setCellData(_ item: FMBaseItem) {
        super.setCellData(item)
        guard let item = item as? FMAppCategoryItem else { return }
        titleLabel.stringValue = item.title
        if !item.iconName.isEmpty { iconView.image = NSImage(named: item.iconName) }
    }
}

/// Port of KXFileMoveResultFailureSubCategoryCell.
final class FMResultFailureSubCategoryCell: FMResultFailureBaseCell {
    override class var cellID: NSUserInterfaceItemIdentifier { NSUserInterfaceItemIdentifier("KXFileMoveResultFailureSubCategoryCell") }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        sizeLabel.frame = NSRect(x: 777, y: 7, width: 105, height: 18)
        titleWidth.constant = 254
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func setCellData(_ item: FMBaseItem) {
        super.setCellData(item)
        guard let item = item as? FMFileCategoryItem else { return }
        titleLabel.stringValue = item.title
        if !item.iconName.isEmpty { iconView.image = NSImage(named: item.iconName) }
    }
}

/// Port of KXFileMoveResultFailureFileCell.
final class FMResultFailureFileCell: FMResultFailureBaseCell {
    override class var cellID: NSUserInterfaceItemIdentifier { NSUserInterfaceItemIdentifier("KXFileMoveResultFailureFileCell") }

    let showInFinderButton = NSButton()
    let pathBarView = KXPathBarView(frame: NSRect(x: 0, y: 0, width: 299, height: 20))
    var resultItem: FMResultItem?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        sizeLabel.frame = NSRect(x: 764, y: 7, width: 105, height: 18)

        showInFinderButton.image = NSImage(named: "finder_icon")
        showInFinderButton.target = self
        showInFinderButton.action = #selector(showInFinderAction(_:))
        showInFinderButton.wantsLayer = true
        showInFinderButton.isBordered = false
        showInFinderButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(showInFinderButton)
        pathBarView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(pathBarView)
        NSLayoutConstraint.activate([
            showInFinderButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            showInFinderButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 190),
            showInFinderButton.widthAnchor.constraint(equalToConstant: 16),
            showInFinderButton.heightAnchor.constraint(equalToConstant: 16),
            pathBarView.centerYAnchor.constraint(equalTo: centerYAnchor),
            pathBarView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 210),
            pathBarView.widthAnchor.constraint(equalToConstant: 299),
            pathBarView.heightAnchor.constraint(equalToConstant: 20),
        ])
        pathBarView.isHidden = true
        showInFinderButton.isHidden = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    @objc private func showInFinderAction(_ sender: Any?) {
        let path = resultItem?.path ?? resultItem?.originPath ?? ""
        if !path.isEmpty, FileManager.default.fileExists(atPath: path) {
            NSWorkspace.shared.selectFile(path, inFileViewerRootedAtPath: (path as NSString).deletingLastPathComponent)
        } else {
            NSWorkspace.shared.selectFile(NSHomeDirectory(), inFileViewerRootedAtPath: NSHomeDirectory())
        }
    }

    override func setCellData(_ item: FMBaseItem) {
        super.setCellData(item)
        guard let item = item as? FMResultItem else { return }
        resultItem = item
        let path = item.originPath ?? item.path ?? ""
        pathBarView.path = path
        iconView.image = NSWorkspace.shared.icon(forFile: path)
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

/// Port of KXFileMoveResultFailureRowView (disclosure triangle at x = 932).
final class FMResultFailureRowView: FMOutlineRowView {
    override func layoutDisclosureButton(_ button: NSButton) {
        guard button.constraints.first(where: { $0.identifier == "fmDisclosure" }) == nil else { return }
        button.translatesAutoresizingMaskIntoConstraints = false
        let width = button.widthAnchor.constraint(equalToConstant: 13)
        width.identifier = "fmDisclosure"
        NSLayoutConstraint.activate([
            width,
            button.heightAnchor.constraint(equalToConstant: 30),
            button.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 932),
            button.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    override var isSelected: Bool {
        didSet {
            if numberOfColumns > 0, let cell = view(atColumn: 0) as? FMResultFailureBaseCell {
                cell.setHightLightStyle(isSelected)
            }
        }
    }
}

/// Port of KXFileMoveResultViewController.
final class FMResultViewController: KXBaseViewController, NSOutlineViewDelegate, NSOutlineViewDataSource {
    private var successView: FMResultSuccessView?
    private var outlineView: NSOutlineView?
    private var appArr: [FMAppCategoryItem] = []

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 1000, height: 618))
    }

    override func viewWillLayout() {
        super.viewWillLayout()
        outlineView?.backgroundColor = FMBackgroundColor()
    }

    func showSuccessView() {
        let manager = FMFileMoveManager.shareInstance
        let successView = FMResultSuccessView.resultView(type: manager.targetPathType, releaseSpace: manager.selectedFileSize,
                                                         targetFilePath: manager.targetPath)
        self.successView = successView
        successView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(successView)
        KXToolUI.title(KXLocalized("文件搬家", "File Transfer"), in: view)
        NSLayoutConstraint.activate([
            successView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            successView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            successView.topAnchor.constraint(equalTo: view.topAnchor),
            successView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        successView.showInFinderLabelOnClickHandler = { [weak self] in self?.showTargetFileInFinder() }
        successView.returnButtonClickHandler = { [weak self] in self?.launchKoiXCleanerApp() }
    }

    func showFailureView() {
        DispatchQueue.global().async {
            let data = self.failureData()
            DispatchQueue.main.async {
                self.appArr = data
                self.setupFailureView()
            }
        }
    }

    // Runs on a background queue (see showFailureView()).
    nonisolated private func failureData() -> [FMAppCategoryItem] {
        var result: [FMAppCategoryItem] = []
        for appItem in FMFileMoveManager.shareInstance.appArr where appItem.isMoveFailed {
            let copyAppItem = appItem.copyItem()
            copyAppItem.subItems = []
            result.append(copyAppItem)
            for fileItem in appItem.fileCategoryItems where fileItem.isMoveFailed {
                let copyFileItem = fileItem.copyItem()
                copyFileItem.subItems = fileItem.subItems.filter { $0.isMoveFailed }
                copyAppItem.subItems.append(copyFileItem)
            }
        }
        return result
    }

    private func setupFailureView() {
        let manager = FMFileMoveManager.shareInstance
        let titleLabel = NSTextField(labelWithString: FML("Done"))
        titleLabel.font = .systemFont(ofSize: 32)
        KXAppThemeHelper.setTitleColorForTextField(titleLabel)

        let detailLabel = NSTextField(labelWithString: "")
        detailLabel.font = .systemFont(ofSize: 14)
        let text = NSMutableAttributedString()
        text.fmAppend(FML("Transferred "), FMColorGray, 14)
        text.fmAppend(manager.sizeNumChangeToStr(manager.movedFileSize - manager.moveFailedFileSize), FMColorYellow, 16)
        detailLabel.attributedStringValue = text

        let showInFinderLabel = NSTextField(labelWithString: FML("Show in Finder"))
        showInFinderLabel.font = .systemFont(ofSize: 14)
        showInFinderLabel.textColor = FMColorBlue
        showInFinderLabel.addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(showTargetFileInFinder)))

        let returnButton = KXBorderButton()
        returnButton.title = FML("Back to Menu")
        returnButton.target = self
        returnButton.action = #selector(launchKoiXCleanerApp)
        returnButton.fontSize = 20
        returnButton.font = .systemFont(ofSize: 20)

        let lineView = NSView()
        lineView.wantsLayer = true
        lineView.layer?.backgroundColor = NSColor(hex: 0x9A9A9A, alpha: 0.2).cgColor

        let descLabel = NSTextField(labelWithString: "")
        let errorText = NSMutableAttributedString()
        errorText.fmAppendIcon(NSImage(named: "file_move_error_icon"), CGSize(width: 16, height: 16),
                               FML("Some files failed to export, check space and permissions."),
                               .systemFont(ofSize: 14), FMColorGray)
        descLabel.attributedStringValue = errorText

        let tableColumn = NSTableColumn()
        tableColumn.resizingMask = .autoresizingMask
        let outlineView = NSOutlineView()
        outlineView.delegate = self
        outlineView.dataSource = self
        outlineView.allowsColumnResizing = true
        outlineView.headerView = nil
        outlineView.wantsLayer = true
        outlineView.backgroundColor = FMBackgroundColor()
        outlineView.addTableColumn(tableColumn)
        outlineView.outlineTableColumn = tableColumn
        self.outlineView = outlineView
        let scrollView = NSScrollView()
        scrollView.documentView = outlineView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true

        for subview in [titleLabel, detailLabel, showInFinderLabel, returnButton, lineView, descLabel, scrollView] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
        }
        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 50),
            titleLabel.topAnchor.constraint(equalTo: view.topAnchor, constant: 70),

            detailLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            detailLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 8),

            showInFinderLabel.leadingAnchor.constraint(equalTo: detailLabel.trailingAnchor, constant: 8),
            showInFinderLabel.centerYAnchor.constraint(equalTo: detailLabel.centerYAnchor),

            returnButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -50),
            returnButton.topAnchor.constraint(equalTo: view.topAnchor, constant: 76),
            returnButton.widthAnchor.constraint(equalToConstant: 148),
            returnButton.heightAnchor.constraint(equalToConstant: 48),

            lineView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 50),
            lineView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -50),
            lineView.topAnchor.constraint(equalTo: view.topAnchor, constant: 167),
            lineView.heightAnchor.constraint(equalToConstant: 1),

            descLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            descLabel.topAnchor.constraint(equalTo: lineView.bottomAnchor, constant: 24),

            scrollView.topAnchor.constraint(equalTo: descLabel.bottomAnchor, constant: 15),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        outlineView.reloadData()
    }

    // MARK: - NSOutlineView

    func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
        FMResultFailureRowView()
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        guard let item else { return appArr[index] }
        if let base = item as? FMBaseItem, !(item is FMResultItem) {
            return base.subItems[index]
        }
        return item
    }

    func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat {
        if item is FMAppCategoryItem { return FMResultFailureCategoryCell.cellHeight }
        if item is FMFileCategoryItem { return FMResultFailureSubCategoryCell.cellHeight }
        if item is FMResultItem { return FMResultFailureFileCell.cellHeight }
        return 0
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        if item is FMAppCategoryItem { return true }
        if let item = item as? FMFileCategoryItem { return !item.subItems.isEmpty }
        if item is FMResultItem { return false }
        return true
    }

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        guard let item else { return appArr.count }
        if item is FMResultItem { return 0 }
        return (item as? FMBaseItem)?.subItems.count ?? 0
    }

    func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool { false }

    func outlineView(_ outlineView: NSOutlineView, objectValueFor tableColumn: NSTableColumn?, byItem item: Any?) -> Any? {
        item
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        let cellClass: FMResultFailureBaseCell.Type
        let make: () -> FMResultFailureBaseCell
        if item is FMAppCategoryItem {
            cellClass = FMResultFailureCategoryCell.self
            make = { FMResultFailureCategoryCell(frame: .zero) }
        } else if item is FMFileCategoryItem {
            cellClass = FMResultFailureSubCategoryCell.self
            make = { FMResultFailureSubCategoryCell(frame: .zero) }
        } else if item is FMResultItem {
            cellClass = FMResultFailureFileCell.self
            make = { FMResultFailureFileCell(frame: .zero) }
        } else {
            return nil
        }
        let cell: FMResultFailureBaseCell
        if let reused = outlineView.makeView(withIdentifier: cellClass.cellID, owner: self) as? FMResultFailureBaseCell {
            cell = reused
        } else {
            cell = make()
            cell.identifier = cellClass.cellID
        }
        if let item = item as? FMBaseItem { cell.setCellData(item) }
        return cell
    }

    func outlineView(_ outlineView: NSOutlineView, isGroupItem item: Any) -> Bool { false }

    // MARK: - Actions

    @objc private func showTargetFileInFinder() {
        let targetPath = FMFileMoveManager.shareInstance.targetPath ?? ""
        if !targetPath.isEmpty, FileManager.default.fileExists(atPath: targetPath) {
            NSWorkspace.shared.selectFile(targetPath, inFileViewerRootedAtPath: (targetPath as NSString).deletingLastPathComponent)
        } else {
            NSWorkspace.shared.selectFile(NSHomeDirectory(), inFileViewerRootedAtPath: NSHomeDirectory())
        }
    }

    /// "Back to Menu": the original relaunched /Applications/KoiX Cleaner.app; we are that app,
    /// so bring its main window forward, then close this window.
    @objc private func launchKoiXCleanerApp() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.sendAction(Selector(("showMainWindow")), to: NSApp.delegate, from: self)
        view.window?.windowController?.close()
    }
}

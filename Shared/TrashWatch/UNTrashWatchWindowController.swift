// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

// Port of KXTrashWatchUninstallWindowController (+ its xib) and McUninstallSelectedViewController
// (+ xib): the borderless top-right prompt shown when an app with leftovers lands in the Trash.

private func UNTWString(_ key: String) -> String { KXL(key, "TrashWatch") }

private enum UNTWColor {
    static let blue = NSColor(hex: 0x0091ff)   // intlBlueColor
    static let green = NSColor(hex: 0x7bcf8c)  // intlGreenColor
    static let gray = NSColor(hex: 0xe6ecf1)   // intlGrayColor
    static let title = NSColor(hex: 0x616c72)  // intlTitleColor
}

@MainActor private func UNTWLabel(_ frame: NSRect, size: CGFloat, color: NSColor, wraps: Bool) -> NSTextField {
    let label = wraps ? NSTextField(wrappingLabelWithString: "") : NSTextField(labelWithString: "")
    label.frame = frame
    label.font = .systemFont(ofSize: size)
    label.textColor = color
    if !wraps { label.lineBreakMode = .byClipping }
    return label
}

/// Port of KXKeyWindow: a borderless window that can become key.
final class UNKeyWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

/// Port of McUninstallProgressView: gray rounded track with a green fill.
final class UNTrashProgressView: NSView {
    var doubleValue: Double = 0 { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        let radius = bounds.height / 2
        let path = NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius)
        UNTWColor.gray.set()
        path.fill()
        UNTWColor.green.set()
        var rect = bounds
        rect.size.width *= CGFloat(doubleValue)
        rect.clip()
        path.fill()
    }
}

final class UNTrashWatchWindowController: NSWindowController, UNTrashSelectedDelegate {
    let soft: UNLocalApp
    var onFinished: (() -> Void)?

    private let alertView = NSView(frame: NSRect(x: 0, y: 0, width: 360, height: 140))
    private let alertIconView = NSImageView(frame: NSRect(x: 20, y: 71, width: 50, height: 50))
    private let alertTitleView = UNTWLabel(NSRect(x: 84, y: 106, width: 256, height: 20), size: 14, color: .controlTextColor, wraps: false)
    private let alertMessageView = UNTWLabel(NSRect(x: 84, y: 44, width: 256, height: 56), size: 13, color: .white, wraps: true)
    private let alertCancelButton = KXBorderButton(frame: NSRect(x: 215, y: 14, width: 60, height: 24))
    private let alertOKButton = KXRectangleButton(frame: NSRect(x: 287, y: 14, width: 60, height: 24))

    private let progressView = NSView(frame: NSRect(x: 0, y: 0, width: 360, height: 140))
    private let progressIconView = NSImageView(frame: NSRect(x: 20, y: 70, width: 50, height: 50))
    private let progressTitleView = UNTWLabel(NSRect(x: 90, y: 83, width: 240, height: 18), size: 14, color: KXAppThemeHelper.getTitleColor(), wraps: false)
    private let progressLoadingView = UNTrashProgressView(frame: NSRect(x: 20, y: 31, width: 320, height: 6))

    private let successView = NSView(frame: NSRect(x: 0, y: 0, width: 360, height: 140))
    private let successTitleView = UNTWLabel(NSRect(x: 20, y: 76, width: 320, height: 37), size: 13, color: KXAppThemeHelper.getTitleColor(), wraps: true)
    private let successButton = KXRectangleButton(frame: NSRect(x: 282, y: 14, width: 60, height: 24))

    private var selectedVC: UNTrashSelectedViewController?
    private var closeTimer: Timer?
    private let initSize = NSSize(width: 360, height: 140)

    init(soft: UNLocalApp) {
        self.soft = soft
        let window = UNKeyWindow(contentRect: NSRect(x: 760, y: 373, width: 360, height: 79), styleMask: .borderless,
                                 backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.isMovableByWindowBackground = true
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)))
        if let frameView = window.contentView?.superview {
            frameView.wantsLayer = true
            frameView.layer?.cornerRadius = KXCommonHelper.isMacOS11() ? 10 : 5
            frameView.layer?.masksToBounds = true
        }
        window.backgroundColor = KXAppThemeHelper.getMainBgColor()
        window.isOpaque = false
        buildViews()
        NotificationCenter.default.addObserver(self, selector: #selector(onAppDeleteProgress(_:)), name: UNUninstallNotice.deleteProgress, object: nil)
        alertCancelButton.title = UNTWString("ButtonCancel")
        alertCancelButton.focusRingType = .none
        alertOKButton.title = UNTWString("ButtonUninstall")
        successButton.title = UNTWString("ButtonOK")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    deinit { NotificationCenter.default.removeObserver(self) }

    private func buildViews() {
        alertView.autoresizingMask = [.width, .height]
        alertMessageView.autoresizingMask = [.maxXMargin, .minYMargin]
        alertCancelButton.autoresizingMask = [.maxXMargin, .minYMargin]
        alertOKButton.autoresizingMask = [.maxXMargin, .minYMargin]
        alertIconView.autoresizingMask = [.maxXMargin, .minYMargin]
        alertIconView.imageScaling = .scaleProportionallyUpOrDown
        alertTitleView.autoresizingMask = [.maxXMargin, .minYMargin]
        alertCancelButton.target = self
        alertCancelButton.action = #selector(alertCancelClick(_:))
        alertOKButton.target = self
        alertOKButton.action = #selector(alertOKClick(_:))
        [alertMessageView, alertCancelButton, alertOKButton, alertIconView, alertTitleView].forEach(alertView.addSubview)

        progressView.autoresizingMask = [.width, .height]
        progressTitleView.autoresizingMask = [.width, .minYMargin, .maxYMargin]
        progressIconView.autoresizingMask = [.maxXMargin, .minYMargin, .maxYMargin]
        progressIconView.imageScaling = .scaleProportionallyUpOrDown
        progressLoadingView.autoresizingMask = [.width, .minYMargin, .maxYMargin]
        [progressTitleView, progressIconView, progressLoadingView].forEach(progressView.addSubview)

        successView.autoresizingMask = [.width, .height]
        successTitleView.autoresizingMask = [.width, .minYMargin, .maxYMargin]
        successButton.autoresizingMask = [.minXMargin, .maxYMargin]
        successButton.target = self
        successButton.action = #selector(successOKClick(_:))
        [successTitleView, successButton].forEach(successView.addSubview)
    }

    func show() {
        alertSetup()
    }

    private func closeAll() {
        selectedVC = nil
        alertIconView.image = nil
        progressIconView.image = nil
        window?.orderOut(nil)
        closeTimer?.invalidate()
        closeTimer = nil
        onFinished?()
    }

    /// Swaps the content keeping the window centered on its current position, inside the screen.
    private func changeView(_ view: NSView) {
        guard let window else { return }
        let current = window.frame
        var frame = NSRect(x: current.minX - (view.frame.width - current.width) / 2,
                           y: current.minY - (view.frame.height - current.height) / 2,
                           width: view.frame.width, height: view.frame.height)
        let visible = NSScreen.main?.visibleFrame ?? frame
        if frame.minX < visible.minX { frame.origin.x = visible.minX }
        if frame.minY < visible.minY { frame.origin.y = visible.minY }
        if frame.maxX > visible.maxX { frame.origin.x = visible.maxX - frame.width }
        if frame.maxY > visible.maxY { frame.origin.y = visible.maxY - frame.height }
        window.setFrame(frame, display: true)
        window.contentView = view
    }

    private func attributed(_ string: String, keyword: String) -> NSAttributedString {
        let result = NSMutableAttributedString(string: string, attributes: [
            .foregroundColor: KXAppThemeHelper.getTitleColor(), .font: NSFont.systemFont(ofSize: 13)])
        let range = (string as NSString).range(of: keyword)
        if range.location != NSNotFound { result.addAttribute(.foregroundColor, value: UNTWColor.blue, range: range) }
        return result
    }

    // MARK: Alert ("app has leftovers")

    private func alertSetup() {
        guard let window else { return }
        alertTitleView.stringValue = UNTWString("McUninstallWindowController_alertSetup_alertTitleView_1")
        let size = String.stringFromDiskSize(UInt64(max(soft.totalSize, 0)))
        let message = String(format: UNTWString("McUninstallWindowController_alertSetup_1553842683_2"),
                             soft.showName.truncatesString(.tail, length: 16), size)
        alertMessageView.attributedStringValue = attributed(message, keyword: size)
        alertIconView.image = soft.icon
        alertView.setFrameSize(initSize)
        let visible = NSScreen.main?.visibleFrame ?? .zero
        let frame = NSRect(x: visible.maxX - initSize.width - 20, y: visible.maxY - initSize.height - 20,
                           width: initSize.width, height: initSize.height)
        window.alphaValue = 0
        window.contentView = alertView
        window.setFrame(frame, display: true)
        window.makeKeyAndOrderFront(nil)
        window.animator().alphaValue = 1
    }

    @objc private func alertCancelClick(_ sender: Any?) { closeAll() }

    @objc private func alertOKClick(_ sender: Any?) {
        guard KXFullDiskAccessManager.getFullDiskAuthorationStatus() == .authorized else {
            openFullDiskAccessSettingGuidePage()
            return
        }
        selectSetup()
    }

    private func selectSetup() {
        if selectedVC == nil {
            selectedVC = UNTrashSelectedViewController()
            selectedVC?.delegate = self
        }
        guard let selectedVC else { return }
        selectedVC.soft = soft
        changeView(selectedVC.view)
    }

    // MARK: Progress / result

    private func beginDelProgress() {
        progressTitleView.stringValue = UNTWString("McUninstallWindowController_beginDelProgress_progressTitleView_1")
        progressIconView.image = soft.icon
        progressLoadingView.doubleValue = 0
        changeView(progressView)
        let size = String.stringFromDiskSize(UInt64(max(soft.selectedSize, 0)))
        let title = String(format: UNTWString("McUninstallWindowController_beginDelProgress_sucessTitle _2"), size)
        successTitleView.attributedStringValue = attributed(title, keyword: size)
        soft.delSelectedItem()
    }

    @objc private func onAppDeleteProgress(_ note: Notification) {
        guard window != nil, (note.object as AnyObject?) === soft else { return }
        progressLoadingView.doubleValue = Double(note.userInfo?[UNUninstallNotice.keyDelProgress] as? Float ?? 0)
        if note.userInfo?[UNUninstallNotice.keyIsDelFinished] as? Bool == true { successSetup() }
    }

    private func successSetup() {
        changeView(successView)
        closeTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.closeAll() }
        }
    }

    @objc private func successOKClick(_ sender: Any?) { closeAll() }

    // MARK: UNTrashSelectedDelegate

    func selectedDidCancel(_ viewController: UNTrashSelectedViewController) { closeAll() }

    func selectedDidDone(_ viewController: UNTrashSelectedViewController, soft: UNLocalApp) { beginDelProgress() }

    private func openFullDiskAccessSettingGuidePage() {
        let controller = GetFullAccessWndController.shareInstance()
        controller.style = .default
        let screen = NSScreen.main?.frame ?? .zero
        controller.setParaentCenterPos(CGPoint(x: screen.midX, y: screen.midY), suceessSeting: nil)
        controller.window?.makeKeyAndOrderFront(nil)
    }
}

// MARK: - McUninstallSelectedViewController

@MainActor
protocol UNTrashSelectedDelegate: AnyObject {
    func selectedDidCancel(_ viewController: UNTrashSelectedViewController)
    func selectedDidDone(_ viewController: UNTrashSelectedViewController, soft: UNLocalApp)
}

/// Port of McUninstallSelectedCellView: the size label slides left when the row shows the Finder button.
final class UNTrashSelectedCellView: NSTableCellView {
    static let sizeNormalX: CGFloat = 215
    static let sizeTrackX: CGFloat = 230

    let checkButton = KXSquareCheckboxButton(frame: NSRect(x: 0, y: 3, width: 24, height: 24))
    let iconView = NSImageView(frame: NSRect(x: 26, y: 7, width: 16, height: 16))
    let nameField = NSTextField(labelWithString: "")
    let sizeField = NSTextField(labelWithString: "")
    weak var outlineView: KXTrackOutlineView?

    var cellRow = -1 {
        didSet { sizeField.frame.origin.x = cellRow == outlineView?.trackRow ? Self.sizeNormalX : Self.sizeTrackX }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: NSRect(x: 0, y: 0, width: 325, height: 30))
        autoresizingMask = [.width, .height]
        checkButton.setButtonType(.switch)
        checkButton.title = ""
        checkButton.autoresizingMask = [.maxXMargin, .minYMargin, .maxYMargin]
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.autoresizingMask = [.maxXMargin, .minYMargin, .maxYMargin]
        nameField.frame = NSRect(x: 45, y: 6, width: 149, height: 17)
        nameField.font = .systemFont(ofSize: 13)
        nameField.textColor = KXAppThemeHelper.getTitleColor()
        nameField.lineBreakMode = .byTruncatingTail
        nameField.autoresizingMask = [.width, .minYMargin, .maxYMargin]
        sizeField.frame = NSRect(x: 235, y: 6, width: 65, height: 17)
        sizeField.font = .systemFont(ofSize: 13)
        sizeField.textColor = KXAppThemeHelper.getTitleColor()
        sizeField.alignment = .right
        sizeField.lineBreakMode = .byClipping
        sizeField.autoresizingMask = [.minXMargin, .minYMargin, .maxYMargin]
        [checkButton, iconView, nameField, sizeField].forEach(addSubview)
        imageView = iconView
        textField = nameField
        NotificationCenter.default.addObserver(self, selector: #selector(trackRowDidChange(_:)), name: KXTrackRowDidChangedNotification, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    deinit { NotificationCenter.default.removeObserver(self) }

    @objc private func trackRowDidChange(_ note: Notification) {
        guard let outlineView, (note.object as AnyObject?) === outlineView else { return }
        var frame = sizeField.frame
        frame.origin.x = cellRow == outlineView.trackRow ? Self.sizeNormalX : Self.sizeTrackX
        sizeField.animator().frame = frame
    }
}

final class UNTrashSelectedViewController: KXBaseViewController, NSOutlineViewDataSource, NSOutlineViewDelegate {
    weak var delegate: UNTrashSelectedDelegate?
    var soft: UNLocalApp? { didSet { if isViewLoaded { setUp() } } }

    private let iconView = NSImageView(frame: NSRect(x: 20, y: 123, width: 50, height: 50))
    private let titleView = UNTWLabel(NSRect(x: 84, y: 113, width: 256, height: 61), size: 13, color: KXAppThemeHelper.getTitleColor(), wraps: true)
    private let listView = KXTrackOutlineView(frame: NSRect(x: 0, y: 0, width: 325, height: 60))
    private let scrollView = KXTrackScrollView(frame: NSRect(x: 25, y: 48, width: 325, height: 60))
    private let checkAllButton = KXSquareCheckboxButton(frame: NSRect(x: 24, y: 12, width: 92, height: 24))
    private let uninstallButton = KXRectangleButton(frame: NSRect(x: 282, y: 14, width: 60, height: 24))
    private let cancelButton = KXBorderButton(frame: NSRect(x: 210, y: 14, width: 60, height: 24))
    private let lineView = NSView(frame: NSRect(x: 20, y: 47, width: 320, height: 1))
    private var showItems: [UNFileItem] = []

    override func loadView() {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 360, height: 192))
        view.autoresizingMask = [.width, .height]
        titleView.autoresizingMask = [.width, .minYMargin]
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.autoresizingMask = [.maxXMargin, .minYMargin]
        checkAllButton.setButtonType(.switch)
        checkAllButton.autoresizingMask = [.maxXMargin, .maxYMargin]
        checkAllButton.target = self
        checkAllButton.action = #selector(checkAllClick(_:))
        lineView.autoresizingMask = [.maxXMargin, .minYMargin]
        cancelButton.autoresizingMask = [.minXMargin, .maxYMargin]
        cancelButton.target = self
        cancelButton.action = #selector(cancelClick(_:))
        cancelButton.keyEquivalent = "\u{1b}"
        uninstallButton.autoresizingMask = [.minXMargin, .maxYMargin]
        uninstallButton.target = self
        uninstallButton.action = #selector(uninstallClick(_:))
        uninstallButton.keyEquivalent = "\r"

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Cell"))
        column.width = 325
        column.maxWidth = 48000
        listView.addTableColumn(column)
        listView.outlineTableColumn = column
        listView.headerView = nil
        listView.rowHeight = 30
        listView.focusRingType = .none
        listView.backgroundColor = .clear
        listView.style = .fullWidth
        listView.floatsGroupRows = false
        listView.indentationPerLevel = 0
        listView.dataSource = self
        listView.delegate = self
        scrollView.borderType = .noBorder
        scrollView.autohidesScrollers = true
        scrollView.hasHorizontalScroller = false
        scrollView.drawsBackground = false
        scrollView.verticalScroller = MMScroller()
        scrollView.autoresizingMask = [.width, .maxYMargin]
        scrollView.documentView = listView

        [titleView, iconView, checkAllButton, lineView, cancelButton, uninstallButton, scrollView].forEach(view.addSubview)
        self.view = view

        if let image = NSImage(named: "btn_showInFinder") {
            let show = NSButton(frame: NSRect(x: listView.frame.width - image.size.width - 15, y: 0, width: image.size.width, height: image.size.height))
            show.autoresizingMask = .minXMargin
            show.isBordered = false
            show.setButtonType(.toggle)
            show.image = image
            show.target = self
            show.action = #selector(showInFinder(_:))
            listView.overView = show
        }
        listView.hideGroupMark = true
        checkAllButton.title = UNTWString("ButtonSelectAll")
        checkAllButton.setFontColor(UNTWColor.title)
        uninstallButton.title = UNTWString("ButtonUninstall")
        cancelButton.title = UNTWString("ButtonCancel")
        KXAppThemeHelper.setDivideLineColorFor(lineView)
        setUp()
    }

    private func setUp() {
        iconView.image = nil
        titleView.stringValue = ""
        checkAllButton.state = .on
        guard let soft else { return }
        showItems = soft.fileItemGroup.flatMap(\.filePaths)
        // "Other" files start unchecked.
        for item in showItems {
            item.isSelected = item.type != .other
            if item.type == .other { checkAllButton.state = .off }
        }
        listView.reloadData()
        listView.expandItem(nil, expandChildren: true)
        refreshText()
        iconView.image = soft.icon
    }

    private func refreshText() {
        guard let soft else { return }
        var selectedOne = false
        var count = 0
        var size = 0
        for group in soft.fileItemGroup where group.selectedState != .off {
            selectedOne = true
            count += group.selectedCount
            size += group.selectedSize
        }
        uninstallButton.isEnabled = selectedOne
        let countString = "\(count)"
        let sizeString = String.stringFromDiskSize(UInt64(max(size, 0)))
        // Truncated so a long name can't push the numbers out.
        let appName = soft.showName.truncatesString(.tail, length: 16)
        let title = String(format: UNTWString("McUninstallSelectedViewController_refreshText_titleString_1"), appName, countString, sizeString)
        let attributed = NSMutableAttributedString(string: title, attributes: [
            .foregroundColor: KXAppThemeHelper.getTitleColor(), .font: NSFont.systemFont(ofSize: 13)])
        // Look for the count after removing the name, which may itself contain the digits.
        let withoutName = title.replacingOccurrences(of: appName, with: "") as NSString
        let tempRange = withoutName.range(of: countString)
        if tempRange.location != NSNotFound {
            let range = NSRange(location: tempRange.location + (appName as NSString).length, length: tempRange.length)
            if NSMaxRange(range) <= (title as NSString).length { attributed.addAttribute(.foregroundColor, value: UNTWColor.blue, range: range) }
        }
        let sizeRange = (title as NSString).range(of: sizeString)
        if sizeRange.location != NSNotFound { attributed.addAttribute(.foregroundColor, value: UNTWColor.blue, range: sizeRange) }
        titleView.attributedStringValue = attributed
    }

    @objc private func showInFinder(_ sender: Any?) {
        let row = listView.trackRow
        guard row != -1, let item = listView.item(atRow: row) as? UNFileItem else { return }
        NSWorkspace.shared.selectFile(item.path, inFileViewerRootedAtPath: UNPath.deletingLast(item.path))
    }

    @objc private func checkCellClick(_ sender: NSButton) {
        let row = listView.row(for: sender)
        guard row >= 0, let item = listView.item(atRow: row) as? UNFileItem else { return }
        item.isSelected.toggle()
        listView.reloadItem(item)
        checkAllButton.state = showItems.allSatisfy(\.isSelected) ? .on : .off
        refreshText()
    }

    private var otherFileItems: [UNFileItem] { showItems.filter { $0.type == .other } }

    /// "Other" items are only removed after the user saw their full paths.
    private func confirmOtherItems(_ others: [UNFileItem]) -> Bool {
        guard !others.isEmpty else { return true }
        let alert = NSAlert()
        alert.messageText = UNTWString("确认同时清理「其他」文件？")
        alert.informativeText = others.map(\.path).filter { !$0.isEmpty }.joined(separator: "\n")
        alert.addButton(withTitle: UNTWString("确认"))
        alert.addButton(withTitle: UNTWString("取消"))
        alert.alertStyle = .warning
        return alert.runModal() == .alertFirstButtonReturn
    }

    @objc private func checkAllClick(_ sender: Any?) {
        let turningOn = checkAllButton.state == .on
        if turningOn && !confirmOtherItems(otherFileItems) {
            showItems.forEach { $0.isSelected = $0.type != .other }
            checkAllButton.state = .off
            listView.reloadData()
            refreshText()
            return
        }
        showItems.forEach { $0.isSelected = checkAllButton.state == .on }
        listView.reloadData()
        refreshText()
    }

    @objc private func cancelClick(_ sender: Any?) { delegate?.selectedDidCancel(self) }

    @objc private func uninstallClick(_ sender: Any?) {
        guard let soft, confirmOtherItems(showItems.filter { $0.isSelected && $0.type == .other }) else { return }
        delegate?.selectedDidDone(self, soft: soft)
    }

    // MARK: NSOutlineViewDataSource / Delegate

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int { item == nil ? showItems.count : 0 }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any { showItems[index] }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool { false }

    func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat { 30 }

    func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool { false }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let fileItem = item as? UNFileItem else { return nil }
        let id = NSUserInterfaceItemIdentifier("Cell")
        let cell = outlineView.makeView(withIdentifier: id, owner: nil) as? UNTrashSelectedCellView ?? {
            let created = UNTrashSelectedCellView(frame: .zero)
            created.identifier = id
            return created
        }()
        cell.outlineView = listView
        cell.cellRow = listView.row(forItem: item)
        cell.checkButton.target = self
        cell.checkButton.action = #selector(checkCellClick(_:))
        cell.checkButton.state = fileItem.isSelected ? .on : .off
        cell.iconView.image = fileItem.icon
        // "Other" and launchd items show their full path so they can be told apart.
        cell.nameField.stringValue = fileItem.type == .other || fileItem.type == .daemon ? fileItem.path : fileItem.name
        cell.sizeField.stringValue = String.stringFromDiskSize(UInt64(max(fileItem.size, 0)))
        return cell
    }
}

// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Smart Clean as driven by the KoiX dashboard: the dashboard path of
/// KXCleanScanViewController (scan / clean state machine) merged with
/// KXCleanBigViewController (the review outline the dashboard embeds).
@MainActor
final class SCSmartCleanController: NSObject {
    /// Called on the main queue whenever `SCCleanerDataCenter.shared.status` changes.
    var dashboardDidChange: (() -> Void)?
    /// Selected bytes whenever review check boxes change.
    var selectionChanged: ((UInt64) -> Void)?
    /// Window for sheets and the permission windows.
    weak var hostWindow: NSWindow?

    private let scrollView: NSScrollView
    private let outlineView: NSOutlineView

    /// The review outline (scanResultScrollView); the dashboard re-parents it.
    var reviewList: NSScrollView { scrollView }

    // KXCleanScanViewController state
    private var categoryArray: [SCCategoryItem] = []
    private var isParseEnd = false
    private var dashboardScanPending = false
    private var currentScanStop = false
    private var currentCleanStop = false
    private var totalSize: UInt64 = 0
    private var totalSelectedSize: UInt64 = 0
    private var removeSize: UInt64 = 0
    private var cleanProgress: Float = 0
    private var sysSelectSize: UInt64 = 0
    private var appSelectSize: UInt64 = 0
    private var intSelectSize: UInt64 = 0
    private var scanFileNums = 0
    private var cleanFileNums = 0
    private var scanTime: Double = 0
    private var cleanTime: Double = 0
    private var startTimeInterval: TimeInterval = 0
    private var isShowedFullAccessWhenFirstInstallation = false
    private var preScanAccessShown = false
    private var reviewAccessShown = false
    /// Presenter of the first-launch Full Disk Access alert (the original presented it from the scan view).
    private var alertPresenter: NSViewController?

    // KXCleanBigViewController state
    private var reviewCategories: [SCCategoryItem] = []

    private static let fullAccessCountKey = "kKXFullAccessDisplayAfterInstallation_Count"
    private static let fullAccessBootTimeKey = "kKXFullAccessDisplayAfterInstallation_LastBootTime"
    private static let fullAccessMaxDisplay = 2
    private static let downloadSubItemID = "1007"

    override init() {
        scrollView = NSScrollView(frame: NSRect(x: 0, y: 1, width: 1000, height: 442))
        outlineView = NSOutlineView(frame: NSRect(x: 0, y: 0, width: 1000, height: 417))
        super.init()
        let center = SCCleanerDataCenter.shared
        center.authStatus = KXFullDiskAccessManager.getFullDiskAuthorationStatus()
        _ = SCAppSandboxHelper.shared
        buildReviewList()
        NotificationCenter.default.addObserver(self, selector: #selector(cleanItemParseEnd(_:)),
                                               name: .scCleanXMLItemParseEnd, object: nil)
        // Parse the rule file.
        DispatchQueue.global(qos: .userInitiated).async { _ = SCCleanManager.shared }
        // KXCleanScanViewController -viewDidLoad: ask once for Full Disk Access (after hostWindow is set).
        DispatchQueue.main.async { [weak self] in self?.showFirstLaunchFullDiskAccessIfNeeded() }
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - Status

    private var cleanStatus: SCCleanStatus {
        get { SCCleanerDataCenter.shared.status }
        set {
            SCCleanerDataCenter.shared.status = newValue
            if let dashboardDidChange { DispatchQueue.main.async(execute: dashboardDidChange) }
        }
    }

    private var centerPoint: CGPoint {
        guard let frame = hostWindow?.frame else {
            let screen = NSScreen.main?.frame ?? .zero
            return CGPoint(x: screen.midX, y: screen.midY)
        }
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    // MARK: - Dashboard entry points

    func startScan() {
        if shouldShowFullDiskPrivacySettingPage() {
            let defaults = UserDefaults.standard
            defaults.set(defaults.integer(forKey: Self.fullAccessCountKey) + 1, forKey: Self.fullAccessCountKey)
            defaults.set(Self.bootTime(), forKey: Self.fullAccessBootTimeKey)
            showFullDiskPrivacySettingPage()
            return
        }
        let center = SCCleanerDataCenter.shared
        if center.isScanning { return }
        center.isScanning = true
        center.authStatus = KXFullDiskAccessManager.getFullDiskAuthorationStatus()
        scanFileNums = 0
        startTimeInterval = Date().timeIntervalSince1970
        center.totalSelectSize = 0
        center.progressValue = 0
        center.startScanTime = Int(Date().timeIntervalSince1970)
        center.totalSize = 0
        currentScanStop = false
        cleanStatus = .scanProgress
        dashboardScanPending = true
        beginDashboardScanIfReady()
    }

    func stopScan() {
        if dashboardScanPending {
            dashboardScanPending = false
            SCCleanerDataCenter.shared.isScanning = false
            jumpToMainPage()
            return
        }
        SCCleanManager.shared.stopScan()
        currentScanStop = true
        SCCleanerDataCenter.shared.isScanning = false
    }

    /// Back to the main page; the rules are copied again for the next scan.
    func backAction() {
        reParseTheXml()
        jumpToMainPage()
    }

    func cleanReviewedSelection() {
        let center = SCCleanerDataCenter.shared
        if cleanStatus != .scanResult || center.isCleanning || center.totalSelectSize == 0 { return }
        removeSize = 0
        cleanProgress = 0
        refreshSelectSize()
        center.cleanLeftSize = center.totalSelectSize
        center.startCleanTime = Int(Date().timeIntervalSince1970)
        center.progressValue = 0
        center.isCleanning = true
        startSmallClean()
    }

    /// Samples the progress while a job runs (the dashboard polls it).
    func refreshDashboardProgress() {
        let center = SCCleanerDataCenter.shared
        if cleanStatus == .scanProgress {
            let progress = categoryArray.reduce(Float(0)) { $0 + $1.progressValue }
            center.progressValue = Double(progress / Float(max(categoryArray.count, 1)))
        } else if cleanStatus == .cleanProgress {
            center.progressValue = Double(cleanProgress)
            center.cleanLeftSize = center.totalSelectSize - min(removeSize, center.totalSelectSize)
        }
    }

    func prepareReview() {
        outlineView.reloadData()
        outlineView.scrollToBeginningOfDocument(nil)
        setRemoveButtonState()
    }

    // MARK: - Scan flow

    private func beginDashboardScanIfReady() {
        guard dashboardScanPending, isParseEnd else { return }
        dashboardScanPending = false
        isParseEnd = false
        reviewStartScan()
        let items = categoryArray
        DispatchQueue.global(qos: .userInitiated).async {
            SCCleanManager.shared.customStartScan(self, array: items)
            DispatchQueue.main.async {
                if self.cleanStatus == .scanProgress && self.currentScanStop {
                    SCCleanManager.shared.stopScan()
                }
            }
        }
    }

    private func jumpToMainPage() {
        cleanStatus = .mainPage
        totalSize = 0
        totalSelectedSize = 0
        removeSize = 0
    }

    private func reParseTheXml() {
        DispatchQueue.global().async { SCCleanManager.shared.parseCleanXMLItem() }
    }

    // Posted from SCCleanManager's background parse, so this must not assume the main actor.
    @objc nonisolated private func cleanItemParseEnd(_ notification: Notification) {
        // Fresh copies made for this notification; only the main queue uses them from here on.
        nonisolated(unsafe) let array = notification.object as? [SCCategoryItem]
        DispatchQueue.main.async {
            guard let array, !array.isEmpty else { return }
            self.categoryArray = array
            SCCleanerDataCenter.shared.setCategoryArray(array)
            self.isParseEnd = true
            self.beginDashboardScanIfReady()
        }
    }

    private func refreshSelectSize() {
        startTimeInterval = Date().timeIntervalSince1970
        let center = SCCleanerDataCenter.shared
        for category in categoryArray {
            switch category.categoryID {
            case "1":
                sysSelectSize = category.resultSelectedFileSize()
                center.sysSelectSize = sysSelectSize
            case "2":
                appSelectSize = category.resultSelectedFileSize()
                center.appSelectSize = appSelectSize
            case "3":
                intSelectSize = category.resultSelectedFileSize()
                center.intSelectSize = intSelectSize
            default:
                break
            }
        }
    }

    private func startSmallClean() {
        let center = SCCleanerDataCenter.shared
        guard center.needTipUserSaveSubcateStatus() else {
            startCleanFunction()
            return
        }
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = KXL("下次要按这次的调整来清理吗？", "Cleaner")
        alert.informativeText = KXL("如果不需要，将不会记住这次更改，会恢复默认勾选项！", "Cleaner")
        alert.addButton(withTitle: KXL("不用", "Cleaner"))
        alert.addButton(withTitle: KXL("需要", "Cleaner"))
        let finish: (NSApplication.ModalResponse) -> Void = { response in
            if response == .alertSecondButtonReturn { center.storeSubcateArrToDb() }
            self.startCleanFunction()
        }
        if let hostWindow {
            alert.beginSheetModal(for: hostWindow, completionHandler: finish)
        } else {
            finish(alert.runModal())
        }
    }

    private func startCleanFunction() {
        cleanStatus = .cleanProgress
        SCCleanManager.shared.startCleaner()
    }

    // MARK: - Full Disk Access

    private static func bootTime() -> Date {
        var boot = timeval()
        var size = MemoryLayout<timeval>.stride
        var mib: [Int32] = [CTL_KERN, KERN_BOOTTIME]
        if sysctl(&mib, 2, &boot, &size, nil, 0) != 0 { return Date(timeIntervalSince1970: 0) }
        return Date(timeIntervalSince1970: TimeInterval(boot.tv_sec) + TimeInterval(boot.tv_usec) / 1_000_000)
    }

    /// macOS 14+: suggest Full Disk Access before a scan, at most twice and once per boot.
    private func shouldShowFullDiskPrivacySettingPage() -> Bool {
        guard #available(macOS 14.0, *) else { return false }
        if isShowedFullAccessWhenFirstInstallation { return false }
        if KXFullDiskAccessManager.getFullDiskAuthorationStatus() == .authorized { return false }
        if UserDefaults.standard.integer(forKey: Self.fullAccessCountKey) >= Self.fullAccessMaxDisplay { return false }
        let lastBootTime = UserDefaults.standard.object(forKey: Self.fullAccessBootTimeKey) as? Date
        if lastBootTime == Self.bootTime() { return false }
        return true
    }

    private func showFullDiskPrivacySettingPage() {
        let controller = GetFullAccessWndController.shareInstance()
        if !preScanAccessShown {
            preScanAccessShown = true
            controller.style = .preScan
            controller.setParaentCenterPos(centerPoint, suceessSeting: nil)
        }
        controller.window?.makeKeyAndOrderFront(nil)
    }

    private func showFirstLaunchFullDiskAccessIfNeeded() {
        guard FullDiskAccessPermissionViewController.needShowRequestFullDiskAccessPermissionAlert() else { return }
        let presenter = NSViewController()
        presenter.view = NSView(frame: hostWindow?.contentView?.bounds ?? NSRect(x: 0, y: 0, width: 1000, height: 618))
        alertPresenter = presenter
        FullDiskAccessPermissionViewController.showFullDiskAccessRequestIfNeeded(withParentController: presenter,
                                                                                sourceType: .mainCleanerSmallView)
        isShowedFullAccessWhenFirstInstallation = true
    }

    /// "Grant access" in a sub category row (KXCleanBigViewController -showFullDiskPrivacySettingPage).
    private func showReviewFullDiskPrivacySettingPage() {
        let controller = GetFullAccessWndController.shareInstance()
        if !reviewAccessShown {
            reviewAccessShown = true
            controller.setParaentCenterPos(centerPoint, suceessSeting: nil)
        }
        controller.window?.makeKeyAndOrderFront(nil)
    }

    // MARK: - Not cleaned report

    private func reportNotCleaned(_ paths: [String]) {
        guard !paths.isEmpty else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = KXL("部分文件未能清理", "Cleaner")
        var lines = Array(paths.prefix(20))
        if paths.count > lines.count {
            lines.append(String(format: KXL("以及另外 %lu 条路径", "Cleaner"), paths.count - lines.count))
        }
        alert.informativeText = KXL("清理这些文件需要管理员权限，已跳过：", "Cleaner") + "\n" + lines.joined(separator: "\n")
        alert.addButton(withTitle: KXL("好", "Cleaner"))
        if let hostWindow {
            alert.beginSheetModal(for: hostWindow, completionHandler: nil)
        } else {
            alert.runModal()
        }
    }
}

// MARK: - SCCleanManagerDelegate

extension SCSmartCleanController: SCCleanManagerDelegate {
    func scanCategoryStart(_ item: SCCategoryItem) {
        item.showHighlight = true
        item.isScanning = true
    }

    func scanSubCategoryDidStart(_ subItem: SCCategorySubItem) {
        subItem.isScanning = true
    }

    func scanSubCategoryDidEnd(_ subItem: SCCategorySubItem) {
        subItem.isScanning = false
        subItem.isScaned = true
        totalSize += subItem.resultFileSize()
        totalSelectedSize += subItem.resultSelectedFileSize()
        SCCleanerDataCenter.shared.totalSize = totalSize
        SCCleanerDataCenter.shared.totalSelectSize = totalSelectedSize
    }

    func scanCategoryDidEnd(_ item: SCCategoryItem) {
        item.isScanning = false
        scanFileNums += item.scanFileNums()
        SCCleanerDataCenter.shared.scanFileNumss = scanFileNums
    }

    func scanCategoryAllDidEnd(_ num: Int64) {
        let center = SCCleanerDataCenter.shared
        center.isScanning = false
        scanTime = Date().timeIntervalSince1970 - startTimeInterval
        center.scanTimess = scanTime
        currentScanStop = true
        if SCCleanManager.shared.isStopScan() {
            backAction()
            return
        }
        cleanStatus = totalSize > 0 ? .scanResult : .scanNoResult

        var sysSize: UInt64 = 0, appSize: UInt64 = 0, intSize: UInt64 = 0
        for category in categoryArray {
            if category.categoryID == "1" { sysSize = category.resultFileSize() }
            else if category.categoryID == "2" { appSize = category.resultFileSize() }
            else if category.categoryID == "3" { intSize = category.resultFileSize() }
        }
        let record = (totalSize, scanFileNums, Int(scanTime))
        DispatchQueue.global().async {
            center.addCleanRecord(totalSize: record.0, sysSize: sysSize, appSize: appSize, intSize: intSize,
                                  cleanType: .scan, fileNum: record.1, oprateTime: record.2)
        }
        // Auto-adapted apps (category 2) without results are dropped before the review.
        center.removeSoftAdaptSubItemSizeIsZero()
    }

    func cleanCategoryStart(_ categoryItem: SCCategoryItem?) {
        categoryItem?.isCleanning = true
        categoryItem?.showHignlightClean = true
    }

    func cleanCategoryEnd(_ categoryItem: SCCategoryItem?) {
        guard let categoryItem else { return }
        categoryItem.removeAllResultItem()
        categoryItem.isCleanning = false
        switch categoryItem.categoryID {
        case "1": sysSelectSize = 0
        case "2": appSelectSize = 0
        case "3": intSelectSize = 0
        default: break
        }
    }

    func cleanProgressInfo(_ value: Float, item: SCCategoryItem?, path: String?, totalSize: UInt64) {
        if let path, !path.isEmpty { removeSize += totalSize }
        cleanProgress = value
    }

    func cleanSubCategoryStart(_ subCategoryItem: SCCategorySubItem?) {
        subCategoryItem?.isCleanning = true
    }

    func cleanSubCategoryEnd(_ subCategoryItem: SCCategorySubItem?) {
        subCategoryItem?.isCleanning = false
    }

    func cleanFileNums(_ cleanFileNums: Int) {
        self.cleanFileNums = cleanFileNums
    }

    func cleanDidCancel() {
        SCCleanerDataCenter.shared.isCleanning = false
        currentCleanStop = true
        if cleanStatus != .cleanProgress { return }
        cleanStatus = .scanResult
    }

    func cleanResultDidEnd(_ totalSize: UInt64, leftSize: UInt64, notCleaned: [String]) {
        let center = SCCleanerDataCenter.shared
        center.isCleanning = false
        currentCleanStop = true
        cleanTime = Date().timeIntervalSince1970 - startTimeInterval
        totalSelectedSize = center.totalSelectSize
        let record = (totalSelectedSize, sysSelectSize, appSelectSize, intSelectSize, scanFileNums, Int(cleanTime))
        DispatchQueue.global().async {
            center.addCleanRecord(totalSize: record.0, sysSize: record.1, appSize: record.2, intSize: record.3,
                                  cleanType: .remove, fileNum: record.4, oprateTime: record.5)
        }
        cleanStatus = .cleanResult
        center.authStatus = KXFullDiskAccessManager.getFullDiskAuthorationStatus()
        let cleaned = totalSize - min(totalSize, leftSize)
        KXSharedDefaults.post(KXConstants.Notification.cleanFinished, userInfo: ["size": NSNumber(value: cleaned)])
        reportNotCleaned(notCleaned)
    }
}

// MARK: - Review outline (KXCleanBigViewController)

extension SCSmartCleanController: NSOutlineViewDataSource, NSOutlineViewDelegate {
    private func buildReviewList() {
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.horizontalScrollElasticity = .none
        scrollView.usesPredominantAxisScrolling = false
        scrollView.autoresizingMask = [.maxXMargin, .minYMargin]
        scrollView.verticalScroller = SCCleanerScroller()
        scrollView.backgroundColor = KXAppThemeHelper.getMainBgColor()
        scrollView.contentView.drawsBackground = false

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("SCReviewColumn"))
        column.width = 968
        column.minWidth = 40
        column.maxWidth = 1000
        column.resizingMask = [.autoresizingMask, .userResizingMask]
        outlineView.addTableColumn(column)
        outlineView.outlineTableColumn = column
        outlineView.style = .plain
        outlineView.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        outlineView.intercellSpacing = NSSize(width: 3, height: 2)
        outlineView.indentationPerLevel = 16
        outlineView.allowsMultipleSelection = false
        outlineView.allowsExpansionToolTips = true
        outlineView.autosaveTableColumns = false
        outlineView.headerView = nil
        outlineView.focusRingType = .none
        outlineView.autoresizingMask = [.width, .height]
        outlineView.backgroundColor = NSColor(named: "view_bg_color") ?? .white
        outlineView.dataSource = self
        outlineView.delegate = self
        // A single click expands or collapses the row.
        outlineView.target = self
        outlineView.action = #selector(clickExpandOrShrink)
        scrollView.documentView = outlineView
        scrollView.isHidden = true
    }

    /// START_TO_SCAN: show the categories expanded.
    private func reviewStartScan() {
        reviewCategories = SCCleanerDataCenter.shared.getCategoryArray()
        outlineView.reloadData()
        let items = (0..<reviewCategories.count).compactMap { outlineView.item(atRow: $0) }
        for item in items { outlineView.expandItem(item, expandChildren: false) }
    }

    @objc private func clickExpandOrShrink() {
        let row = outlineView.clickedRow
        guard row >= 0, let item = outlineView.item(atRow: row) else { return }
        if let result = item as? SCResultItem, result.resultItemArray().isEmpty { return }
        if outlineView.isItemExpanded(item) {
            outlineView.animator().collapseItem(item)
        } else {
            outlineView.animator().expandItem(item)
        }
    }

    private func setRemoveButtonState() {
        let center = SCCleanerDataCenter.shared
        center.refreshTotalSelectSize()
        selectionChanged?(center.totalSelectSize)
    }

    // MARK: Check boxes

    /// Check box states (unscanned sub items have none during a scan).
    private func refreshOutlineViewResult(_ item: SCBaseItem, cellView: SCBaseCellView?) {
        guard let checkButton = cellView?.checkButton else { return }
        checkButton.state = item.state
        var tempItem: SCBaseItem = item
        while let parent = outlineView.parent(forItem: tempItem) as? SCCategoryItem {
            if let sub = tempItem as? SCCategorySubItem {
                checkButton.isHidden = !(sub.isScaned || sub.isScanning)
                if sub.resultItemArray().isEmpty {
                    checkButton.state = .off
                    if sub.isScaned { checkButton.state = sub.state }
                }
            }
            tempItem = parent
        }
    }

    private func addBaseSubItemRow(_ indexSet: inout IndexSet, item: SCBaseItem) {
        for sub in item.subItemArray() {
            let row = outlineView.row(forItem: sub)
            if row != -1 { indexSet.insert(row) }
            addBaseSubItemRow(&indexSet, item: sub)
        }
    }

    /// Refreshes the parents' states and the visible rows below and above `curRow`.
    @discardableResult
    private func refreshItemState(_ curRow: Int) -> SCCategoryItem? {
        guard let item = outlineView.item(atRow: curRow) as? SCBaseItem else { return nil }
        var reloadIndex = IndexSet(integer: curRow)
        var tempItem: SCBaseItem = item
        if tempItem is SCCategorySubItem { recordSelection(tempItem) }
        var categoryItem: SCCategoryItem?
        while true {
            guard let parent = outlineView.parent(forItem: tempItem) as? SCBaseItem else {
                categoryItem = tempItem as? SCCategoryItem
                break
            }
            tempItem = parent
            tempItem.refreshStateValue()
            if tempItem is SCCategorySubItem { recordSelection(tempItem) }
            let row = outlineView.row(forItem: tempItem)
            if row != -1 { reloadIndex.insert(row) }
        }
        addBaseSubItemRow(&reloadIndex, item: item)
        for index in reloadIndex {
            guard let rowView = outlineView.rowView(atRow: index, makeIfNecessary: false) as? SCResultTableRowView,
                  let rowItem = outlineView.item(atRow: index) else { continue }
            outlineView.reloadItem(rowItem)
            rowView.moveExpandButtonToFront()
            if let baseItem = rowItem as? SCBaseItem {
                refreshOutlineViewResult(baseItem, cellView: rowView.numberOfColumns > 0 ? rowView.view(atColumn: 0) as? SCBaseCellView : nil)
            }
        }
        return categoryItem
    }

    @objc private func checkButtonAction(_ sender: NSButton) {
        if sender.state == .mixed { sender.state = .on }
        let row = outlineView.row(for: sender)
        guard row != -1, let item = outlineView.item(atRow: row) as? SCBaseItem else { return }
        let center = SCCleanerDataCenter.shared
        if center.isCleanning || center.isScanning {
            if let sub = item as? SCCategorySubItem, !sub.isScanning, !sub.isScaned {
                sender.state = .off
                return
            }
            sender.state = item.state
            return
        }
        if sender.state == .on { showAlertIfNeededWhenSelectItem(item, control: sender) }

        if let sub = item as? SCCategorySubItem, sub.isScaned {
            // Remembered selection (asked about when cleaning).
            if sender.state == .on && sub.subCategoryID != Self.downloadSubItemID {
                center.addSubcateStatusToDatabase(sub.subCategoryID, selectStatus: .select)
            } else {
                center.addSubcateStatusToDatabase(sub.subCategoryID, selectStatus: .deselect)
            }
            if sub.showAction && sender.state == .on && sub.defaultState != .off {
                // Refresh the children first; once mixed they could not be refreshed.
                sub.state = sender.state
                sender.state = sub.defaultState
            }
        } else if let action = item as? SCActionItem {
            center.addSubcateStatusToDatabase(action.actionID, selectStatus: sender.state == .on ? .select : .deselect)
        }

        item.state = sender.state
        let categoryItem = refreshItemState(row)
        var itemCheckDict = SCDataCenter.object(forKey: "CleanItemCheck") as? [String: Any] ?? [:]
        if let categoryItem {
            if !categoryItem.showResult {
                for sub in categoryItem.m_categorySubItemArray {
                    if sub.showAction {
                        for action in sub.m_actionItemArray {
                            if let id = action.actionID { itemCheckDict[id] = action.state.rawValue }
                        }
                    }
                    if let id = sub.subCategoryID { itemCheckDict[id] = sub.state.rawValue }
                }
            }
            if let id = categoryItem.categoryID { itemCheckDict[id] = categoryItem.state.rawValue }
        }
        SCDataCenter.setObject(itemCheckDict, forKey: "CleanItemCheck")
        setRemoveButtonState()
    }

    /// KXCleanBigViewController -refreshStateValue: records the pending selection of sub items and actions.
    private func recordSelection(_ item: SCBaseItem) {
        let center = SCCleanerDataCenter.shared
        var on = 0, mixed = 0, total = 0
        func count(_ children: [SCBaseItem]) {
            for child in children {
                if child.state == .on { on += 1 } else if child.state == .mixed { mixed += 1 }
            }
            total = children.count
        }
        if let sub = item as? SCCategorySubItem {
            if sub.showAction {
                for action in sub.m_actionItemArray { recordSelection(action) }
                count(sub.m_actionItemArray)
            } else {
                count(sub.resultItemArray())
            }
            let id = sub.subCategoryID
            let allOn = total == 0 ? sub.m_stateValue != .off : on == total
            if allOn && id != Self.downloadSubItemID {
                center.addSubcateStatusToDatabase(id, selectStatus: .select)
            } else {
                center.addSubcateStatusToDatabase(id, selectStatus: .deselect)
            }
        } else if let action = item as? SCActionItem {
            count(action.m_resultItemArray)
            let allOn = total == 0 ? action.m_stateValue != .off : on == total
            center.addSubcateStatusToDatabase(action.actionID, selectStatus: allOn ? .select : .deselect)
        }
    }

    /// Downloads may hold important files: confirm before selecting them.
    private func showAlertIfNeededWhenSelectItem(_ item: SCBaseItem, control button: NSButton) {
        guard let sub = item as? SCCategorySubItem, sub.subCategoryID == Self.downloadSubItemID else { return }
        UserDefaults.standard.set(true, forKey: "KXCLEAN_DOWNLOAD_SELECT_ALL_ALERT_SHOWED")
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = KXL("是否删除下载文件", "Cleaner")
        alert.informativeText = KXL("下载文件可能包含重要文件。例如通过浏览器下载的文件，请确认后勾选", "Cleaner")
        alert.addButton(withTitle: KXL("确认勾选", "Cleaner"))
        alert.addButton(withTitle: KXL("取消", "Cleaner"))
        let handler: (NSApplication.ModalResponse) -> Void = { [weak self, weak button] response in
            guard response != .alertFirstButtonReturn, let button else { return }
            button.state = .off
            self?.checkButtonAction(button)
        }
        if let window = scrollView.window ?? hostWindow {
            alert.beginSheetModal(for: window, completionHandler: handler)
        } else {
            handler(alert.runModal())
        }
    }

    // MARK: NSOutlineViewDataSource

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        guard let item else { return reviewCategories.count }
        switch item {
        case let category as SCCategoryItem:
            return category.showResult ? category.resultItemArray().count : category.m_categorySubItemArray.count
        case let sub as SCCategorySubItem:
            return sub.showAction ? sub.m_actionItemArray.count : sub.resultItemArray().count
        case let action as SCActionItem:
            return action.subItemArray().count
        case let result as SCResultItem:
            return result.subResults.count
        default:
            return 0
        }
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        guard let item else { return reviewCategories[index] }
        switch item {
        case let sub as SCCategorySubItem:
            return sub.showAction ? sub.m_actionItemArray[index] : sub.resultItemArray()[index]
        case let action as SCActionItem:
            return action.resultItemArray()[index]
        case let category as SCCategoryItem:
            if !category.showResult { return category.m_categorySubItemArray[index] }
            return category.resultItemArray()[index]
        case let result as SCResultItem:
            return result.subResults[index]
        default:
            return item
        }
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        switch item {
        case let category as SCCategoryItem:
            return !category.m_categorySubItemArray.isEmpty || !category.resultItemArray().isEmpty
        case let sub as SCCategorySubItem:
            if sub.showAction {
                return sub.isScaned && !sub.m_actionItemArray.isEmpty
            }
            if SCCleanerDataCenter.shared.isCleanning || sub.isScanning { return false }
            return !sub.resultItemArray().isEmpty
        case let action as SCActionItem:
            return !action.subItemArray().isEmpty
        case let result as SCResultItem:
            return !result.subResults.isEmpty
        default:
            return false
        }
    }

    func outlineView(_ outlineView: NSOutlineView, objectValueFor tableColumn: NSTableColumn?, byItem item: Any?) -> Any? {
        item
    }

    // MARK: NSOutlineViewDelegate

    func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
        SCResultTableRowView(frame: .zero)
    }

    func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat {
        item is SCCategoryItem ? 40 : 30
    }

    func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool { false }

    func outlineView(_ outlineView: NSOutlineView, isGroupItem item: Any) -> Bool { false }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let item = item as? SCBaseItem else { return nil }
        let cell: SCBaseCellView
        switch item {
        case is SCCategoryItem:
            cell = outlineView.makeView(withIdentifier: SCCellIdentifier.category, owner: self) as? SCBaseCellView ?? SCCategoryCellView()
        case is SCCategorySubItem:
            let sub = outlineView.makeView(withIdentifier: SCCellIdentifier.subCategory, owner: self) as? SCSubCategoryCellView
                ?? SCSubCategoryCellView()
            sub.showFullDiskAccess = { [weak self] in self?.showReviewFullDiskPrivacySettingPage() }
            cell = sub
        case is SCActionItem:
            cell = outlineView.makeView(withIdentifier: SCCellIdentifier.action, owner: self) as? SCBaseCellView ?? SCActionItemCellView()
        default:
            cell = outlineView.makeView(withIdentifier: SCCellIdentifier.result, owner: self) as? SCBaseCellView ?? SCResultCellView()
        }
        cell.checkButton?.target = self
        cell.checkButton?.action = #selector(checkButtonAction(_:))
        refreshOutlineViewResult(item, cellView: cell)
        cell.setCellData(item)
        return cell
    }
}

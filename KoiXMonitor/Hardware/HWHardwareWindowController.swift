// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of LemonHardwareViewController (LemonHardwareViewController.xib recreated in code: 780×482).
final class HWHardwareViewController: KXBaseViewController, NSOutlineViewDelegate, NSOutlineViewDataSource,
    HWHardwareCellViewDelegate {
    private static let cellIdentifier = NSUserInterfaceItemIdentifier("HardwareCellView")
    private static let moreCellIdentifier = NSUserInterfaceItemIdentifier("HardwareMoreCellView")
    private static let electricCellIdentifier = NSUserInterfaceItemIdentifier("HardwareElectircCellView")

    private var dataSource: [HWHardwareModel] = []
    private let scrollView = NSScrollView(frame: NSRect(x: 39, y: 38, width: 703, height: 328))
    private let outlineView = NSOutlineView(frame: NSRect(x: 0, y: 0, width: 703, height: 303))
    private let titleLineView = NSView()
    private let nameLabel = NSTextField.labelWithStringCompat("")
    private let descLabel = NSTextField.labelWithStringCompat("")
    private let progressView = NSProgressIndicator()
    private var updateBattTimer: Timer?

    override func loadView() {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 780, height: 482))
        view.autoresizingMask = [.maxXMargin, .minYMargin]
        self.view = view

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("xan-GE-k4V"))
        column.width = 671
        column.minWidth = 40
        column.maxWidth = 1000
        column.resizingMask = [.autoresizingMask, .userResizingMask]
        outlineView.addTableColumn(column)
        outlineView.outlineTableColumn = column
        outlineView.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        outlineView.allowsMultipleSelection = false
        outlineView.autosaveTableColumns = false
        outlineView.rowSizeStyle = .default
        outlineView.intercellSpacing = NSSize(width: 3, height: 2)
        outlineView.indentationPerLevel = 16
        outlineView.autoresizingMask = [.width, .height]
        outlineView.dataSource = self
        outlineView.delegate = self

        scrollView.borderType = .noBorder
        scrollView.autohidesScrollers = true
        scrollView.hasHorizontalScroller = false
        scrollView.hasVerticalScroller = true
        scrollView.usesPredominantAxisScrolling = false
        scrollView.drawsBackground = false
        scrollView.contentView.drawsBackground = false
        scrollView.autoresizingMask = [.maxXMargin, .minYMargin]
        scrollView.documentView = outlineView
        view.addSubview(scrollView)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        initView()
        getData()
    }

    private func initView() {
        let titleLabel = NSTextField.labelWithStringCompat(KXL("LemonHardwareViewController_initView_1558009402_1", "Hardware"))
        titleLabel.alignment = .center
        titleLabel.textColor = LMAppThemeHelper.getTitleColor()
        titleLabel.font = .systemFont(ofSize: 16)
        view.addSubview(titleLabel)

        titleLineView.wantsLayer = true
        titleLineView.layer?.backgroundColor = NSColor(hex: 0xF1F1F1).cgColor
        view.addSubview(titleLineView)

        nameLabel.alignment = .center
        nameLabel.textColor = LMAppThemeHelper.getTitleColor()
        nameLabel.font = .systemFont(ofSize: 24)
        view.addSubview(nameLabel)

        descLabel.alignment = .center
        descLabel.textColor = NSColor(hex: 0x94979B)
        descLabel.font = .systemFont(ofSize: 12)
        view.addSubview(descLabel)

        progressView.style = .spinning
        progressView.isIndeterminate = true
        progressView.isDisplayedWhenStopped = true
        progressView.usesThreadedAnimation = true
        view.addSubview(progressView)

        outlineView.backgroundColor = LMAppThemeHelper.getMainBgColor()
        outlineView.headerView = nil
        // Single click expands / collapses.
        outlineView.target = self
        outlineView.action = #selector(clickExpandOrShrink)

        scrollView.verticalScroller = MMScroller()

        for subview in [titleLabel, titleLineView, nameLabel, descLabel, progressView] {
            subview.translatesAutoresizingMaskIntoConstraints = false
        }
        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: view.topAnchor, constant: 7),
            titleLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),

            titleLineView.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 10),
            titleLineView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            titleLineView.widthAnchor.constraint(equalTo: view.widthAnchor),
            titleLineView.heightAnchor.constraint(equalToConstant: 0.5),

            nameLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 60),
            nameLabel.topAnchor.constraint(equalTo: titleLineView.bottomAnchor, constant: 40),

            descLabel.leadingAnchor.constraint(equalTo: nameLabel.trailingAnchor, constant: 7),
            descLabel.centerYAnchor.constraint(equalTo: nameLabel.centerYAnchor),

            progressView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            progressView.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            progressView.widthAnchor.constraint(equalToConstant: 16),
            progressView.heightAnchor.constraint(equalToConstant: 16),
        ])
    }

    override func viewWillLayout() {
        super.viewWillLayout()
        LMAppThemeHelper.setDivideLineColorFor(titleLineView)
    }

    private func getData() {
        progressView.isHidden = false
        progressView.startAnimation(nil)
        HWDataCenter.shared.getAllHardwareInfo { [weak self] infoArr, infoDic in
            DispatchQueue.main.async {
                guard let self else { return }
                if let name = infoDic["name"] { self.nameLabel.stringValue = name }
                if let value = infoDic["value"] { self.descLabel.stringValue = value }
                self.progressView.stopAnimation(nil)
                self.progressView.isHidden = true
                self.dataSource = infoArr
                self.outlineView.reloadData()
                // Refresh the battery periodically when there is one.
                if HWDataCenter.shared.getIsHaveBattery() { self.startTimer() }
            }
        }
    }

    // MARK: Actions

    @objc private func clickExpandOrShrink() {
        let row = outlineView.clickedRow
        guard let model = outlineView.item(atRow: row) as? HWHardwareModel, model.infoArr.count > 1 else { return }
        if outlineView.isItemExpanded(model) {
            outlineView.animator().collapseItem(model)
        } else {
            outlineView.animator().expandItem(model)
        }
    }

    private func updateBatteryInfo(withNewBattModel newBattModel: HWHardwareModel) -> HWHardwareModel? {
        guard let battModel = dataSource.last(where: { $0.hardwareType == .electroic }) else { return nil }
        battModel.updateValue(withHardwareModel: newBattModel)
        return battModel
    }

    private func startTimer() {
        guard updateBattTimer == nil else { return }
        let timer = Timer(timeInterval: 2.0, target: self, selector: #selector(updateBattInfo), userInfo: nil, repeats: true)
        RunLoop.current.add(timer, forMode: .common)
        updateBattTimer = timer
    }

    func stopTimer() {
        updateBattTimer?.invalidate()
        updateBattTimer = nil
    }

    @objc private func updateBattInfo() {
        HWDataCenter.shared.getBatteryInfo { [weak self] status, model in
            guard status else { return }
            DispatchQueue.main.async {
                guard let self, let battModel = self.updateBatteryInfo(withNewBattModel: model) else { return }
                self.outlineView.reloadItem(battModel)
            }
        }
    }

    // MARK: NSOutlineView

    func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
        HWHardwareTableRowView(frame: .zero)
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        guard let item else { return dataSource[index] }
        if let hardModel = item as? HWHardwareModel {
            if hardModel.infoArr.count <= index + 1 { return hardModel.infoArr.last as Any }
            return hardModel.infoArr[index + 1]
        }
        return item
    }

    func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat {
        item is HWHardwareInfoModel ? 40 : 58
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        ((item as? HWHardwareModel)?.infoArr.count ?? 0) > 1
    }

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        guard let item else { return dataSource.count }
        if let hardModel = item as? HWHardwareModel { return max(0, hardModel.infoArr.count - 1) }
        return 0
    }

    func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool { false }

    func outlineView(_ outlineView: NSOutlineView, objectValueFor tableColumn: NSTableColumn?, byItem item: Any?) -> Any? {
        item
    }

    func outlineView(_ outlineView: NSOutlineView, isGroupItem item: Any) -> Bool { false }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        let cell: HWHardwareCellView
        if let model = item as? HWHardwareModel {
            if model.hardwareType == .electroic {
                cell = makeCell(Self.electricCellIdentifier) { HWHardwareElectricCellView(frame: $0) }
            } else {
                cell = makeCell(Self.cellIdentifier) { HWHardwareCellView(frame: $0) }
            }
            cell.setCell(with: model)
        } else if let info = item as? HWHardwareInfoModel {
            cell = makeCell(Self.moreCellIdentifier) { HWHardwareMoreCellView(frame: $0) }
            cell.setCell(with: info)
        } else {
            return nil
        }
        cell.delegate = self
        return cell
    }

    private func makeCell(_ identifier: NSUserInterfaceItemIdentifier,
                          _ create: (NSRect) -> HWHardwareCellView) -> HWHardwareCellView {
        if let reused = outlineView.makeView(withIdentifier: identifier, owner: self) as? HWHardwareCellView {
            return reused
        }
        let cell = create(NSRect(x: 11, y: 1, width: 680, height: 17))
        cell.identifier = identifier
        cell.autoresizingMask = [.width, .height]
        return cell
    }

    // MARK: HWHardwareCellViewDelegate

    /// "Disk Analyzer": open the main app's space analyser (command "1030" when it is not running).
    func hardwareCellViewDidSpaceButton() {
        if NSRunningApplication.runningApplications(withBundleIdentifier: KXConstants.mainBundleID).isEmpty {
            if let url = Self.mainAppURL() {
                let configuration = NSWorkspace.OpenConfiguration()
                configuration.addsToRecentItems = false
                configuration.arguments = ["1030"]
                NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
                    if let error { NSLog("HWHardware: open main app failed: \(error)") }
                }
            }
        } else {
            KXSharedDefaults.post("kLEMON_MONITOR_NEED_DISK_SPACE")
        }
        view.window?.close()
    }

    /// KoiX Cleaner.app: 4 levels up from Contents/Library/LoginItems/KoiXMonitor.app, else by bundle id.
    private static func mainAppURL() -> URL? {
        var url = Bundle.main.bundleURL
        for _ in 0..<4 { url.deleteLastPathComponent() }
        if Bundle(url: url)?.bundleIdentifier == KXConstants.mainBundleID { return url }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: KXConstants.mainBundleID)
    }
}

/// Port of LemonHardwareWindowController (LemonHardwareWindowController.xib: 780×482, titled,
/// closable, miniaturizable, full size content, transparent titlebar, movable by background).
final class HWHardwareWindowController: KXBaseWindowController {
    private let hardViewController = HWHardwareViewController()

    /// Replaces the original delegate's windowWillDismiss:.
    var onWindowWillDismiss: (() -> Void)?

    override var toolIdentifier: String { "LemonHardwareWindowController" }

    init() {
        let window = KXBaseWindowController.makeToolWindow(size: NSSize(width: 780, height: 482))
        window.styleMask = [.closable, .miniaturizable, .titled, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.backgroundColor = .white
        window.standardWindowButton(.zoomButton)?.isHidden = false
        super.init(window: window)
        window.contentView?.wantsLayer = true
        window.contentView?.addSubview(hardViewController.view)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func toolWindowWillClose() {
        hardViewController.stopTimer()
        onWindowWillDismiss?()
    }
}

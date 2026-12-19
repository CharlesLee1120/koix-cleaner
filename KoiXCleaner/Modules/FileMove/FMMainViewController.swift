// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of KXFileMoveMainVC (+ KXFileMoveMainVC.xib): scanning page, file selection page and
/// destination (disk) page. 1000×618, non-flipped, frames from the xib.
final class FMMainViewController: KXBaseViewController, FMFileMoveManagerDelegate, NSOutlineViewDataSource,
    NSOutlineViewDelegate, NSCollectionViewDelegate, NSCollectionViewDataSource, FMFileCustomPathViewDelegate,
    FMDiskCollectionViewItemDelegate, NSOpenSavePanelDelegate {

    private static let kbToGB = 1_000_000_000.0
    private static let targetFolderName = "KoiX Cleaner_文件搬家/"

    private let pageSize = NSSize(width: 1000, height: 618)
    private let secondaryGray = NSColor(srgbRed: 0.596, green: 0.604, blue: 0.620, alpha: 0.847)
    private let orange = NSColor(srgbRed: 1, green: 0.667, blue: 0, alpha: 0.847)

    // scanning page
    private var scanView: NSView!
    private var scanBigText: NSTextField!
    private var currentScanFileName: NSTextField!
    private var scanViewProgressView: KXProgressView!

    // selection page
    private var selecetView: NSView!
    private var bigTitleTextField: NSTextField!
    private var totalSizeDesTextFiled: NSTextField!
    private var selectSizeDesTextField: NSTextField!
    private var defaultTextFiled: NSTextField!
    private var nextButton: KXRectangleButton!
    private var scrollerView: NSScrollView!
    private var outlineView: NSOutlineView!

    // destination page
    private var diskView: NSView!
    private var diskBigTitleTextField: NSTextField!
    private var diskNextButton: KXRectangleButton!
    private var diskDefaultTextField: NSTextField!
    private var diskLocalBgView: NSView!
    private var diskLocationTip: NSTextField!
    private var diskLocationTextField: NSTextField!
    private var collectionView: NSCollectionView!
    private var flowLayout: NSCollectionViewFlowLayout!
    private var diskModelArr: [FMDisk] = []
    private var diskScrollView: NSScrollView!
    private var verticalLine: NSBox!
    private var customFilePathView: FMFileCustomPathView!
    private var customTip: NSTextField!
    private var backButton: KXBorderButton!
    private var diskSelectSizeTextField: NSTextField!
    private var externalTip: NSTextField!

    // Updated by the scan callbacks on the manager's serial queue.
    private nonisolated(unsafe) var currentTotalSize: Int64 = 0
    private nonisolated(unsafe) var totalSize: Int64 = 0
    private var appArr: [FMAppCategoryItem] = []
    /// The three app rows, expanded on display.
    private var categoryItemArr: [FMAppCategoryItem] = []
    /// Milliseconds; throttles progress updates.
    private nonisolated(unsafe) var lastUpdateCellTime: Int64 = 0

    private nonisolated var manager: FMFileMoveManager { FMFileMoveManager.shareInstance }

    override init(nibName nibNameOrNil: NSNib.Name?, bundle nibBundleOrNil: Bundle?) {
        super.init(nibName: nil, bundle: nil)
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(diskDidAppear(_:)), name: .fmDiskDidAppear, object: nil)
        center.addObserver(self, selector: #selector(diskDidDisappear(_:)), name: .fmDiskDidDisappear, object: nil)
        center.addObserver(self, selector: #selector(diskDidChange(_:)), name: .fmDiskDidChange, object: nil)
    }

    convenience init() { self.init(nibName: nil, bundle: nil) }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func loadView() {
        let root = NSView(frame: NSRect(origin: .zero, size: pageSize))
        root.autoresizingMask = [.maxXMargin, .minYMargin]
        view = root
        buildScanView()
        buildSelectView()
        buildDiskView()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let title = KXLocalized("文件搬家", "File Transfer")
        KXToolUI.status(in: scanView, title: title)
        for page in [selecetView!, diskView!] {
            KXToolUI.title(title, in: page)
            KXToolUI.banner(in: page, top: 40, height: 111, starX: 580)
        }
        KXToolUI.panel(scrollerView)
        KXToolUI.panel(diskScrollView)
        KXToolUI.style(nextButton)
        KXToolUI.style(diskNextButton)
        view.addSubview(selecetView)
        view.addSubview(diskView)
    }

    // MARK: - Building (KXFileMoveMainVC.xib)

    private func makePage() -> NSView {
        let page = NSView(frame: NSRect(origin: .zero, size: pageSize))
        page.autoresizingMask = [.maxXMargin, .minYMargin]
        return page
    }

    private func buildScanView() {
        scanView = makePage()
        view.addSubview(scanView)

        let image = NSImageView(frame: NSRect(x: 410, y: 278, width: 180, height: 180))
        image.image = NSImage(named: "文件搬家")
        image.imageScaling = .scaleProportionallyDown
        scanView.addSubview(image)

        scanBigText = FMLabel(FML("Scanning"), font: .systemFont(ofSize: 32), color: .labelColor, alignment: .center)
        scanBigText.frame = NSRect(x: 298, y: 169, width: 404, height: 45)
        scanView.addSubview(scanBigText)

        currentScanFileName = FMLabel("scanning", font: .systemFont(ofSize: 12), color: NSColor(hex: 0x7E7E7E),
                                      alignment: .center, lineBreak: .byTruncatingMiddle)
        currentScanFileName.frame = NSRect(x: 288, y: 136, width: 424, height: 17)
        scanView.addSubview(currentScanFileName)

        scanViewProgressView = KXProgressView(frame: NSRect(x: 350, y: 115, width: 300, height: 5))
        scanView.addSubview(scanViewProgressView)
    }

    private func buildSelectView() {
        selecetView = makePage()

        bigTitleTextField = FMLabel(FML("Select files to export"), font: .systemFont(ofSize: 30), color: .labelColor)
        bigTitleTextField.frame = NSRect(x: 48, y: 514, width: 324, height: 34)
        selecetView.addSubview(bigTitleTextField)

        let separator = NSBox(frame: NSRect(x: 50, y: 448, width: 900, height: 5))
        separator.boxType = .separator
        selecetView.addSubview(separator)

        nextButton = KXRectangleButton(frame: NSRect(x: 744, y: 491, width: 206, height: 60))
        nextButton.title = FML("Next")
        nextButton.font = .systemFont(ofSize: 28)
        nextButton.focusRingType = .none
        selecetView.addSubview(nextButton)

        totalSizeDesTextFiled = FMLabel("", font: .systemFont(ofSize: 13), color: secondaryGray)
        totalSizeDesTextFiled.frame = NSRect(x: 48, y: 490, width: 110, height: 16)
        selecetView.addSubview(totalSizeDesTextFiled)

        selectSizeDesTextField = FMLabel("", font: .systemFont(ofSize: 13), color: orange)
        selectSizeDesTextField.frame = NSRect(x: 156, y: 490, width: 64, height: 16)
        selecetView.addSubview(selectSizeDesTextField)

        scrollerView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 1000, height: 408))
        scrollerView.autoresizingMask = [.maxXMargin, .minYMargin]
        scrollerView.borderType = .noBorder
        scrollerView.hasVerticalScroller = true
        scrollerView.hasHorizontalScroller = false
        scrollerView.autohidesScrollers = true
        scrollerView.drawsBackground = false
        scrollerView.horizontalScrollElasticity = .none
        scrollerView.verticalLineScroll = 86

        outlineView = NSOutlineView(frame: NSRect(x: 0, y: 0, width: 1000, height: 408))
        outlineView.autoresizingMask = [.width, .height]
        outlineView.intercellSpacing = NSSize(width: 3, height: 2)
        outlineView.indentationPerLevel = 16
        outlineView.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        outlineView.allowsMultipleSelection = false
        outlineView.allowsExpansionToolTips = true
        outlineView.headerView = nil
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Vhm-pW-re7"))
        column.width = 968
        column.minWidth = 40
        column.maxWidth = 1000
        column.resizingMask = [.autoresizingMask, .userResizingMask]
        outlineView.addTableColumn(column)
        outlineView.outlineTableColumn = column
        outlineView.dataSource = self
        outlineView.delegate = self
        scrollerView.documentView = outlineView
        selecetView.addSubview(scrollerView)

        defaultTextFiled = FMLabel(FML("Files created before 90 days ago will be selected by default."),
                                   font: .systemFont(ofSize: 13), color: secondaryGray)
        defaultTextFiled.frame = NSRect(x: 48, y: 416, width: 450, height: 16)
        defaultTextFiled.autoresizingMask = [.maxXMargin, .minYMargin]
        selecetView.addSubview(defaultTextFiled)
    }

    private func buildDiskView() {
        diskView = makePage()

        diskBigTitleTextField = FMLabel(FML("Select a folder to save files"), font: .systemFont(ofSize: 30), color: .labelColor)
        diskBigTitleTextField.frame = NSRect(x: 48, y: 514, width: 217, height: 34)
        diskView.addSubview(diskBigTitleTextField)

        let separator = NSBox(frame: NSRect(x: 50, y: 448, width: 900, height: 5))
        separator.boxType = .separator
        diskView.addSubview(separator)

        diskNextButton = KXRectangleButton(frame: NSRect(x: 744, y: 491, width: 206, height: 60))
        diskNextButton.title = FML("Transfer")
        diskNextButton.font = .systemFont(ofSize: 28)
        diskNextButton.focusRingType = .none
        diskNextButton.target = self
        diskNextButton.action = #selector(diskNextBtn(_:))
        diskView.addSubview(diskNextButton)

        diskDefaultTextField = FMLabel("", font: .systemFont(ofSize: 13), color: secondaryGray)
        diskDefaultTextField.frame = NSRect(x: 48, y: 410, width: 442, height: 18)
        diskView.addSubview(diskDefaultTextField)

        diskLocalBgView = NSView(frame: NSRect(x: 50, y: 339, width: 900, height: 48))
        let diskIcon = NSImageView(frame: NSRect(x: 16, y: 16, width: 16, height: 16))
        diskIcon.image = NSImage(named: "disk_icon")
        diskIcon.imageScaling = .scaleProportionallyDown
        diskLocalBgView.addSubview(diskIcon)
        let tipColor = NSColor(srgbRed: 0.318, green: 0.318, blue: 0.318, alpha: 0.847)
        diskLocationTip = FMLabel("", font: NSFontHelper.getMediumPingFangFont(13), color: tipColor)
        diskLocationTip.frame = NSRect(x: 38, y: 14, width: 69, height: 22)
        diskLocalBgView.addSubview(diskLocationTip)
        diskLocationTextField = FMLabel("", font: NSFontHelper.getRegularPingFangFont(13), color: tipColor,
                                        lineBreak: .byTruncatingMiddle)
        diskLocationTextField.frame = NSRect(x: 104, y: 15, width: 759, height: 20)
        diskLocalBgView.addSubview(diskLocationTextField)
        diskView.addSubview(diskLocalBgView)

        externalTip = FMLabel("", font: .systemFont(ofSize: 13), color: secondaryGray)
        externalTip.frame = NSRect(x: 48, y: 301, width: 139, height: 16)
        diskView.addSubview(externalTip)

        customTip = FMLabel("", font: .systemFont(ofSize: 13), color: secondaryGray)
        customTip.frame = NSRect(x: 228, y: 301, width: 77, height: 16)
        diskView.addSubview(customTip)

        diskScrollView = NSScrollView(frame: NSRect(x: 50, y: 80, width: 140, height: 202))
        diskScrollView.wantsLayer = true
        diskScrollView.borderType = .noBorder
        diskScrollView.hasHorizontalScroller = false
        diskScrollView.hasVerticalScroller = false
        collectionView = NSCollectionView(frame: NSRect(x: 0, y: 0, width: 140, height: 202))
        collectionView.autoresizingMask = .width
        collectionView.isSelectable = true
        flowLayout = NSCollectionViewFlowLayout()
        flowLayout.itemSize = NSSize(width: 140, height: 202)
        flowLayout.sectionInset = NSEdgeInsetsZero
        flowLayout.minimumLineSpacing = 5
        flowLayout.minimumInteritemSpacing = 0
        flowLayout.scrollDirection = .horizontal
        collectionView.collectionViewLayout = flowLayout
        collectionView.register(FMDiskCollectionViewItem.self, forItemWithIdentifier: FMDiskCollectionViewItem.identifier)
        collectionView.wantsLayer = true
        collectionView.delegate = self
        collectionView.dataSource = self
        diskScrollView.documentView = collectionView
        diskView.addSubview(diskScrollView)

        verticalLine = NSBox(frame: NSRect(x: 208, y: 75, width: 1, height: 240))
        verticalLine.boxType = .separator
        diskView.addSubview(verticalLine)

        customFilePathView = FMFileCustomPathView(frame: NSRect(x: 230, y: 80, width: 140, height: 202))
        customFilePathView.delegate = self
        diskView.addSubview(customFilePathView)

        backButton = KXBorderButton(frame: NSRect(x: 279, y: 517, width: 60, height: 24))
        backButton.title = FML("Back")
        backButton.font = .systemFont(ofSize: 12)
        backButton.target = self
        backButton.action = #selector(diskBackBtn(_:))
        diskView.addSubview(backButton)

        diskSelectSizeTextField = FMLabel("", font: .systemFont(ofSize: 13), color: orange)
        diskSelectSizeTextField.frame = NSRect(x: 48, y: 490, width: 58, height: 16)
        diskView.addSubview(diskSelectSizeTextField)
    }

    /// Width-hugging labels from the xib constraints.
    private func fitWidth(_ label: NSTextField) {
        let height = label.frame.height
        label.sizeToFit()
        label.setFrameSize(NSSize(width: label.frame.width, height: height))
    }

    private func layoutSelectHeader() {
        fitWidth(totalSizeDesTextFiled)
        let y = totalSizeDesTextFiled.frame.midY - 8
        selectSizeDesTextField.frame = NSRect(x: totalSizeDesTextFiled.frame.maxX + 2, y: y, width: 64, height: 16)
    }

    private func layoutDiskHeader() {
        fitWidth(diskBigTitleTextField)
        backButton.frame = NSRect(x: diskBigTitleTextField.frame.maxX + 16, y: diskBigTitleTextField.frame.midY - 2 - 12,
                                  width: 60, height: 24)
        fitWidth(diskDefaultTextField)
        fitWidth(diskSelectSizeTextField)
        fitWidth(diskLocationTip)
        diskLocationTextField.frame.origin.x = diskLocationTip.frame.maxX + 1
    }

    /// The divider, custom path card and "Custom" label follow the disk list's right edge.
    private func layoutDiskSide() {
        let right = diskScrollView.frame.maxX
        verticalLine.frame = NSRect(x: right + 20, y: 75, width: 1, height: 240)
        customFilePathView.frame = NSRect(x: right + 40, y: diskScrollView.frame.minY, width: 140, height: 202)
        customTip.frame.origin.x = right + 40
    }

    // MARK: - Public

    /// Scanning page.
    func showStartView() {
        scanView.isHidden = false
        selecetView.isHidden = true
        diskView.isHidden = true
        scanViewProgressView.value = 0
        scanBigText.stringValue = FML("Scanning")
        scanBigText.textColor = KXAppThemeHelper.getTitleColor()
        currentScanFileName.stringValue = " "
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            self.manager.delegate = self
            self.manager.startScan()
        }
    }

    /// File selection page.
    func showSelectView() {
        DispatchQueue.main.async {
            self.scanView.isHidden = true
            self.diskView.isHidden = true
            self.selecetView.isHidden = false
            self.nextButton.target = self
            self.nextButton.action = #selector(self.clickEnterDiskView)
            self.bigTitleTextField.stringValue = FML("Select files to export")
            self.defaultTextFiled.stringValue = FML("Files created before 90 days ago will be selected by default.")
            self.nextButton.title = FML("Next")
            self.backButton.title = FML("Back")
            self.diskDefaultTextField.stringValue = FML("To save space on your Mac you can move your files to external storage directly or after exporting files to the local disk.")
            self.diskLocationTip.stringValue = FML("Destination：")
            self.externalTip.stringValue = FML("External Storage")
            self.customTip.stringValue = FML("Custom")

            self.outlineView.headerView = nil
            self.outlineView.backgroundColor = NSColor(named: "view_bg_color") ?? .white
            // single click expands / collapses
            self.outlineView.target = self
            self.outlineView.action = #selector(self.clickExpandOrShrink)
            self.outlineView.reloadData()
            // expand the app rows
            for i in 0..<self.appArr.count {
                if let item = self.outlineView.item(atRow: i) as? FMAppCategoryItem {
                    self.categoryItemArr.append(item)
                }
            }
            for item in self.categoryItemArr {
                self.outlineView.expandItem(item, expandChildren: false)
            }
            let totalNumGB = Double(self.totalSize) / Self.kbToGB
            self.totalSizeDesTextFiled.stringValue = String(format: FML("Total %.1f GB, selected"), totalNumGB)
            let selectedNum = self.manager.selectedFileSize
            self.selectSizeDesTextField.stringValue = self.manager.sizeNumChangeToStr(selectedNum)
            self.layoutSelectHeader()
            self.nextButton.isEnabled = selectedNum != 0
        }
    }

    /// Destination page.
    func showDiskView() {
        scanView.isHidden = true
        selecetView.isHidden = true
        diskView.isHidden = false
        diskNextButton.isEnabled = false
        diskBigTitleTextField.stringValue = FML("Select a folder to save files")
        diskNextButton.title = FML("Transfer")

        let text = NSMutableAttributedString()
        if FMIsChineseLanguage {
            text.fmAppend("将会导出", FMColorGray, 14)
            text.fmAppend(selectSizeDesTextField.stringValue, FMColorYellow, 14)
            text.fmAppend("文件", FMColorGray, 14)
        } else {
            text.fmAppend(selectSizeDesTextField.stringValue, FMColorYellow, 14)
            text.fmAppend(" files are to be transferred.", FMColorGray, 14)
        }
        diskSelectSizeTextField.attributedStringValue = text

        diskLocalBgView.wantsLayer = true
        diskLocalBgView.layer?.backgroundColor = NSColor(hex: 0x909090, alpha: 0.1).cgColor
        diskLocationTip.textColor = KXAppThemeHelper.getFixedTitleColor()
        diskLocationTextField.textColor = KXAppThemeHelper.getFixedTitleColor()
        diskLocationTextField.font = NSFontHelper.getRegularPingFangFont(13)
        diskScrollView.backgroundColor = KXAppThemeHelper.getMainBgColor()
        collectionView.backgroundColors = [KXAppThemeHelper.getMainBgColor()]
        layoutDiskHeader()
        layoutDiskSide()
    }

    // MARK: - Disks

    private func reloadCollection() {
        let count = diskModelArr.count
        let width: CGFloat
        if count <= 1 {
            width = 140
        } else if count >= 5 {
            width = 721
        } else {
            width = 145 * CGFloat(count)
        }
        DispatchQueue.main.async {
            self.diskScrollView.frame = NSRect(x: 50, y: 80, width: width, height: 202)
            self.layoutDiskSide()
            self.collectionView.reloadData()
        }
    }

    @objc private func diskDidAppear(_ notification: Notification) {
        guard let disk = notification.object as? FMDisk else { return }
        if disk.isMounted { addDisksObject(disk) }
        reloadCollection()
    }

    @objc private func diskDidDisappear(_ notification: Notification) {
        guard let disk = notification.object as? FMDisk else { return }
        removeDisksObject(disk)
        reloadCollection()
    }

    @objc private func diskDidChange(_ notification: Notification) {
        guard let disk = notification.object as? FMDisk else { return }
        if disk.isMounted {
            addDisksObject(disk)
        } else {
            removeDisksObject(disk)
        }
        reloadCollection()
    }

    private func removeDisksObject(_ object: FMDisk) {
        if let index = diskModelArr.lastIndex(where: { $0.bsdName == object.bsdName }) {
            diskModelArr.remove(at: index)
        }
    }

    private func addDisksObject(_ object: FMDisk) {
        if let kind = object.diskDescription["DAVolumeKind"] as? String, kind.lowercased() == "ntfs" {
            return
        }
        if diskModelArr.contains(where: { $0.bsdName == object.bsdName }) { return }
        diskModelArr.append(object)
    }

    // MARK: - NSOpenSavePanelDelegate (folders inside the home folder only)

    private func isAllowedFolder(_ url: URL) -> Bool {
        let userPath = String.getUserHomePath()
        var isDir: ObjCBool = false
        let existed = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
        return (url.path == userPath || url.path.hasPrefix(userPath)) && isDir.boolValue && existed
    }

    func panel(_ sender: Any, shouldEnable url: URL) -> Bool {
        isAllowedFolder(url)
    }

    func panel(_ sender: Any, validate url: URL) throws {
        if !isAllowedFolder(url) {
            throw NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError)
        }
    }

    // MARK: - FMFileCustomPathViewDelegate / FMDiskCollectionViewItemDelegate

    func fileCustomPathViewDidClick() {
        let userPath = "\(String.getUserHomePath())/Desktop"
        let openDlg = NSOpenPanel()
        openDlg.allowsMultipleSelection = false
        openDlg.canChooseDirectories = true
        openDlg.canCreateDirectories = true
        openDlg.canChooseFiles = false
        openDlg.prompt = FML("Ok")
        openDlg.delegate = self
        openDlg.message = ""
        openDlg.directoryURL = URL(fileURLWithPath: userPath)
        let handler: (NSApplication.ModalResponse) -> Void = { [weak self] result in
            guard let self, result == .OK, let url = openDlg.urls.first else { return }
            let path = "\(url.path)/\(Self.targetFolderName)"
            self.diskLocationTextField.stringValue = path
            self.manager.didSelectedTargetPath(path, pathType: .localPath)
            self.diskNextButton.isEnabled = true
            self.customFilePathView.changeMaskLightColor(true)
            self.collectionView.reloadData()
        }
        if let window = view.window {
            openDlg.beginSheetModal(for: window, completionHandler: handler)
        } else {
            handler(openDlg.runModal())
        }
    }

    func collectionViewItemBeSelect(_ model: FMDisk?) {
        if let url = model?.volumeURL {
            var path = url.absoluteString.removingPercentEncoding ?? url.absoluteString
            path = path.replacingOccurrences(of: "file://", with: "")
            path = "\(path)\(Self.targetFolderName)"
            diskLocationTextField.stringValue = path
            manager.didSelectedTargetPath(path, pathType: .disk)
            diskNextButton.isEnabled = true
        }
        customFilePathView.changeMaskLightColor(false)
    }

    // MARK: - NSCollectionViewDataSource

    func numberOfSections(in collectionView: NSCollectionView) -> Int { 1 }

    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
        diskModelArr.isEmpty ? 1 : diskModelArr.count
    }

    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        let item = collectionView.makeItem(withIdentifier: FMDiskCollectionViewItem.identifier, for: indexPath)
        guard let diskItem = item as? FMDiskCollectionViewItem else { return item }
        diskItem.delegate = self
        if diskModelArr.isEmpty {
            diskItem.setNoneDisk()
        } else if indexPath.item < diskModelArr.count {
            diskItem.setDiskModel(diskModelArr[indexPath.item])
        }
        return diskItem
    }

    // MARK: - Actions

    @objc private func diskBackBtn(_ sender: Any?) {
        reloadCollection()
        customFilePathView.changeMaskLightColor(false)
        diskLocationTextField.stringValue = ""
        diskNextButton.isEnabled = false
        showSelectView()
    }

    @objc private func diskNextBtn(_ sender: Any?) {
        (view.window?.windowController as? FMWindowController)?.showProcessView()
        NotificationCenter.default.post(name: FMFileMoveDidStartNotification, object: nil)
    }

    @objc private func clickEnterDiskView() {
        showDiskView()
    }

    @objc private func clickExpandOrShrink() {
        let row = outlineView.clickedRow
        guard row >= 0, let item = outlineView.item(atRow: row), !(item is FMResultItem) else { return }
        if outlineView.isItemExpanded(item) {
            outlineView.animator().collapseItem(item)
        } else {
            outlineView.animator().expandItem(item)
        }
    }

    @objc private func checkButtonAction(_ sender: Any?) {
        guard let checkBtn = sender as? NSButton else { return }
        // A click never goes off → mixed, so treat mixed as on.
        if checkBtn.state == .mixed {
            checkBtn.state = .on
        }
        let row = outlineView.row(for: checkBtn)
        if row != -1, let item = outlineView.item(atRow: row) as? FMBaseItem {
            item.setStateWithSubItemsIfHave(checkBtn.state)
            refreshSuperItemState(row)
            outlineView.reloadData()
        }
        let selectedNum = manager.caculateSize()
        selectSizeDesTextField.stringValue = manager.sizeNumChangeToStr(selectedNum)
        layoutSelectHeader()
        nextButton.isEnabled = selectedNum != 0
    }

    private func refreshSuperItemState(_ curRow: Int) {
        var tempItem = outlineView.item(atRow: curRow)
        while true {
            guard let parentItem = outlineView.parent(forItem: tempItem) else { break }
            tempItem = parentItem
            if let item = parentItem as? FMAppCategoryItem {
                item.updateSelectState()
            } else if let item = parentItem as? FMFileCategoryItem {
                item.updateSelectState()
            }
        }
    }

    // MARK: - NSOutlineView

    func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
        FMFileMoveRowView()
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        guard let item else { return appArr[index] }
        if let base = item as? FMBaseItem, !(item is FMResultItem) {
            return base.subItems[index]
        }
        return item
    }

    func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat {
        if item is FMAppCategoryItem { return 42 }
        if item is FMFileCategoryItem { return 32 }
        if item is FMResultItem { return 32 }
        return 30
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        if item is FMAppCategoryItem { return true }
        if let item = item as? FMFileCategoryItem { return !item.subItems.isEmpty }
        if item is FMResultItem { return false }
        return true
    }

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        guard let item else { return appArr.count }
        if item is FMAppCategoryItem { return 6 }
        if let item = item as? FMFileCategoryItem { return item.subItems.count }
        return 0
    }

    func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool { false }

    func outlineView(_ outlineView: NSOutlineView, objectValueFor tableColumn: NSTableColumn?, byItem item: Any?) -> Any? {
        item
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        let cell: FMFileMoveBaseCell
        if item is FMAppCategoryItem {
            cell = outlineView.makeView(withIdentifier: FMFileMoveCategoryCell.cellIdentifier, owner: self) as? FMFileMoveCategoryCell
                ?? FMFileMoveCategoryCell()
        } else if item is FMFileCategoryItem {
            cell = outlineView.makeView(withIdentifier: FMFileMoveSubCategoryCell.cellIdentifier, owner: self) as? FMFileMoveSubCategoryCell
                ?? FMFileMoveSubCategoryCell()
        } else if item is FMResultItem {
            cell = outlineView.makeView(withIdentifier: FMFileMoveResultCell.cellIdentifier, owner: self) as? FMFileMoveResultCell
                ?? FMFileMoveResultCell()
        } else {
            return nil
        }
        cell.checkButton.target = self
        cell.checkButton.action = #selector(checkButtonAction(_:))
        if let item = item as? FMBaseItem { cell.setCellData(item) }
        return cell
    }

    func outlineView(_ outlineView: NSOutlineView, isGroupItem item: Any) -> Bool { false }

    // MARK: - FMFileMoveManagerDelegate (manager queue)

    nonisolated func fileMoveManagerScan(_ path: String?, size: Int64) {
        currentTotalSize += size
        var value = Double(currentTotalSize) / Double(max(1, totalSize))
        if value >= 1 { value = 1 }
        let currentTime = Int64(Date().timeIntervalSince1970 * 1000)
        if abs(lastUpdateCellTime - currentTime) < 100 && abs(1.0 - value) > 0.05 {
            return
        }
        lastUpdateCellTime = currentTime
        DispatchQueue.main.async {
            self.scanViewProgressView.value = Float(value)
            if let path {
                self.currentScanFileName.stringValue = path
            }
        }
    }

    nonisolated func fileMoveManagerScanFinished() {
        let apps = manager.appArr
        // Total size computed in the module (sum of every category).
        var computedTotal: Int64 = 0
        for appItem in apps {
            for fileItem in appItem.subItems {
                computedTotal += fileItem.fileSize
            }
        }
        DispatchQueue.main.async {
            self.appArr = apps
            self.totalSize = computedTotal
            self.showSelectView()
        }
    }
}

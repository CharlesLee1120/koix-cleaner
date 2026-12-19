// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of KXCleanViewController: the "清理释放" tab (junk quick clean, memory release and the
/// top memory apps list). 340 x 340, non-flipped.
final class MONCleanViewController: NSViewController, MONKillProcessDelegate, MONLiteCleanerDelegate,
    NSOutlineViewDelegate, NSOutlineViewDataSource {
    private enum RefreshMode { case notify, kill, show }
    private nonisolated static let maxCountItem = 20

    weak var tabController: MONTabController?

    private var trashContainerView: NSView?
    private var trashCleaningView: NSView?
    private var trashCleanedView: NSView?
    private var trashCleannessView: NSView?
    private var trashScanningView: NSView?
    private var memContainerView: NSView?
    private var memCleaningView: NSView?
    private var memCleanedView: NSView?
    private var memCountText: NSTextField?
    private var memReleaseImageView: NSImageView?
    private var memTipsText: NSTextField?
    // Also read by the nonisolated deinit, after the last reference is gone.
    private nonisolated(unsafe) var memReleaseTimer: Timer?
    private var memRadianOffset = 0
    private var trashCountText: NSTextField?
    private var trashCleanedCountText: NSTextField?
    private var trashCleanedTipsText: NSTextField?
    private var memUsageText: NSTextField?
    private var processMemContainer: NSScrollView!
    private var processMemPlaceHolderImageView: NSImageView!
    private var divisionView: NSView?
    private var cleanProgressView: KXProgressView?
    private var actionMemCleaning = false
    private var memoryItems: [MONMemoryItem] = []
    private var listView: AcceptSubViewClickOutlineView!
    // Also read by the nonisolated deinit, after the last reference is gone.
    private nonisolated(unsafe) var memoryObserver: NSObjectProtocol?

    // MARK: lifecycle

    func startMonitor() {
        stopMonitor()
        memoryObserver = NotificationCenter.default.addObserver(forName: STATNotification.memory, object: nil, queue: nil) { [weak self] note in
            // Posted from the stats thread with a fresh payload that nobody mutates afterwards.
            nonisolated(unsafe) let note = note
            DispatchQueue.main.async { self?.receivedRAMInfoChanged(note) }
        }
    }

    func stopMonitor() {
        if let memoryObserver { NotificationCenter.default.removeObserver(memoryObserver) }
        memoryObserver = nil
    }

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 340, height: 340))
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        showTrashContainerView(true, 0)
        showTrashCleanessView(true)
        showMemContainerView(true)
        setupMemoryOutlineView()
        MONTrashManager.shared.delegate = self
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        changeTrashViewState()
        refreshProcMemUI(info: nil, mode: .show)
        STATMemoryTop.shared.startStatMemory()
    }

    override func viewWillDisappear() {
        NotificationCenter.default.post(name: MONConst.cleanViewWillDisappear, object: nil)
        super.viewWillDisappear()
        STATMemoryTop.shared.stopStatMemory()
    }

    deinit {
        if let memoryObserver { NotificationCenter.default.removeObserver(memoryObserver) }
        memReleaseTimer?.invalidate()
    }

    override func viewWillLayout() {
        super.viewWillLayout()
        if let divisionView { KXAppThemeHelper.setDivideLineColorFor(divisionView) }
        KXAppThemeHelper.setLayerBackgroundWithMainBgColorFor(memContainerView)
        KXAppThemeHelper.setLayerBackgroundWithMainBgColorFor(memCleanedView)
        KXAppThemeHelper.setLayerBackgroundWithMainBgColorFor(memCleaningView)
    }

    // MARK: trash state

    func changeTrashViewState() {
        let manager = MONTrashManager.shared
        let size = manager.getTrashSize()
        if manager.trashPhase == .cleaning {
            showTrashContainerView(false, 0)
            showTrashCleaningView(true)
        } else if size == -1 && (manager.trashPhase == .scanNotStart || manager.trashPhase == .scanning) {
            showTrashCleanessView(false)
            showScanningTrashView(true)
            showTrashContainerView(false, 0)
        } else if size == 0 {
            showTrashCleanessView(true)
            showScanningTrashView(false)
            showTrashContainerView(false, 0)
        } else {
            // size < 0 here means no result (the main app that scans isn't running): show "--".
            showTrashCleanessView(false)
            showScanningTrashView(false)
            showTrashContainerView(true, size)
        }
    }

    // MARK: trash views

    /// Shows/hides an existing view; returns true when it must be created.
    private func toggle(_ view: NSView?, _ show: Bool) -> Bool {
        if let view {
            view.isHidden = !show
            return false
        }
        return show
    }

    private func sizeText(_ size: Int) -> String {
        size < 0 ? "--" : String.stringFromDiskSize(UInt64(size))
    }

    private func showTrashContainerView(_ show: Bool, _ trashSize: Int) {
        guard toggle(trashContainerView, show) else {
            if trashSize != 0 { trashCountText?.stringValue = sizeText(trashSize) }
            return
        }
        let containerView = NSView()
        trashContainerView = containerView
        let trashIcon = NSImageView()
        trashIcon.image = NSImage(named: "koix_cleaner_clean_icon")
        layoutTrashView(containerView, trashIcon)

        let countText = KXViewHelper.createNormalLabel(20, fontColor: KXAppThemeHelper.getTitleColor())
        countText.stringValue = sizeText(trashSize)
        countText.font = NSFontHelper.getMediumSystemFont(20)
        containerView.monAdd(countText)
        trashCountText = countText

        let tipsText = NSTextField.labelWithStringCompat(MONL("垃圾可清理"))
        tipsText.font = NSFontHelper.getLightSystemFont(12)
        tipsText.textColor = NSColor(hex: 0x7E7E7E)
        containerView.monAdd(tipsText)

        let cleanButton = KXViewHelper.createSmallGreenButton(12, title: MONL("清理"))
        cleanButton.target = self
        cleanButton.action = #selector(clickTrashClean)
        containerView.monAdd(cleanButton)
        MONActivate([
            countText.leftAnchor.constraint(equalTo: containerView.leftAnchor, constant: 94),
            countText.topAnchor.constraint(equalTo: containerView.topAnchor, constant: 27),
            tipsText.leftAnchor.constraint(equalTo: containerView.leftAnchor, constant: 94),
            tipsText.topAnchor.constraint(equalTo: countText.bottomAnchor, constant: 3),
            cleanButton.centerYAnchor.constraint(equalTo: trashIcon.centerYAnchor),
            cleanButton.rightAnchor.constraint(equalTo: containerView.rightAnchor, constant: -20),
            cleanButton.widthAnchor.constraint(equalToConstant: 60),
            cleanButton.heightAnchor.constraint(equalToConstant: 24),
        ])
    }

    private func showTrashCleaningView(_ show: Bool) {
        guard toggle(trashCleaningView, show) else { return }
        let containerView = NSView()
        trashCleaningView = containerView
        let trashIcon = NSImageView()
        trashIcon.image = NSImage(named: "koix_cleaner_trash_cleaning")
        layoutTrashView(containerView, trashIcon)

        let tipsText = KXViewHelper.createNormalLabel(20, fontColor: KXAppThemeHelper.getTitleColor())
        tipsText.stringValue = MONL("正在清理中...")
        tipsText.font = NSFontHelper.getMediumSystemFont(20)
        containerView.monAdd(tipsText)

        let progressView = KXProgressView(frame: NSRect(x: 0, y: 20, width: 94, height: 4))
        progressView.backColor = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.1)
        progressView.fillColor = NSColor(srgbRed: 0, green: 0xD8 / 255.0, blue: 0x99 / 255.0, alpha: 1)
        progressView.minValue = 0
        progressView.maxValue = 1
        progressView.value = 0.5
        progressView.wantsLayer = true
        containerView.monAdd(progressView)
        cleanProgressView = progressView
        MONActivate([
            tipsText.leftAnchor.constraint(equalTo: trashIcon.rightAnchor, constant: 20),
            tipsText.topAnchor.constraint(equalTo: containerView.topAnchor, constant: 28),
            progressView.widthAnchor.constraint(equalToConstant: 186),
            progressView.heightAnchor.constraint(equalToConstant: 4),
            progressView.leftAnchor.constraint(equalTo: tipsText.leftAnchor),
            progressView.topAnchor.constraint(equalTo: tipsText.bottomAnchor, constant: 6),
        ])
    }

    private func showTrashCleanedView(_ show: Bool, _ size: UInt64) {
        guard toggle(trashCleanedView, show) else {
            if size > 0 { trashCleanedTipsText?.stringValue = String(format: MONL("本次清理 %@"), String.stringFromDiskSize(size)) }
            return
        }
        let containerView = NSView()
        trashCleanedView = containerView
        let trashIcon = NSImageView(frame: NSRect(x: 0, y: 0, width: 10, height: 10))
        trashIcon.image = NSImage(named: "koix_cleaner_trash_cleaned")
        layoutTrashView(containerView, trashIcon)

        let countText = KXViewHelper.createNormalLabel(20, fontColor: KXAppThemeHelper.getTitleColor())
        countText.stringValue = MONL("垃圾已清理")
        containerView.monAdd(countText)
        trashCleanedCountText = countText
        let tipsText = KXViewHelper.createNormalLabel(12, fontColor: NSColor(hex: 0x94979B))
        tipsText.stringValue = String(format: MONL("本次清理 %@"), String.stringFromDiskSize(size))
        containerView.monAdd(tipsText)
        trashCleanedTipsText = tipsText
        MONActivate([
            countText.leftAnchor.constraint(equalTo: containerView.leftAnchor, constant: 94),
            countText.topAnchor.constraint(equalTo: containerView.topAnchor, constant: 27),
            tipsText.leftAnchor.constraint(equalTo: containerView.leftAnchor, constant: 94),
            tipsText.topAnchor.constraint(equalTo: countText.bottomAnchor, constant: 3),
        ])
    }

    private func twoLineTrashView(icon: String, title: String, subtitle: String) -> NSView {
        let containerView = NSView()
        let trashIcon = NSImageView()
        trashIcon.image = NSImage(named: icon)
        layoutTrashView(containerView, trashIcon)
        let text1 = KXViewHelper.createNormalLabel(20, fontColor: KXAppThemeHelper.getTitleColor())
        text1.stringValue = MONL(title)
        text1.font = NSFontHelper.getMediumSystemFont(20)
        containerView.monAdd(text1)
        let text2 = KXViewHelper.createNormalLabel(12, fontColor: NSColor(hex: 0x7E7E7E))
        text2.stringValue = MONL(subtitle)
        text2.textColor = NSColor(hex: 0x94979B)
        containerView.monAdd(text2)
        MONActivate([
            text1.topAnchor.constraint(equalTo: containerView.topAnchor, constant: 27),
            text1.leftAnchor.constraint(equalTo: trashIcon.rightAnchor, constant: 18),
            text2.topAnchor.constraint(equalTo: text1.bottomAnchor, constant: 3),
            text2.leftAnchor.constraint(equalTo: trashIcon.rightAnchor, constant: 18),
        ])
        return containerView
    }

    private func showTrashCleanessView(_ show: Bool) {
        guard toggle(trashCleannessView, show) else { return }
        trashCleannessView = twoLineTrashView(icon: "koix_cleaner_clean_icon", title: "你的电脑很干净", subtitle: "继续保持哦")
    }

    private func showScanningTrashView(_ show: Bool) {
        guard toggle(trashScanningView, show) else { return }
        trashScanningView = twoLineTrashView(icon: "koix_cleaner_clean_icon", title: "正在扫描中...", subtitle: "请等待一会")
    }

    private func layoutTrashView(_ containerView: NSView, _ trashIcon: NSImageView) {
        containerView.layer?.cornerRadius = 4
        view.monAdd(containerView)
        containerView.monAdd(trashIcon)
        MONActivate([
            containerView.leftAnchor.constraint(equalTo: view.leftAnchor),
            containerView.rightAnchor.constraint(equalTo: view.rightAnchor),
            containerView.heightAnchor.constraint(equalToConstant: 103),
            containerView.topAnchor.constraint(equalTo: view.topAnchor, constant: 1),
            trashIcon.centerYAnchor.constraint(equalTo: containerView.centerYAnchor),
            trashIcon.leftAnchor.constraint(equalTo: containerView.leftAnchor, constant: 22),
            trashIcon.heightAnchor.constraint(equalToConstant: 60),
            trashIcon.widthAnchor.constraint(equalToConstant: 60),
        ])
    }

    // MARK: memory views

    private func layoutMemView(_ containerView: NSView, _ memIcon: NSImageView) {
        KXAppThemeHelper.setLayerBackgroundWithMainBgColorFor(containerView)
        containerView.layer?.cornerRadius = 4
        let division = KXViewHelper.createPureColorView(NSColor(hex: 0xF1F1F1))
        divisionView = division
        containerView.monAdd(division)
        view.monAdd(containerView)
        containerView.monAdd(memIcon)
        MONActivate([
            containerView.leftAnchor.constraint(equalTo: view.leftAnchor),
            containerView.rightAnchor.constraint(equalTo: view.rightAnchor),
            containerView.heightAnchor.constraint(equalToConstant: 44),
            containerView.topAnchor.constraint(equalTo: view.topAnchor, constant: 104),
            division.widthAnchor.constraint(equalTo: containerView.widthAnchor, constant: -20),
            division.centerXAnchor.constraint(equalTo: containerView.centerXAnchor),
            division.heightAnchor.constraint(equalToConstant: 1),
            division.topAnchor.constraint(equalTo: containerView.topAnchor),
            memIcon.centerYAnchor.constraint(equalTo: containerView.centerYAnchor),
            memIcon.leftAnchor.constraint(equalTo: containerView.leftAnchor, constant: 13),
            memIcon.heightAnchor.constraint(equalToConstant: 32),
            memIcon.widthAnchor.constraint(equalToConstant: 32),
        ])
    }

    private func showMemContainerView(_ show: Bool) {
        guard toggle(memContainerView, show) else { return }
        let containerView = NSView()
        memContainerView = containerView
        let memIcon = NSImageView(frame: NSRect(x: 0, y: 0, width: 10, height: 10))
        memIcon.image = NSImage(named: "koix_cleaner_mem_gray")
        layoutMemView(containerView, memIcon)

        let tipsText = KXViewHelper.createNormalLabel(12, fontColor: KXAppThemeHelper.getTitleColor())
        tipsText.stringValue = MONL("内存占用")
        containerView.monAdd(tipsText)
        let countText = KXViewHelper.createNormalLabel(14, fontColor: NSColor(hex: 0xFFAA09))
        countText.stringValue = "50%"
        containerView.monAdd(countText)
        memUsageText = countText
        let buttonText = NSTextField.labelWithStringCompat(MONL("释放"))
        buttonText.font = .systemFont(ofSize: 12)
        buttonText.textColor = NSColor(hex: 0x1A83F7)
        containerView.monAdd(buttonText)
        buttonText.addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(onMemClean)))
        MONActivate([
            tipsText.centerYAnchor.constraint(equalTo: containerView.centerYAnchor),
            tipsText.leftAnchor.constraint(equalTo: memIcon.rightAnchor, constant: 1),
            countText.centerYAnchor.constraint(equalTo: containerView.centerYAnchor),
            countText.leftAnchor.constraint(equalTo: tipsText.rightAnchor, constant: 8),
            buttonText.centerYAnchor.constraint(equalTo: containerView.centerYAnchor),
            buttonText.rightAnchor.constraint(equalTo: containerView.rightAnchor, constant: -20),
        ])
    }

    private func showMemCleaningView(_ show: Bool) {
        guard toggle(memCleaningView, show) else {
            if show { startMemReleaseAnimation() }
            return
        }
        let containerView = NSView()
        memCleaningView = containerView
        let memIcon = NSImageView(frame: NSRect(x: 0, y: 0, width: 10, height: 10))
        memIcon.wantsLayer = true
        memIcon.image = NSImage(named: "koix_cleaner_mem_release")
        memReleaseImageView = memIcon
        layoutMemView(containerView, memIcon)
        let tipsText = KXViewHelper.createNormalLabel(12, fontColor: KXAppThemeHelper.getTitleColor())
        tipsText.stringValue = MONL("正在释放内存")
        containerView.monAdd(tipsText)
        memTipsText = tipsText
        MONActivate([
            tipsText.centerYAnchor.constraint(equalTo: containerView.centerYAnchor),
            tipsText.leftAnchor.constraint(equalTo: memIcon.rightAnchor, constant: 2),
        ])
        startMemReleaseAnimation()
    }

    private func startMemReleaseAnimation() {
        cancelMemReleaseAnimation()
        let timer = Timer(timeInterval: 0.02, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.showMemReleaseAnimation() }
        }
        RunLoop.main.add(timer, forMode: .common)
        memReleaseTimer = timer
    }

    private func cancelMemReleaseAnimation() {
        memReleaseTimer?.invalidate()
        memReleaseTimer = nil
    }

    private func showMemReleaseAnimation() {
        if memRadianOffset % 150 == 0, let memTipsText {
            var tips = memTipsText.stringValue
            if tips.contains("...") {
                tips = tips.replacingOccurrences(of: "...", with: ".")
            } else if tips.contains("..") {
                tips = tips.replacingOccurrences(of: "..", with: "...")
            } else if tips.contains(".") {
                tips = tips.replacingOccurrences(of: ".", with: "..")
            } else {
                tips += "."
            }
            memTipsText.stringValue = tips
        }
        guard let imageView = memReleaseImageView, let layer = imageView.layer else { return }
        layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        layer.position = CGPoint(x: imageView.frame.midX, y: imageView.frame.midY)
        layer.setAffineTransform(CGAffineTransform(rotationAngle: CGFloat(memRadianOffset) * .pi / 180))
        memRadianOffset += 10
    }

    private func showMemCleanedView(_ show: Bool, _ purgeSize: UInt64, _ totalSize: UInt64) {
        let rate = totalSize > 0 ? Double(purgeSize) / Double(totalSize) : 0
        if show { memCountText?.stringValue = "\(Int((rate * 100).rounded()))%" }
        guard toggle(memCleanedView, show) else { return }
        let containerView = NSView()
        memCleanedView = containerView
        let memIcon = NSImageView(frame: NSRect(x: 0, y: 0, width: 10, height: 10))
        memIcon.image = NSImage(named: "koix_cleaner_mem_gray")
        layoutMemView(containerView, memIcon)
        let text1 = KXViewHelper.createNormalLabel(12, fontColor: KXAppThemeHelper.getTitleColor())
        text1.stringValue = MONL("已释放")
        containerView.monAdd(text1)
        let countText = KXViewHelper.createNormalLabel(14, fontColor: NSColor(hex: 0xFFAA09))
        countText.stringValue = "\(Int((rate * 100).rounded()))%"
        containerView.monAdd(countText)
        memCountText = countText
        let text2 = KXViewHelper.createNormalLabel(12, fontColor: KXAppThemeHelper.getTitleColor())
        text2.stringValue = MONL("内存")
        containerView.monAdd(text2)
        MONActivate([
            text1.centerYAnchor.constraint(equalTo: containerView.centerYAnchor),
            text1.leftAnchor.constraint(equalTo: memIcon.rightAnchor, constant: 2),
            countText.centerYAnchor.constraint(equalTo: containerView.centerYAnchor),
            countText.leftAnchor.constraint(equalTo: text1.rightAnchor, constant: 8),
            text2.centerYAnchor.constraint(equalTo: containerView.centerYAnchor),
            text2.leftAnchor.constraint(equalTo: countText.rightAnchor, constant: 8),
        ])
    }

    // MARK: process list

    private func setupMemoryOutlineView() {
        let container = NSScrollView(frame: NSRect(x: 10, y: 10, width: 300, height: 250))
        container.autohidesScrollers = true
        processMemContainer = container

        let outline = AcceptSubViewClickOutlineView()
        listView = outline
        outline.selectionHighlightStyle = .none
        outline.floatsGroupRows = false
        outline.indentationMarkerFollowsCell = false
        outline.headerView = nil
        outline.backgroundColor = KXAppThemeHelper.getMainBgColor()
        outline.style = .fullWidth
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("col1"))
        column.resizingMask = .autoresizingMask
        column.isEditable = false
        column.minWidth = 340
        column.headerCell.stringValue = "header"
        outline.addTableColumn(column)
        outline.outlineTableColumn = column
        outline.delegate = self
        outline.dataSource = self

        view.monAdd(container)
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.red.cgColor
        MONActivate([
            container.leftAnchor.constraint(equalTo: view.leftAnchor),
            container.rightAnchor.constraint(equalTo: view.rightAnchor),
            container.topAnchor.constraint(equalTo: view.topAnchor, constant: 141),
            container.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        container.documentView = outline

        let placeHolder = KXViewHelper.createNormalImageView()
        view.monAdd(placeHolder)
        placeHolder.isHidden = true
        placeHolder.image = NSImage(named: "process_mem_placeholder")
        processMemPlaceHolderImageView = placeHolder
        MONActivate([
            placeHolder.widthAnchor.constraint(equalToConstant: 168),
            placeHolder.heightAnchor.constraint(equalToConstant: 159),
            placeHolder.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            placeHolder.topAnchor.constraint(equalTo: view.topAnchor, constant: 158),
        ])
    }

    private func receivedRAMInfoChanged(_ note: Notification) {
        if actionMemCleaning { return }
        let info = note.object as? [String: Any]
        let sizes = (info?["SizeArray"] ?? STATMonitorFunction.shared.memoryStateInfo()?["SizeArray"]) as? [NSNumber]
        guard let sizes, sizes.count > 5 else { return }
        let total = sizes[4].uint64Value
        let used = total > sizes[5].uint64Value ? total - sizes[5].uint64Value : 0
        let rate = total > 0 ? Double(used) / Double(total) : 0
        DispatchQueue.main.async {
            self.showMemCleaningView(false)
            self.cancelMemReleaseAnimation()
            self.showMemCleanedView(false, 0, 0)
            self.showMemContainerView(true)
            self.memUsageText?.stringValue = "\(Int((rate * 100).rounded()))%"
            self.refreshProcMemUI(info: info, mode: .notify)
        }
    }

    private func refreshProcMemUI(info: [String: Any]?, mode: RefreshMode) {
        guard mode == .kill || mode == .show || !NSEvent.mouseInView(listView) else { return }
        STATProcess.processInfo { [weak self] processInfos in
            guard let self else { return }
            var processes = processInfos
            let top = STATMemoryTop.shared.topMemoryArray
            if !top.isEmpty {
                var sizes: [Int32: UInt64] = [:]
                for item in top { sizes[item.pid] = item.resident_size }
                for process in processes {
                    if let size = sizes[process.pid] { process.resident_size = size }
                }
            }
            processes.sort { $0.resident_size > $1.resident_size }
            // At most 20, regular (Dock) apps only.
            var head: [STATProcessInfoData] = []
            for process in processes {
                if let app = NSRunningApplication(processIdentifier: process.pid), app.activationPolicy == .regular {
                    head.append(process)
                }
                if head.count >= Self.maxCountItem { break }
            }
            // Built here and handed to the main queue; not touched on this queue afterwards.
            nonisolated(unsafe) let items: [MONMemoryItem] = head.map { data in
                let app = NSRunningApplication(processIdentifier: data.pid)
                let item = MONMemoryItem()
                item.icon = app?.icon ?? data.pExecutePath.map { NSWorkspace.shared.icon(forFile: $0) }
                item.name = app?.localizedName ?? data.pName
                item.pid = data.pid
                item.memorySize = data.resident_size
                return item
            }
            DispatchQueue.main.async {
                self.memoryItems = items
                self.processMemContainer.isHidden = items.isEmpty
                self.processMemPlaceHolderImageView.isHidden = !items.isEmpty
                self.listView.reloadData()
            }
        }
    }

    // MARK: NSOutlineViewDataSource / Delegate

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        item == nil ? min(memoryItems.count, Self.maxCountItem) : 0
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        memoryItems[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool { false }

    func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat { 38 }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let memoryItem = item as? MONMemoryItem else { return nil }
        let identifier = NSUserInterfaceItemIdentifier("Cell")
        let cellView = (outlineView.makeView(withIdentifier: identifier, owner: nil) as? MONMemoryCellView) ?? {
            let cell = MONMemoryCellView()
            cell.identifier = identifier
            return cell
        }()
        cellView.killDelegate = self
        cellView.procImageView.image = memoryItem.icon
        cellView.procField.stringValue = memoryItem.name ?? ""
        cellView.procField.allowsExpansionToolTips = true
        cellView.memoryField.stringValue = String.stringFromDiskSize(memoryItem.memorySize)
        cellView.progress = calculateMemItemRate(memoryItem)
        cellView.outlineView = listView
        cellView.cellRow = listView.row(forItem: item)
        cellView.needsDisplay = true
        cellView.needsUpdateConstraints = true
        return cellView
    }

    private func calculateMemItemRate(_ item: MONMemoryItem) -> Double {
        guard let first = memoryItems.first, first.memorySize > 0 else { return 0 }
        return Double(item.memorySize) / Double(first.memorySize)
    }

    // MARK: actions

    func killProcess(_ sender: NSView?) {
        NotificationCenter.default.post(name: MONConst.killProcessAtMonitor, object: self)
        guard let sender else { return }
        let row = listView.row(for: sender)
        guard row != -1, let item = listView.item(atRow: row) as? MONMemoryItem else { return }
        STATProcess.killProcess(item.pid)
        STATMonitor.shared.refreshProcessInfo()
        refreshProcMemUI(info: nil, mode: .kill)
    }

    @objc private func clickTrashClean() {
        let manager = MONTrashManager.shared
        guard manager.isAvailable else {
            // The junk engine lives in the main app: open it and scan again once it's up.
            NotificationCenter.default.post(name: MONConst.popoverDismiss, object: nil)
            MONMainApp.launch { ok in
                guard ok else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { MONTrashManager.shared.startTrashScan() }
            }
            return
        }
        showTrashContainerView(false, 0)
        showTrashCleaningView(true)
        cleanProgressView?.value = 0
        manager.cleanTrash()
    }

    @objc private func onMemClean() {
        actionMemCleaning = true
        showMemContainerView(false)
        showMemCleanedView(false, 0, 0)
        showMemCleaningView(true)

        let before = STATMonitorFunction.shared.memoryStateInfo()?["SizeArray"] as? [NSNumber]
        let startUsed: UInt64 = {
            guard let before, before.count > 5, before[4].uint64Value > before[5].uint64Value else { return 0 }
            return before[4].uint64Value - before[5].uint64Value
        }()
        DispatchQueue.global(qos: .default).async {
            STATPurgeRAM.purge()
            DispatchQueue.main.async {
                let after = STATMonitorFunction.shared.memoryStateInfo()?["SizeArray"] as? [NSNumber]
                var total: UInt64 = 0
                var endUsed: UInt64 = 0
                if let after, after.count > 5 {
                    total = after[4].uint64Value
                    endUsed = total > after[5].uint64Value ? total - after[5].uint64Value : 0
                }
                let purged = startUsed > endUsed ? startUsed - endUsed : 0
                self.showMemCleanedView(true, purged, total)
                DispatchQueue.global(qos: .default).asyncAfter(deadline: .now() + 3) {
                    DispatchQueue.main.async { self.actionMemCleaning = false }
                }
            }
        }
    }

    // MARK: MONLiteCleanerDelegate

    func scanProgressInfo(_ value: Float, scanPath: String?) {
        DispatchQueue.main.async { self.cleanProgressView?.value = value / 2 }
    }

    func scanDidEnd() {}

    func cleanProgressInfo(_ value: Float) {
        DispatchQueue.main.async { self.cleanProgressView?.value = value / 2 + 0.5 }
    }

    func cleanDidEnd(_ size: UInt64) {
        NSLog("[KoiXMonitor] cleanDidEnd size=%llu", size)
        DispatchQueue.main.async {
            self.showTrashContainerView(false, 0)
            self.showTrashCleaningView(false)
            self.showTrashCleanedView(false, 0)
            self.showTrashCleanessView(true)
        }
    }
}

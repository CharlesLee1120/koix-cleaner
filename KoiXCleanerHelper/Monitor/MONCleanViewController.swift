// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// The "清理释放" tab: junk quick clean on top, memory usage with "释放",
/// then the apps using the most memory. Non-flipped.
final class MONCleanViewController: NSViewController, MONKillProcessDelegate, MONLiteCleanerDelegate,
    NSOutlineViewDelegate, NSOutlineViewDataSource {
    private enum RefreshMode { case notify, kill, show }
    private nonisolated static let maxCountItem = 20
    private static let heroHeight: CGFloat = 84
    private static let memRowHeight: CGFloat = 44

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
    private var memReleaseImageView: KXSymbolView?
    private var memTipsText: NSTextField?
    // Also read by the nonisolated deinit, after the last reference is gone.
    private nonisolated(unsafe) var memReleaseTimer: Timer?
    private var memRadianOffset = 0
    private var trashCountText: NSTextField?
    private var trashCleanedCountText: NSTextField?
    private var trashCleanedTipsText: NSTextField?
    private var memUsageText: NSTextField?
    private var processMemContainer: NSScrollView!
    private var processMemPlaceHolderImageView: NSView!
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
        NotificationCenter.default.post(name: HelperConst.cleanViewWillDisappear, object: nil)
        super.viewWillDisappear()
        STATMemoryTop.shared.stopStatMemory()
    }

    deinit {
        if let memoryObserver { NotificationCenter.default.removeObserver(memoryObserver) }
        memReleaseTimer?.invalidate()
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

    /// Icon tile, title and subtitle of one junk state; the views of a state are built once.
    private struct Hero {
        let container: NSView
        let title: NSTextField
        let subtitle: NSTextField
    }

    private func makeHero(symbol: String, tint: NSColor, title: String, subtitle: String, numeric: Bool = false) -> Hero {
        let container = NSView()
        view.monAdd(container)

        let tile = KXFillView(tint.withAlphaComponent(0.14), radius: 12)
        container.monAdd(tile)
        let icon = KXSymbolView(symbol, size: 22, weight: .medium, color: tint)
        tile.monAdd(icon)

        let titleText = NSTextField(labelWithString: title)
        titleText.font = numeric ? .kxRounded(22) : .systemFont(ofSize: 16, weight: .semibold)
        titleText.textColor = .labelColor
        titleText.lineBreakMode = .byTruncatingTail
        container.monAdd(titleText)
        let subtitleText = NSTextField(labelWithString: subtitle)
        subtitleText.font = .systemFont(ofSize: 12)
        subtitleText.textColor = .secondaryLabelColor
        container.monAdd(subtitleText)

        MONActivate([
            container.leftAnchor.constraint(equalTo: view.leftAnchor),
            container.rightAnchor.constraint(equalTo: view.rightAnchor),
            container.topAnchor.constraint(equalTo: view.topAnchor),
            container.heightAnchor.constraint(equalToConstant: Self.heroHeight),
            tile.leftAnchor.constraint(equalTo: container.leftAnchor, constant: 16),
            tile.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            tile.widthAnchor.constraint(equalToConstant: 48),
            tile.heightAnchor.constraint(equalToConstant: 48),
            icon.centerXAnchor.constraint(equalTo: tile.centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: tile.centerYAnchor),
            titleText.leftAnchor.constraint(equalTo: tile.rightAnchor, constant: 14),
            titleText.bottomAnchor.constraint(equalTo: container.centerYAnchor, constant: 2),
            titleText.rightAnchor.constraint(lessThanOrEqualTo: container.rightAnchor, constant: -96),
            subtitleText.leftAnchor.constraint(equalTo: titleText.leftAnchor),
            subtitleText.topAnchor.constraint(equalTo: titleText.bottomAnchor, constant: 2),
        ])
        return Hero(container: container, title: titleText, subtitle: subtitleText)
    }

    private func showTrashContainerView(_ show: Bool, _ trashSize: Int) {
        guard toggle(trashContainerView, show) else {
            if trashSize != 0 { trashCountText?.stringValue = sizeText(trashSize) }
            return
        }
        let hero = makeHero(symbol: "trash", tint: .systemOrange, title: sizeText(trashSize),
                            subtitle: KXText("垃圾可清理", "Junk you can clean"), numeric: true)
        trashContainerView = hero.container
        trashCountText = hero.title

        let cleanButton = KXPillButton(MONL("清理"), primary: true, target: self, action: #selector(clickTrashClean))
        hero.container.monAdd(cleanButton)
        MONActivate([
            cleanButton.centerYAnchor.constraint(equalTo: hero.container.centerYAnchor),
            cleanButton.rightAnchor.constraint(equalTo: hero.container.rightAnchor, constant: -16),
            cleanButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 64),
            cleanButton.heightAnchor.constraint(equalToConstant: 28),
        ])
    }

    private func showTrashCleaningView(_ show: Bool) {
        guard toggle(trashCleaningView, show) else { return }
        let hero = makeHero(symbol: "sparkles", tint: .controlAccentColor, title: MONL("正在清理中..."), subtitle: "")
        trashCleaningView = hero.container
        hero.subtitle.isHidden = true

        let progressView = KXProgressView(frame: NSRect(x: 0, y: 0, width: 186, height: 4))
        progressView.backColor = NSColor.labelColor.withAlphaComponent(0.08)
        progressView.fillColor = .controlAccentColor
        progressView.minValue = 0
        progressView.maxValue = 1
        progressView.value = 0.5
        progressView.wantsLayer = true
        hero.container.monAdd(progressView)
        cleanProgressView = progressView
        MONActivate([
            progressView.leftAnchor.constraint(equalTo: hero.title.leftAnchor),
            progressView.rightAnchor.constraint(equalTo: hero.container.rightAnchor, constant: -20),
            progressView.heightAnchor.constraint(equalToConstant: 4),
            progressView.topAnchor.constraint(equalTo: hero.title.bottomAnchor, constant: 9),
        ])
    }

    private func showTrashCleanedView(_ show: Bool, _ size: UInt64) {
        guard toggle(trashCleanedView, show) else {
            if size > 0 { trashCleanedTipsText?.stringValue = String(format: MONL("本次清理 %@"), String.stringFromDiskSize(size)) }
            return
        }
        let hero = makeHero(symbol: "checkmark", tint: .systemGreen, title: MONL("垃圾已清理"),
                            subtitle: String(format: MONL("本次清理 %@"), String.stringFromDiskSize(size)))
        trashCleanedView = hero.container
        trashCleanedCountText = hero.title
        trashCleanedTipsText = hero.subtitle
    }

    private func showTrashCleanessView(_ show: Bool) {
        guard toggle(trashCleannessView, show) else { return }
        trashCleannessView = makeHero(symbol: "checkmark.seal", tint: .systemGreen,
                                      title: MONL("你的电脑很干净"), subtitle: MONL("继续保持哦")).container
    }

    private func showScanningTrashView(_ show: Bool) {
        guard toggle(trashScanningView, show) else { return }
        trashScanningView = makeHero(symbol: "magnifyingglass", tint: .controlAccentColor,
                                     title: MONL("正在扫描中..."), subtitle: MONL("请等待一会")).container
    }

    // MARK: memory views

    /// The memory row under the junk area: hairline on top, symbol on the left.
    private func layoutMemView(_ containerView: NSView, _ memIcon: NSView) {
        let division = NSBox()
        division.boxType = .separator
        containerView.monAdd(division)
        view.monAdd(containerView)
        containerView.monAdd(memIcon)
        MONActivate([
            containerView.leftAnchor.constraint(equalTo: view.leftAnchor),
            containerView.rightAnchor.constraint(equalTo: view.rightAnchor),
            containerView.heightAnchor.constraint(equalToConstant: Self.memRowHeight),
            containerView.topAnchor.constraint(equalTo: view.topAnchor, constant: Self.heroHeight),
            division.leftAnchor.constraint(equalTo: containerView.leftAnchor, constant: 16),
            division.rightAnchor.constraint(equalTo: containerView.rightAnchor, constant: -16),
            division.topAnchor.constraint(equalTo: containerView.topAnchor),
            memIcon.centerYAnchor.constraint(equalTo: containerView.centerYAnchor),
            memIcon.centerXAnchor.constraint(equalTo: containerView.leftAnchor, constant: 26),
        ])
    }

    private func memLabel(_ text: String, color: NSColor = .labelColor, weight: NSFont.Weight = .regular) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 12.5, weight: weight)
        label.textColor = color
        return label
    }

    private func showMemContainerView(_ show: Bool) {
        guard toggle(memContainerView, show) else { return }
        let containerView = NSView()
        memContainerView = containerView
        let memIcon = KXSymbolView("memorychip", size: 14)
        layoutMemView(containerView, memIcon)

        let tipsText = memLabel(MONL("内存占用"))
        containerView.monAdd(tipsText)
        let countText = memLabel("50%", weight: .semibold)
        countText.font = .kxRounded(13)
        containerView.monAdd(countText)
        memUsageText = countText
        let releaseButton = KXTextLinkButton(MONL("释放"), target: self, action: #selector(onMemClean))
        containerView.monAdd(releaseButton)
        MONActivate([
            tipsText.centerYAnchor.constraint(equalTo: containerView.centerYAnchor),
            tipsText.leftAnchor.constraint(equalTo: containerView.leftAnchor, constant: 44),
            countText.firstBaselineAnchor.constraint(equalTo: tipsText.firstBaselineAnchor),
            countText.leftAnchor.constraint(equalTo: tipsText.rightAnchor, constant: 6),
            releaseButton.centerYAnchor.constraint(equalTo: containerView.centerYAnchor),
            releaseButton.rightAnchor.constraint(equalTo: containerView.rightAnchor, constant: -16),
        ])
    }

    /// Memory usage in orange once it gets high.
    private func setMemUsage(_ rate: Double) {
        memUsageText?.stringValue = "\(Int((rate * 100).rounded()))%"
        memUsageText?.textColor = rate >= 0.8 ? .systemOrange : .labelColor
    }

    private func showMemCleaningView(_ show: Bool) {
        guard toggle(memCleaningView, show) else {
            if show { startMemReleaseAnimation() }
            return
        }
        let containerView = NSView()
        memCleaningView = containerView
        let memIcon = KXSymbolView("arrow.triangle.2.circlepath", size: 13, weight: .medium, color: .controlAccentColor)
        memIcon.wantsLayer = true
        memReleaseImageView = memIcon
        layoutMemView(containerView, memIcon)
        let tipsText = memLabel(MONL("正在释放内存"))
        containerView.monAdd(tipsText)
        memTipsText = tipsText
        MONActivate([
            tipsText.centerYAnchor.constraint(equalTo: containerView.centerYAnchor),
            tipsText.leftAnchor.constraint(equalTo: containerView.leftAnchor, constant: 44),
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
        let memIcon = KXSymbolView("checkmark.circle", size: 14, color: .systemGreen)
        layoutMemView(containerView, memIcon)
        let text1 = memLabel(MONL("已释放"))
        containerView.monAdd(text1)
        let countText = memLabel("\(Int((rate * 100).rounded()))%")
        countText.font = .kxRounded(13)
        countText.textColor = .systemGreen
        containerView.monAdd(countText)
        memCountText = countText
        let text2 = memLabel(MONL("内存"))
        containerView.monAdd(text2)
        MONActivate([
            text1.centerYAnchor.constraint(equalTo: containerView.centerYAnchor),
            text1.leftAnchor.constraint(equalTo: containerView.leftAnchor, constant: 44),
            countText.firstBaselineAnchor.constraint(equalTo: text1.firstBaselineAnchor),
            countText.leftAnchor.constraint(equalTo: text1.rightAnchor, constant: 6),
            text2.firstBaselineAnchor.constraint(equalTo: text1.firstBaselineAnchor),
            text2.leftAnchor.constraint(equalTo: countText.rightAnchor, constant: 6),
        ])
    }

    // MARK: process list

    private func setupMemoryOutlineView() {
        let caption = NSTextField(labelWithString: KXText("占用内存较多的应用", "Apps using the most memory"))
        caption.font = .systemFont(ofSize: 11, weight: .medium)
        caption.textColor = .tertiaryLabelColor
        view.monAdd(caption)

        let container = NSScrollView(frame: NSRect(x: 10, y: 10, width: 300, height: 250))
        container.autohidesScrollers = true
        container.drawsBackground = false
        container.scrollerStyle = .overlay
        processMemContainer = container

        let outline = AcceptSubViewClickOutlineView()
        listView = outline
        outline.selectionHighlightStyle = .none
        outline.floatsGroupRows = false
        outline.indentationMarkerFollowsCell = false
        outline.headerView = nil
        outline.backgroundColor = .clear
        outline.style = .fullWidth
        outline.intercellSpacing = NSSize(width: 0, height: 2)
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
        let listTop = Self.heroHeight + Self.memRowHeight
        MONActivate([
            caption.leftAnchor.constraint(equalTo: view.leftAnchor, constant: 16),
            caption.topAnchor.constraint(equalTo: view.topAnchor, constant: listTop + 2),
            container.leftAnchor.constraint(equalTo: view.leftAnchor),
            container.rightAnchor.constraint(equalTo: view.rightAnchor),
            container.topAnchor.constraint(equalTo: caption.bottomAnchor, constant: 6),
            container.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -4),
        ])
        container.documentView = outline

        // Shown when no regular app is running.
        let placeHolder = NSStackView()
        placeHolder.orientation = .vertical
        placeHolder.spacing = 8
        let emptyIcon = KXSymbolView("square.dashed", size: 28, weight: .light, color: .tertiaryLabelColor)
        let emptyText = NSTextField(labelWithString: KXText("没有正在运行的应用", "No apps running"))
        emptyText.font = .systemFont(ofSize: 12)
        emptyText.textColor = .secondaryLabelColor
        placeHolder.addArrangedSubview(emptyIcon)
        placeHolder.addArrangedSubview(emptyText)
        view.monAdd(placeHolder)
        placeHolder.isHidden = true
        processMemPlaceHolderImageView = placeHolder
        MONActivate([
            placeHolder.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            placeHolder.centerYAnchor.constraint(equalTo: container.centerYAnchor),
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
            self.setMemUsage(rate)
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

    func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat { 32 }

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
        NotificationCenter.default.post(name: HelperConst.killProcessAtMonitor, object: self)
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
            NotificationCenter.default.post(name: HelperConst.popoverDismiss, object: nil)
            HelperMainApp.launch { ok in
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
        NSLog("[KoiX Cleaner Helper] cleanDidEnd size=%llu", size)
        DispatchQueue.main.async {
            self.showTrashContainerView(false, 0)
            self.showTrashCleaningView(false)
            self.showTrashCleanedView(false, 0)
            self.showTrashCleanessView(true)
        }
    }
}

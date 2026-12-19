// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

// The view is flipped (origin top-left).

private func KXRound(_ frame: NSRect, _ r: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: frame, xRadius: r, yRadius: r)
}

enum KXButtonStyle { case navigation, shortcut, primary, secondary }

final class KXButton: NSButton {
    var kind: KXButtonStyle = .navigation
    var symbol: String?
    var detail: String = ""
    var tile: NSColor = .systemBlue
    var hovered = false
    private var tracking: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        // .activeAlways: with .activeInKeyWindow, mouseExited is lost when a click opens another
        // window (Disk Usage, Move Files) or an alert, and the button stays drawn as hovered.
        let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeAlways, .mouseEnteredAndExited],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { hovered = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovered = false; needsDisplay = true }

    /// A hidden button gets no mouseExited either.
    override func viewDidHide() {
        super.viewDidHide()
        hovered = false
    }

    override func draw(_ dirtyRect: NSRect) {
        let primary = kind == .primary
        let selected = kind == .navigation && state == .on
        let active = hovered && isEnabled
        let tint = NSColor.systemBlue
        var ink: NSColor = primary ? .white : .labelColor
        var fill = NSColor.labelColor.withAlphaComponent(selected ? 0.09 : active ? 0.045 : 0)
        if primary { fill = NSColor(hex: active ? 0x006ad8 : 0x0878eb) }
        if isHighlighted { fill = fill.blended(withFraction: 0.14, of: .black) ?? fill }
        if !isEnabled {
            if primary { fill = fill.withAlphaComponent(0.38) } else { ink = .disabledControlTextColor }
        }
        fill.setFill()
        KXRound(bounds, primary ? 11 : 8).fill()
        let font = NSFont.systemFont(ofSize: 14, weight: (primary || selected) ? .semibold : .regular)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: ink]
        let text = (title as NSString).size(withAttributes: attrs)
        let mid = bounds.midY
        var x: CGFloat = 12
        if kind == .shortcut {
            let gradient = NSGradient(starting: tile.blended(withFraction: 0.35, of: .white) ?? tile, ending: tile)
            gradient?.draw(in: KXRound(NSRect(x: 15, y: mid - 16, width: 32, height: 32), 9), angle: 90)
            KXDrawSymbol(symbol, .white, NSRect(x: 21, y: mid - 10, width: 20, height: 20))
            KXDrawSymbol("chevron.right", .tertiaryLabelColor, NSRect(x: bounds.maxX - 32, y: mid - 7, width: 14, height: 14))
            x = 60
            let muted: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.secondaryLabelColor]
            (detail as NSString).draw(at: NSPoint(x: x + text.width + 16, y: mid - (detail as NSString).size(withAttributes: muted).height / 2),
                                      withAttributes: muted)
        } else {
            if kind != .navigation { x = (bounds.width - text.width - 27) / 2 }
            KXDrawSymbol(symbol, primary ? ink : tint, NSRect(x: x, y: mid - 9, width: 18, height: 18))
            x += 27
        }
        (title as NSString).draw(at: NSPoint(x: x, y: mid - text.height / 2), withAttributes: attrs)
    }
}

/// One dashboard page: sidebar title, SF Symbol, tool router key, hero headline, caption.
private struct KXPage {
    let title: String, symbol: String, tool: String, headline: String, caption: String
}

final class KXDashboard: NSView {
    private let scanner: SCSmartCleanController
    private let tools: KXToolRouter
    private let pages: [KXPage]
    private var navigation: [KXButton] = []
    private var shortcuts: [KXButton] = []
    private var heading: NSTextField!, headline: NSTextField!, caption: NSTextField!
    private var diskName: NSTextField!, diskSize: NSTextField!, legend: NSTextField!, section: NSTextField!
    private var action: KXButton!, back: KXButton!
    private var progress: NSProgressIndicator!
    private var access: NSButton!
    /// Everything of the overview page right of the sidebar; hidden while a tool is shown.
    private var overview: [NSView] = []
    /// The embedded tool on screen, if any.
    private var shownTool: KXToolController?
    /// Where embedded tools go: right of the sidebar, below the header.
    private static let toolArea = NSRect(origin: NSPoint(x: 193, y: 52), size: KXToolPage.size)
    private var timer: Timer?
    private var page = 0
    private var usage: CGFloat = 0
    private var reviewing = false
    private var stopping = false

    override var isFlipped: Bool { true }

    init(scanner: SCSmartCleanController, tools: KXToolRouter) {
        self.scanner = scanner
        self.tools = tools
        pages = [
            KXPage(title: KXText("智能清理", "Smart Clean"), symbol: "sparkles", tool: "",
                   headline: KXText("给 Mac 腾出空间", "Free up space on your Mac"),
                   caption: KXText("查找缓存、日志和不再需要的临时文件", "Find caches, logs and temporary files.")),
            KXPage(title: KXText("大文件", "Large Files"), symbol: "doc.text", tool: KXToolRouter.bigFile,
                   headline: KXText("找出占空间的大文件", "Find large files"),
                   caption: KXText("查找超过 50 MB 的文件", "Find files larger than 50 MB.")),
            KXPage(title: KXText("重复文件", "Duplicates"), symbol: "doc.on.doc", tool: KXToolRouter.duplicate,
                   headline: KXText("保留一份就好", "Keep one copy"),
                   caption: KXText("比对文件内容，找出重复副本", "Compare file contents to find identical copies.")),
            KXPage(title: KXText("相似照片", "Similar Photos"), symbol: "photo.on.rectangle", tool: KXToolRouter.photo,
                   headline: KXText("整理相似照片", "Organize similar photos"),
                   caption: KXText("按画面相似度分组，挑选要保留的照片", "Group similar photos and choose the ones to keep.")),
            KXPage(title: KXText("空间分析", "Disk Usage", context: "侧栏"), symbol: "chart.pie", tool: KXToolRouter.spaceAnalyse,
                   headline: KXText("查看磁盘占用", "Explore disk usage"),
                   caption: KXText("按文件夹查看空间分布", "Explore storage by folder.")),
            KXPage(title: KXText("应用卸载", "Uninstaller"), symbol: "square.grid.2x2", tool: KXToolRouter.uninstall,
                   headline: KXText("管理已安装应用", "Manage installed apps"),
                   caption: KXText("查看应用及其关联文件的占用空间", "Review apps and their associated files.")),
            KXPage(title: KXText("启动项", "Login Items"), symbol: "power", tool: KXToolRouter.loginItem,
                   headline: KXText("管理登录启动项", "Manage login items"),
                   caption: KXText("选择登录时自动运行的应用", "Choose which apps open when you sign in.")),
            KXPage(title: KXText("隐私清理", "Privacy"), symbol: "shield", tool: KXToolRouter.privacy,
                   headline: KXText("清理浏览痕迹", "Clear browsing data"),
                   caption: KXText("按需选择浏览历史、Cookie 和缓存", "Review browser history, cookies and caches.")),
        ]
        super.init(frame: NSRect(x: 0, y: 0, width: 1000, height: 618))
        buildDashboard()
        scanner.dashboardDidChange = { [weak self] in self?.scannerChanged() }
        scanner.selectionChanged = { [weak self] bytes in self?.updateSelection(bytes) }
        scannerChanged()
        refreshDisk()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    @discardableResult
    private func label(_ text: String, _ rect: NSRect, size: CGFloat, bold: Bool) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.frame = rect
        field.font = .systemFont(ofSize: size, weight: bold ? .semibold : .regular)
        field.textColor = bold ? .labelColor : .secondaryLabelColor
        field.lineBreakMode = .byTruncatingTail
        addSubview(field)
        return field
    }

    private func button(_ style: KXButtonStyle, _ rect: NSRect, _ selector: Selector) -> KXButton {
        let b = KXButton(frame: rect)
        b.isBordered = false
        b.kind = style
        b.target = self
        b.action = selector
        addSubview(b)
        return b
    }

    private func buildDashboard() {
        var y: CGFloat = 55
        for i in pages.indices {
            if i == 0 || i == 1 || i == 5 {
                let group = i == 0 ? KXText("概览", "Overview") : i == 1 ? KXText("文件整理", "Files") : KXText("系统管理", "System")
                if i != 0 { y += 17 }
                label(group, NSRect(x: 20, y: y, width: 150, height: 18), size: 12, bold: false)
                y += 22
            }
            let b = button(.navigation, NSRect(x: 10, y: y, width: 164, height: 37), #selector(navigate(_:)))
            b.title = pages[i].title
            b.symbol = pages[i].symbol
            b.tag = i
            navigation.append(b)
            y += 39
        }
        let move = button(.navigation, NSRect(x: 10, y: y, width: 164, height: 37), #selector(openFileMove(_:)))
        move.title = KXText("文件搬家", "Move Files", context: "侧栏")
        move.symbol = "folder.badge.plus"
        move.tag = NSNotFound
        navigation.append(move)

        label("KoiX", NSRect(x: 20, y: 577, width: 48, height: 26), size: 18, bold: true)
        label("Cleaner", NSRect(x: 67, y: 580, width: 90, height: 22), size: 14, bold: false)
        heading = label("", NSRect(x: 212, y: 16, width: 144, height: 24), size: 15, bold: true)
        label("KoiX Cleaner", NSRect(x: 364, y: 18, width: 160, height: 21), size: 13, bold: false)
        headline = label("", NSRect(x: 247, y: 118, width: 490, height: 47), size: 31, bold: true)
        caption = label("", NSRect(x: 248, y: 170, width: 460, height: 24), size: 14, bold: false)
        action = button(.primary, NSRect(x: 250, y: 217, width: 159, height: 42), #selector(performAction(_:)))
        back = button(.secondary, NSRect(x: 420, y: 217, width: 140, height: 42), #selector(resetScan(_:)))
        back.symbol = "arrow.left"
        back.title = KXText("返回概览", "Back")
        progress = NSProgressIndicator(frame: NSRect(x: 250, y: 200, width: 355, height: 6))
        progress.isIndeterminate = false
        progress.maxValue = 1
        addSubview(progress)
        diskName = label("", NSRect(x: 239, y: 317, width: 345, height: 24), size: 15, bold: true)
        diskSize = label("", NSRect(x: 585, y: 319, width: 385, height: 22), size: 13, bold: false)
        diskSize.alignment = .right
        legend = label("", NSRect(x: 213, y: 365, width: 745, height: 22), size: 12, bold: false)
        section = label(KXText("常用工具", "Quick access"), NSRect(x: 212, y: 397, width: 380, height: 24), size: 15, bold: true)
        let colors = [NSColor(hex: 0x278afb), NSColor(hex: 0x9065ed), NSColor(hex: 0x0ab59e)]
        for i in 0..<3 {
            let b = button(.shortcut, NSRect(x: 214, y: 427 + CGFloat(i) * 55, width: 754, height: 54), #selector(navigate(_:)))
            b.tile = colors[i]
            shortcuts.append(b)
        }
        overview = [headline, caption, action, back, progress, diskName, diskSize, legend, section] + shortcuts
        access = NSButton(title: KXText("访问受限 · 查看权限", "Limited access · Permissions"),
                          target: self, action: #selector(showPermissions(_:)))
        access.font = .systemFont(ofSize: 12)
        access.isBordered = false
        access.contentTintColor = .systemBlue
        access.alignment = .right
        access.frame = NSRect(x: 776, y: 15, width: 200, height: 25)
        addSubview(access)
        let list = scanner.reviewList
        list.removeFromSuperview()
        list.translatesAutoresizingMaskIntoConstraints = true
        list.frame = NSRect(x: 0, y: 176, width: 1000, height: 442)
        addSubview(list)
    }

    func refreshDisk() {
        let root = URL(fileURLWithPath: NSHomeDirectory())
        let values = try? root.resourceValues(forKeys: [.volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey])
        let capacity = Int64(values?.volumeTotalCapacity ?? 0)
        let available = values?.volumeAvailableCapacity.map(Int64.init)
        let free = min(capacity, available ?? 0)
        diskName.stringValue = values?.volumeName ?? KXText("本机磁盘", "Local disk")
        usage = 0
        if capacity > 0, available != nil {
            usage = CGFloat(Double(capacity - free) / Double(capacity))
            diskSize.stringValue = String(format: KXText("可用 %@ / %@", "%@ available of %@"), KXSize(free), KXSize(capacity))
            legend.stringValue = String(format: KXText("已用 %@   ·   %.1f%%", "Used %@   ·   %.1f%%"), KXSize(capacity - free), usage * 100)
        } else {
            diskSize.stringValue = KXText("无法读取磁盘容量", "Capacity unavailable")
            legend.stringValue = ""
        }
        updateAccess()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let dark = kxIsDark
        NSColor(hex: dark ? 0x222326 : 0xffffff).setFill()
        bounds.fill()
        let line = NSColor(hex: dark ? 0x414245 : 0xe4e5e7)
        if !reviewing {
            NSColor(hex: dark ? 0x2b2c30 : 0xf0f0f2).setFill()
            NSRect(x: 0, y: 0, width: 184, height: 618).fill()
            line.setFill()
            NSRect(x: 183, y: 0, width: 1, height: 618).fill()
            NSRect(x: 184, y: 52, width: 816, height: 1).fill()
            NSRect(x: 350, y: 19, width: 1, height: 16).fill()
        }
        // An embedded tool draws its own content below the header.
        if shownTool != nil { return }
        if !reviewing {
            KXDrawSymbol("internaldrive", .labelColor, NSRect(x: 214, y: 318, width: 19, height: 19))
            NSColor.labelColor.withAlphaComponent(0.085).setFill()
            KXRound(NSRect(x: 214, y: 347, width: 755, height: 10), 5).fill()
            if usage > 0 {
                let bar = NSGradient(starting: NSColor(hex: 0x398ff9), ending: NSColor(hex: 0x52b6fe))
                bar?.draw(in: KXRound(NSRect(x: 214, y: 347, width: 755 * usage, height: 10), 5), angle: 0)
            }
            line.setStroke()
            KXRound(NSRect(x: 213.5, y: 426.5, width: 755, height: 165), 15).stroke()
            for i in 1..<3 {
                NSBezierPath.strokeLine(from: NSPoint(x: 229, y: 426.5 + CGFloat(i) * 55),
                                        to: NSPoint(x: 954, y: 426.5 + CGFloat(i) * 55))
            }
        }
        let hero = reviewing ? NSRect(x: 24, y: 32, width: 952, height: 132) : NSRect(x: 213, y: 78, width: 756, height: 218)
        KXBanner.gradient(dark: dark).draw(in: KXRound(hero, 16), angle: 14)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor(hex: 0x14595d).withAlphaComponent(0.17)
        shadow.shadowBlurRadius = 8
        shadow.shadowOffset = NSSize(width: 1, height: -5)
        shadow.set()
        let art = reviewing ? NSRect(x: 34, y: 38, width: 154, height: 120) : NSRect(x: 655, y: 78, width: 279, height: 218)
        NSImage(named: "KXStar")?.draw(in: art, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        NSGraphicsContext.restoreGraphicsState()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
        subviews.forEach { $0.needsDisplay = true }
    }

    /// Embedded tools are shown in the content area; the others (Disk Usage) open their window.
    @objc private func navigate(_ sender: KXButton) {
        let tool = pages[sender.tag].tool
        if !tool.isEmpty && !KXToolRouter.embedded.contains(tool) {
            tools.openTool(tool)
            return
        }
        page = sender.tag
        renderPage()
    }

    private func scannerChanged() {
        page = 0
        stopping = false
        timer?.invalidate()
        timer = nil
        let status = SCCleanerDataCenter.shared.status
        if status == .scanProgress || status == .cleanProgress {
            timer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateProgress() }
            }
        }
        renderPage()
        if status == .cleanResult || status == .mainPage { refreshDisk() }
    }

    private func updateProgress() {
        let center = SCCleanerDataCenter.shared
        let cleaning = center.status == .cleanProgress
        scanner.refreshDashboardProgress()
        progress.doubleValue = center.progressValue
        caption.stringValue = String(format: cleaning ? KXText("剩余 %@", "%@ remaining") : KXText("已发现 %@", "Found %@"),
                                     KXSize(cleaning ? center.cleanLeftSize : center.totalSize))
    }

    private func updateSelection(_ bytes: UInt64) {
        guard reviewing else { return }
        headline.stringValue = String(format: KXText("已选择 %@", "%@ selected"), KXSize(bytes))
        action.isEnabled = bytes > 0
    }

    private func renderPage() {
        let center = SCCleanerDataCenter.shared
        let status = center.status
        let busy = status == .scanProgress || status == .cleanProgress
        reviewing = status == .scanResult && page == 0
        // Every page but the overview is an embedded tool.
        let tool = page != 0 ? KXToolRouter.shared.embeddedController(for: pages[page].tool) : nil
        subviews.forEach { $0.isHidden = reviewing }
        overview.forEach { $0.isHidden = reviewing || tool != nil }
        scanner.reviewList.isHidden = !reviewing
        present(tool)
        updateAccess()
        needsDisplay = true
        for b in navigation {
            b.state = b.tag == page ? .on : .off
            b.isEnabled = !busy
            b.needsDisplay = true
        }
        heading.stringValue = pages[page].title
        guard tool == nil else { return }
        progress.isHidden = !busy
        back.isHidden = !reviewing
        headline.isHidden = false
        caption.isHidden = false
        action.isHidden = false
        headline.frame = reviewing ? NSRect(x: 185, y: 59, width: 410, height: 45) : NSRect(x: 247, y: 118, width: 490, height: 47)
        caption.frame = reviewing ? NSRect(x: 186, y: 110, width: 445, height: 25) : NSRect(x: 248, y: 170, width: 460, height: 24)
        action.frame = reviewing ? NSRect(x: 774, y: 77, width: 167, height: 42) : NSRect(x: 250, y: 217, width: 159, height: 42)
        back.frame = NSRect(x: 627, y: 77, width: 137, height: 42)
        action.isEnabled = true
        action.hovered = false
        for (b, n) in zip(shortcuts, [1, 2, 5]) {
            b.tag = n
            b.isEnabled = !busy
            b.title = pages[n].title
            b.symbol = pages[n].symbol
            b.detail = pages[n].caption
            b.needsDisplay = true
        }
        headline.stringValue = pages[page].headline
        caption.stringValue = pages[page].caption
        action.title = KXText("开始扫描", "Start scan")
        action.symbol = "viewfinder"
        if reviewing {
            caption.stringValue = String(format: KXText("共发现 %@，展开分类并取消勾选要保留的文件", "Found %@. Uncheck files you want to keep."),
                                         KXSize(center.totalSize))
            action.title = KXText("下一步", "Continue")
            action.symbol = "arrow.right"
            scanner.prepareReview()
        } else if busy {
            let cleaning = status == .cleanProgress
            headline.stringValue = cleaning ? KXText("正在清理…", "Cleaning…") : KXText("正在扫描…", "Scanning…")
            action.title = KXText("取消扫描", "Cancel scan")
            action.symbol = "xmark"
            action.isHidden = cleaning
            updateProgress()
        } else if status == .scanNoResult || status == .cleanResult {
            let cleaned = status == .cleanResult
            headline.stringValue = cleaned ? KXText("清理完成", "Cleanup complete") : KXText("未发现可清理文件", "No files found")
            caption.stringValue = cleaned ? KXText("磁盘可用空间已更新", "Disk usage has been refreshed.")
                                          : KXText("已检查有权访问的文件夹", "Checked accessible folders.")
            action.title = KXText("返回概览", "Back")
            action.symbol = "arrow.left"
        }
    }

    /// Puts `tool` (or none) in the content area, keeping the other tools' state.
    private func present(_ tool: KXToolController?) {
        if let tool, tool.view.superview !== self {
            tool.view.frame = Self.toolArea
            addSubview(tool.view, positioned: .below, relativeTo: access)
        }
        for case let host as KXToolHostView in subviews { host.isHidden = host !== tool?.view }
        if let tool, tool !== shownTool { tool.toolWillAppear() }
        shownTool = tool
    }

    /// Shows the page of an embedded tool (from the status bar helper).
    func showTool(_ name: String) {
        let status = SCCleanerDataCenter.shared.status
        guard status != .scanProgress && status != .cleanProgress,
              let index = pages.firstIndex(where: { $0.tool == name }) else { return }
        page = index
        renderPage()
    }

    /// "Limited access" link in the header for tools that need Full Disk Access.
    private func updateAccess() {
        let tool = pages[page].tool
        access.isHidden = reviewing || page == 0 || !KXToolRouter.needsFullDiskAccess.contains(tool)
            || KXFullDiskAccessManager.isAuthorized
    }

    @objc private func showPermissions(_ sender: NSButton) {
        updateAccess()
        guard !access.isHidden else { return }
        KXFullDiskAccess.request(from: window,
                                 message: KXText("当前仅能访问部分文件。要扫描受保护的位置，请开启完全磁盘访问权限。",
                                                 "Only accessible files are shown. Allow Full Disk Access to scan protected folders."))
    }

    @objc private func openFileMove(_ sender: Any?) {
        tools.openTool(KXToolRouter.fileMove)
    }

    @objc private func resetScan(_ sender: Any?) {
        scanner.backAction()
    }

    @objc private func performAction(_ sender: KXButton) {
        let center = SCCleanerDataCenter.shared
        switch center.status {
        case .first, .mainPage:
            scanner.startScan()
        case .scanProgress:
            if stopping { return }
            stopping = true
            sender.isEnabled = false
            sender.title = KXText("正在停止…", "Stopping…")
            scanner.stopScan()
        case .scanResult:
            center.refreshTotalSelectSize()
            let bytes = center.totalSelectSize
            updateSelection(bytes)
            guard bytes > 0, let window else { return }
            let alert = NSAlert()
            alert.icon = NSImage(named: "KXStar")
            alert.messageText = String(format: KXText("确认清理 %@？", "Clean %@?"), KXSize(bytes))
            alert.informativeText = KXText("选中的文件将被移除，部分操作无法撤销。", "Selected files will be removed. Some actions cannot be undone.")
            alert.addButton(withTitle: KXText("取消", "Cancel"))
            let confirm = alert.addButton(withTitle: KXText("确认清理", "Clean"))
            confirm.hasDestructiveAction = true
            alert.beginSheetModal(for: window) { [weak self] result in
                guard let self, result == .alertSecondButtonReturn else { return }
                center.refreshTotalSelectSize()
                self.updateSelection(center.totalSelectSize)
                if bytes == center.totalSelectSize { self.scanner.cleanReviewedSelection() }
            }
        case .cleanProgress:
            break
        default:
            resetScan(sender)
        }
    }
}

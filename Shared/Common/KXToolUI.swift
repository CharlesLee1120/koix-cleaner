// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

// The KoiX look shared by the eight tool windows.
// Coordinates follow AppKit's default (non-flipped, origin bottom-left).

func KXLocalized(_ zh: String, _ en: String, context: String? = nil) -> String {
    KXText(zh, en, context: context) // inline-strings: ignore
}

@discardableResult
@MainActor func KXLabel(_ host: NSView, _ frame: NSRect, _ text: String?, _ size: CGFloat, _ bold: Bool) -> NSTextField {
    let label = NSTextField(labelWithString: text ?? "")
    label.frame = frame
    label.font = .systemFont(ofSize: size, weight: bold ? .semibold : .regular)
    label.textColor = bold ? .labelColor : .secondaryLabelColor
    label.lineBreakMode = .byTruncatingTail
    host.addSubview(label)
    return label
}

/// Tinted SF Symbol drawn into `frame`, aspect-fit.
func KXDrawSymbol(_ name: String?, _ color: NSColor, _ frame: NSRect) {
    guard let name, let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil) else { return }
    let tinted = NSImage(size: symbol.size, flipped: false) { rect in
        symbol.draw(in: rect)
        color.setFill()
        rect.fill(using: .sourceIn)
        return true
    }
    let scale = min(frame.width / symbol.size.width, frame.height / symbol.size.height)
    let size = NSSize(width: symbol.size.width * scale, height: symbol.size.height * scale)
    tinted.draw(in: NSRect(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2,
                           width: size.width, height: size.height),
                from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
}

/// Mint/blue gradient hero banner with the KoiX star artwork.
final class KXBanner: NSView {
    var starX: CGFloat = 0

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    static func gradient(dark: Bool) -> NSGradient {
        NSGradient(colors: [NSColor(hex: dark ? 0x273441 : 0xf2f8ff),
                            NSColor(hex: dark ? 0x20464c : 0xe0f7ff),
                            NSColor(hex: dark ? 0x124638 : 0xc5f8e9)])!
    }

    override func draw(_ dirtyRect: NSRect) {
        let clip = NSBezierPath(roundedRect: bounds, xRadius: 16, yRadius: 16)
        KXBanner.gradient(dark: kxIsDark).draw(in: clip, angle: -12)
        guard starX > 0 else { return }
        clip.addClip()
        let shadow = NSShadow()
        shadow.shadowOffset = NSSize(width: 0, height: -4)
        shadow.shadowBlurRadius = 8
        shadow.shadowColor = NSColor(hex: 0x14595d).withAlphaComponent(0.16)
        shadow.set()
        let h = min(bounds.height * 1.06, 255)
        NSImage(named: "KXStar")?.draw(in: NSRect(x: starX - h * 0.64, y: bounds.midY - h / 2, width: h * 1.28, height: h),
                                      from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}

@MainActor
enum KXToolUI {
    /// Window title "<Tool>  │  KoiX Cleaner" in the transparent titlebar area.
    static func title(_ title: String, in view: NSView) {
        let y = view.bounds.height - 31
        let label = KXLabel(view, NSRect(x: 92, y: y, width: 300, height: 22), title, 15, true)
        label.sizeToFit()
        label.autoresizingMask = .minYMargin
        KXLabel(view, NSRect(x: label.frame.maxX + 12, y: y - 1, width: 152, height: 22), "│  KoiX Cleaner", 13, false)
            .autoresizingMask = .minYMargin
    }

    static func banner(in view: NSView, top: CGFloat, height: CGFloat, starX: CGFloat) {
        let banner = KXBanner(frame: NSRect(x: 20, y: view.bounds.height - top - height,
                                            width: view.bounds.width - 40, height: height))
        banner.starX = starX
        banner.autoresizingMask = [.width, .minYMargin]
        view.addSubview(banner, positioned: .below, relativeTo: nil)
    }

    /// Blue gradient primary button style.
    static func style(_ button: NSButton) {
        button.font = .systemFont(ofSize: 15, weight: .semibold)
        guard let b = button as? KXGradientTitleButton else { return }
        b.radius = button.frame.height > 0 && button.frame.height <= 28 ? 7 : 11
        b.isGradient = true
        b.titleNormalColor = .white
        b.titleHoverColor = .white
        b.titleDownColor = .white
        b.titleDisableColor = .white
        b.normalColorArray = [NSColor(hex: 0x1285fa), NSColor(hex: 0x0772e6)]
        b.hoverColorArray = [NSColor(hex: 0x3297ff), NSColor(hex: 0x0878eb)]
        b.downColorArray = [NSColor(hex: 0x086bca), NSColor(hex: 0x065ec1)]
        b.disableColorArray = [NSColor(hex: 0xa1c8ed), NSColor(hex: 0x94bbe8)]
        b.needsDisplay = true
    }

    /// Creates a KoiX primary (blue gradient) button.
    static func primaryButton(_ title: String, frame: NSRect, target: AnyObject?, action: Selector?) -> KXRectangleButton {
        let button = KXRectangleButton(frame: frame)
        button.title = title
        button.target = target
        button.action = action
        style(button)
        return button
    }

    /// Rounded, hairline-bordered panel.
    static func panel(_ view: NSView) {
        view.wantsLayer = true
        view.layer?.cornerRadius = 13
        view.layer?.masksToBounds = true
        view.layer?.borderWidth = 1
        view.layer?.borderColor = NSColor.gray.withAlphaComponent(0.21).cgColor
    }

    /// Start page shared by the scanning tools: title, hero banner with headline,
    /// description and primary button, then a "scan scope"/"locations" panel.
    /// `scopes` rows are [symbolName, title, detail].
    /// A nil `title` lays the page out for the main window (no title row).
    static func launch(in view: NSView, title: String?, headline: String, description detail: String,
                       button: NSButton, picker: NSView?, scopes: [[String]]) {
        let top = title == nil ? KXToolPage.top : 49
        let w = view.bounds.width, h = view.bounds.height, hero = h - top - 196
        if let title { self.title(title, in: view) }
        banner(in: view, top: top, height: hero, starX: w * 0.75)
        let y = h - top - hero / 2
        KXLabel(view, NSRect(x: 50, y: y + 26, width: w * 0.55, height: 40), headline, 27, true)
        let sub = KXLabel(view, NSRect(x: 51, y: y - 16, width: w * 0.54, height: 40), detail, 14, false)
        sub.maximumNumberOfLines = 2
        sub.lineBreakMode = .byWordWrapping
        button.removeFromSuperview()
        button.translatesAutoresizingMaskIntoConstraints = true
        button.frame = NSRect(x: 52, y: y - 72, width: 165, height: 42)
        style(button)
        view.addSubview(button)
        KXLabel(view, NSRect(x: 22, y: 148, width: w - 50, height: 23),
                picker != nil ? KXText("扫描位置", "Locations") : KXText("扫描范围", "Scan scope"), 15, true)
        let panelView = NSView(frame: NSRect(x: 20, y: 22, width: w - 40, height: 117))
        panel(panelView)
        view.addSubview(panelView)
        if let picker {
            picker.removeFromSuperview()
            picker.translatesAutoresizingMaskIntoConstraints = true
            picker.frame = NSRect(x: 16, y: 18, width: 400, height: 80)
            panelView.addSubview(picker)
            let hint = KXLabel(panelView, NSRect(x: 435, y: 28, width: w - 510, height: 55),
                               KXText("可以添加多个文件夹一起扫描。", "You can scan several folders together."), 13, false)
            hint.maximumNumberOfLines = 3
            hint.lineBreakMode = .byWordWrapping
        } else {
            for (i, row) in scopes.enumerated() where row.count >= 3 {
                let mid = 87 - 58 * CGFloat(i)
                let glyph = NSImageView(frame: NSRect(x: 19, y: mid - 12, width: 24, height: 24))
                glyph.image = NSImage(systemSymbolName: row[0], accessibilityDescription: nil)
                glyph.imageScaling = .scaleProportionallyUpOrDown
                glyph.contentTintColor = .systemBlue
                panelView.addSubview(glyph)
                KXLabel(panelView, NSRect(x: 57, y: mid - 11, width: 157, height: 21), row[1], 14, true)
                KXLabel(panelView, NSRect(x: 216, y: mid - 11, width: w - 284, height: 21), row[2], 13, false)
            }
            let line = NSBox(frame: NSRect(x: 18, y: 56, width: w - 76, height: 5))
            line.boxType = .separator
            panelView.addSubview(line)
        }
    }

    /// Progress / result pages: title plus a banner filling the window, and the
    /// star artwork swapped into any large image view; rectangle buttons get the blue style.
    /// A nil `title` lays the page out for the main window (no title row).
    static func status(in view: NSView, title: String?) {
        let top = title == nil ? KXToolPage.top : KXToolPage.windowTop
        if let title { self.title(title, in: view) }
        banner(in: view, top: top, height: view.bounds.height - top - 22, starX: 0)
        for child in view.subviews {
            if let image = child as? NSImageView, child.frame.width >= 110 {
                image.image = NSImage(named: "KXStar")
                image.imageScaling = .scaleProportionallyUpOrDown
            }
            if let button = child as? KXRectangleButton { style(button) }
        }
    }

    /// Cancel / Confirm sheet with the KoiX star icon.
    static func confirm(in window: NSWindow?, action: String, detail: String, proceed: @escaping @MainActor () -> Void) {
        let alert = NSAlert()
        alert.icon = NSImage(named: "KXStar")
        alert.messageText = action
        alert.informativeText = detail
        alert.addButton(withTitle: KXText("取消", "Cancel"))
        alert.addButton(withTitle: KXText("确认", "Confirm"))
        if let window {
            alert.beginSheetModal(for: window) { result in
                if result == .alertSecondButtonReturn { proceed() }
            }
        } else if alert.runModal() == .alertSecondButtonReturn {
            proceed()
        }
    }
}

/// Row model for KXToolBrowser.
/// `@unchecked Sendable`: rows are edited on the main thread; a work queue only reads them after the user confirms; not compiler-checked.
final class KXToolItem: @unchecked Sendable {
    var model: AnyObject?
    var image: NSImage?
    var name = "", detail = "", value = "", path = ""
    /// Up to four [label, value] pairs shown in the inspector.
    var facts: [[String]] = []
    var on = false
    init() {}
}

private final class KXToolRow: NSTableRowView {
    override func drawSelection(in dirtyRect: NSRect) {
        NSColor.systemBlue.withAlphaComponent(0.12).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 5, dy: 2), xRadius: 9, yRadius: 9).fill()
    }
    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }
}

/// Native master/detail browser shared by app management and login items (940×610).
final class KXToolBrowser: NSView, NSTableViewDelegate, NSTableViewDataSource, NSSearchFieldDelegate {
    let headline: NSTextField
    let caption: NSTextField
    let summary: NSTextField
    let primary: KXRectangleButton
    let refresh: NSButton
    let filter: NSSegmentedControl
    let search: NSSearchField
    var filterChanged: (() -> Void)?
    var selectionChanged: ((KXToolItem?) -> Void)?
    /// When set, rows show an on/off switch instead of a value label.
    var switchChanged: ((KXToolItem) -> Void)?

    private let table = NSTableView(frame: .zero)
    private let inspector = NSView(frame: .zero)
    private var empty: NSTextField!

    var items: [KXToolItem] = [] {
        didSet { itemsChanged(previous: oldValue) }
    }

    var selected: KXToolItem? {
        let row = table.selectedRow
        return row >= 0 && row < items.count ? items[row] : nil
    }

    /// The tool window layout (940 × 610 with a title row), or with a nil `title` the
    /// main window's content area: no title row, Refresh next to the search field.
    init(title: String?, segments: [String], size: NSSize = NSSize(width: 940, height: 610)) {
        let dummy = NSView()
        let w = size.width, h = size.height
        let top: CGFloat = title == nil ? KXToolPage.top : 53
        let base = h - top - 111
        headline = KXLabel(dummy, .zero, nil, 25, true)
        caption = KXLabel(dummy, .zero, nil, 14, false)
        summary = KXLabel(dummy, .zero, nil, 14, true)
        primary = KXRectangleButton(frame: NSRect(x: w - 196, y: 17, width: 176, height: 41))
        refresh = NSButton(title: KXText("刷新", "Refresh"), target: nil, action: nil)
        filter = NSSegmentedControl(labels: segments, trackingMode: .selectOne, target: nil, action: nil)
        search = NSSearchField(frame: NSRect(x: w - 241, y: base - 44, width: 220, height: 29))
        super.init(frame: NSRect(origin: .zero, size: size))
        [headline, caption, summary].forEach { $0.removeFromSuperview() }

        if let title {
            KXToolUI.title(title, in: self)
            refresh.frame = NSRect(x: w - 101, y: h - 39, width: 83, height: 30)
        } else {
            refresh.frame = NSRect(x: search.frame.minX - 91, y: base - 45, width: 83, height: 30)
        }
        refresh.bezelStyle = .rounded
        addSubview(refresh)
        KXToolUI.banner(in: self, top: top, height: 111, starX: w - 161)
        headline.frame = NSRect(x: 45, y: base + 53, width: w - 297, height: 37)
        headline.stringValue = KXText("正在读取…", "Loading…")
        addSubview(headline)
        caption.frame = NSRect(x: 46, y: base + 23, width: w - 283, height: 24)
        addSubview(caption)
        filter.target = self
        filter.action = #selector(filterAction(_:))
        filter.selectedSegment = 0
        filter.frame = NSRect(x: 20, y: base - 46, width: 320, height: 33)
        addSubview(filter)
        search.placeholderString = KXText("搜索", "Search")
        search.delegate = self
        addSubview(search)

        let boxHeight = base - 132
        let box = NSView(frame: NSRect(x: 20, y: 74, width: w - 40, height: boxHeight))
        KXToolUI.panel(box)
        addSubview(box)
        let inspectorWidth: CGFloat = box.frame.width >= 900 ? 344 : 300
        let tableWidth = box.frame.width - inspectorWidth
        table.frame = NSRect(x: 0, y: 0, width: tableWidth, height: boxHeight)
        inspector.frame = NSRect(x: tableWidth, y: 0, width: inspectorWidth, height: boxHeight)
        table.style = .fullWidth
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("item"))
        column.width = tableWidth
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = 58
        table.intercellSpacing = NSSize(width: 0, height: 1)
        table.backgroundColor = .clear
        table.delegate = self
        table.dataSource = self
        table.selectionHighlightStyle = .regular
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: tableWidth, height: boxHeight))
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.documentView = table
        box.addSubview(scroll)
        inspector.wantsLayer = true
        inspector.layer?.backgroundColor = NSColor.gray.withAlphaComponent(0.065).cgColor
        box.addSubview(inspector)
        empty = KXLabel(box, NSRect(x: 26, y: boxHeight / 2 - 17, width: tableWidth - 52, height: 24),
                        KXText("暂无匹配项目", "No matching items"), 14, false)
        empty.isHidden = true
        empty.alignment = .center

        summary.frame = NSRect(x: 24, y: 25, width: w - 250, height: 25)
        addSubview(summary)
        KXToolUI.style(primary)
        primary.isEnabled = false
        addSubview(primary)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    @objc private func filterAction(_ sender: Any?) { filterChanged?() }

    func controlTextDidChange(_ obj: Notification) { filterAction(nil) }

    private func itemsChanged(previous: [KXToolItem]) {
        let previousModel = table.selectedRow >= 0 && table.selectedRow < previous.count ? previous[table.selectedRow].model : nil
        empty.isHidden = !items.isEmpty || !refresh.isEnabled
        var index = 0
        if let previousModel {
            for (i, item) in items.enumerated() where item.model === previousModel { index = i }
        }
        table.reloadData()
        if !items.isEmpty { table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false) }
        updateInspector()
    }

    /// Re-render rows and the inspector without changing the selection.
    func reload() {
        let row = table.selectedRow
        table.reloadData()
        if row >= 0 && row < items.count { table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false) }
        updateInspector()
    }

    func numberOfRows(in tableView: NSTableView) -> Int { items.count }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { KXToolRow() }

    func tableViewSelectionDidChange(_ notification: Notification) { updateInspector() }

    func updateInspector() {
        inspector.subviews.forEach { $0.removeFromSuperview() }
        let item = selected
        selectionChanged?(item)
        guard let item else { return }
        // Laid out from the top; rows tighten when the panel is shorter than the window's 314 pt.
        let w = inspector.bounds.width, h = inspector.bounds.height
        let compact = h < 314
        let iconSize: CGFloat = compact ? 60 : 68
        let iconY = h - (compact ? 84 : 90)
        let icon = NSImageView(frame: NSRect(x: (w - iconSize) / 2, y: iconY, width: iconSize, height: iconSize))
        icon.image = item.image
        icon.imageScaling = .scaleProportionallyUpOrDown
        inspector.addSubview(icon)
        let nameY = iconY - 35
        KXLabel(inspector, NSRect(x: 15, y: nameY, width: w - 30, height: 26), item.name, 17, true).alignment = .center
        let valueX = (w * 0.43).rounded()
        for (i, fact) in item.facts.prefix(4).enumerated() where fact.count >= 2 {
            let y = nameY - 36 - CGFloat(i) * (compact ? 30 : 34)
            KXLabel(inspector, NSRect(x: 21, y: y, width: valueX - 21, height: 22), fact[0], 13, false)
            let value = KXLabel(inspector, NSRect(x: valueX, y: y, width: w - valueX - 22, height: 22), fact[1], 13, true)
            value.alignment = .right
            value.toolTip = value.stringValue
        }
        if !item.path.isEmpty {
            let reveal = NSButton(title: (item.path as NSString).abbreviatingWithTildeInPath, target: self, action: #selector(reveal(_:)))
            reveal.frame = NSRect(x: 16, y: 12, width: w - 32, height: 28)
            reveal.isBordered = false
            reveal.font = .systemFont(ofSize: 12)
            reveal.contentTintColor = .systemBlue
            reveal.cell?.lineBreakMode = .byTruncatingMiddle
            reveal.toolTip = item.path
            inspector.addSubview(reveal)
        }
    }

    @objc private func reveal(_ sender: Any?) {
        guard let path = selected?.path, !path.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let item = items[row]
        let width = tableColumn?.width ?? tableView.bounds.width
        let cell = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 58))
        let icon = NSImageView(frame: NSRect(x: 15, y: 11, width: 36, height: 36))
        icon.image = item.image
        icon.imageScaling = .scaleProportionallyUpOrDown
        cell.addSubview(icon)
        let textWidth = min(351, width - 64 - (switchChanged != nil ? 80 : 124))
        KXLabel(cell, NSRect(x: 64, y: 29, width: textWidth, height: 21), item.name, 14, true)
        KXLabel(cell, NSRect(x: 64, y: 8, width: textWidth, height: 19), item.detail, 12, false)
        if switchChanged != nil {
            let toggle = NSSwitch(frame: NSRect(x: width - 68, y: 16, width: 46, height: 26))
            toggle.state = item.on ? .on : .off
            toggle.target = self
            toggle.action = #selector(toggle(_:))
            toggle.setAccessibilityLabel(item.name)
            cell.addSubview(toggle)
        } else {
            KXLabel(cell, NSRect(x: width - 114, y: 17, width: 92, height: 22), item.value, 13, false).alignment = .right
        }
        return cell
    }

    @objc private func toggle(_ sender: NSControl) {
        let row = table.row(for: sender)
        guard row >= 0, row < items.count else { return }
        let item = items[row]
        item.on.toggle()
        table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        switchChanged?(item)
        updateInspector()
    }
}

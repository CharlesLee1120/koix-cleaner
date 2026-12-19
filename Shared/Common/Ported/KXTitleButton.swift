// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of KXUICommon `KXTitleButton`: swaps the title color on hover / press.
/// Subclasses override `setUp()` (called from every init) and must call `super.setUp()`.
class KXTitleButton: NSButton {
    var defaultTitleColor: NSColor?
    var downTitleColor: NSColor?
    var hoverTitleColor: NSColor?

    /// Original `_hover` / `_down` ivars.
    var hover = false
    var down = false
    private var titleTrackingArea: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setUp()
    }

    convenience init() {
        self.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setUp()
    }

    func setUp() {
        setTitleColor()
    }

    func applyTitleColor() {
        setTitleColor()
    }

    func mouseInView() -> Bool {
        guard let window, !isHidden else { return false }
        var point = NSEvent.mouseLocation
        point = window.convertFromScreen(NSRect(origin: point, size: .zero)).origin
        point = convert(point, from: nil)
        return NSPointInRect(point, visibleRect)
    }

    func setTitleColor() {
        guard isEnabled else { return }
        if down {
            if let c = downTitleColor { setFontColor(c) }
        } else if hover, let c = hoverTitleColor {
            setFontColor(c)
        } else if let c = defaultTitleColor {
            setFontColor(c)
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let titleTrackingArea { removeTrackingArea(titleTrackingArea) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self, userInfo: nil)
        addTrackingArea(area)
        titleTrackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        hover = true
        setTitleColor()
    }

    override func mouseExited(with event: NSEvent) {
        hover = false
        setTitleColor()
    }

    override func mouseDown(with event: NSEvent) {
        down = true
        setTitleColor()
    }

    override func mouseUp(with event: NSEvent) {
        down = false
        if mouseInView() && isEnabled {
            hover = true
            sendAction(action, to: target)
        }
        setTitleColor()
    }
}

/// Port of `KXImageButton`: KXTitleButton that also swaps default / hover / down images.
class KXImageButton: KXTitleButton {
    var defaultImage: NSImage?
    var hoverImage: NSImage?
    var downImage: NSImage?

    override func setUp() {
        super.setUp()
        updateStateImage()
    }

    func applyImageAndColor() {
        applyTitleColor()
        updateStateImage()
    }

    /// Original private `-setImage`.
    func updateStateImage() {
        guard isEnabled else { return }
        if down {
            if let downImage { image = downImage }
        } else if hover, let hoverImage {
            image = hoverImage
        } else if let defaultImage {
            image = defaultImage
        }
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        updateStateImage()
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        updateStateImage()
    }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        updateStateImage()
    }

    override func mouseUp(with event: NSEvent) {
        super.mouseUp(with: event)
        updateStateImage()
    }
}

/// Port of `KXScanButtonCell`: moves the title down like the big "Start scan" button nib.
class KXScanButtonCell: NSButtonCell {
    override func titleRect(forBounds theRect: NSRect) -> NSRect {
        var titleFrame = super.titleRect(forBounds: theRect)
        let titleSize = attributedStringValue.size()
        if #available(macOS 26.2, *) {
            titleFrame.origin.y = theRect.origin.y - (theRect.height - titleSize.height) * 0.15
        } else if #available(macOS 26.0, *) {
            titleFrame.origin.y = (theRect.height - titleSize.height) * 0.18
        } else {
            titleFrame.origin.y = theRect.origin.y - (theRect.height - titleSize.height) * 0.15
        }
        return titleFrame
    }
}

/// Port of `KXScanButton`: the big green "Start scan" / "Done" image button. The title is shown
/// by an internal label (the NSButton title stays empty), colored with the title colors.
class KXScanButton: KXImageButton {
    override class var cellClass: AnyClass? {
        get { KXScanButtonCell.self }
        set {}
    }

    private var customLabel: NSTextField?

    override func setUp() {
        defaultImage = NSImage(named: "start_scan_btn_down_bg")
        hoverImage = NSImage(named: "start_scan_btn_hover_bg")
        downImage = NSImage(named: "start_scan_btn_normal_bg")
        defaultTitleColor = NSColor(hex: 0xFFFFFF)

        setupCustomLabel()
        super.setUp()
        // 隐藏NSButton原有的标题
        super.title = ""
    }

    private func setupCustomLabel() {
        guard customLabel == nil else { return }
        let label = NSTextField()
        label.isEditable = false
        label.isSelectable = false
        label.isBordered = false
        label.backgroundColor = .clear
        label.alignment = .center
        label.isBezeled = false
        label.drawsBackground = false
        label.wantsLayer = true
        label.stringValue = ""
        label.font = .systemFont(ofSize: 13)
        label.textColor = defaultTitleColor ?? .white
        customLabel = label
        syncCellPropertiesToLabel()
        addSubview(label)
        layoutCustomLabel()
    }

    private func syncCellPropertiesToLabel() {
        guard let label = customLabel else { return }
        label.font = super.font ?? .systemFont(ofSize: 13)
        label.alignment = super.alignment
        let attributed = super.attributedTitle
        if attributed.length > 0 {
            label.attributedStringValue = attributed
        } else {
            label.textColor = defaultTitleColor ?? .white
        }
        label.needsDisplay = true
    }

    private func layoutCustomLabel() {
        guard let label = customLabel else { return }
        var titleFrame = bounds
        if cell is KXScanButtonCell {
            // 估计值：文字中心下移到固定位置（沿用原逻辑）
            let titleSize = attributedStringValue.size()
            titleFrame.origin.y = (titleFrame.height - titleSize.height) * 0.18
        }
        label.frame = titleFrame
        label.needsDisplay = true
    }

    override var frame: NSRect {
        didSet { layoutCustomLabel() }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        layoutCustomLabel()
    }

    override var bounds: NSRect {
        didSet { layoutCustomLabel() }
    }

    override var title: String {
        get { customLabel?.stringValue ?? super.title }
        set {
            if let label = customLabel {
                label.stringValue = newValue
                updateCustomLabelColor()
                layoutCustomLabel()
            } else {
                super.title = newValue
            }
        }
    }

    override var font: NSFont? {
        get { super.font }
        set {
            if let label = customLabel, let newValue {
                label.font = newValue
                layoutCustomLabel()
            }
        }
    }

    override var alignment: NSTextAlignment {
        get { super.alignment }
        set { customLabel?.alignment = newValue }
    }

    override var attributedTitle: NSAttributedString {
        get { super.attributedTitle }
        set {
            if let label = customLabel, newValue.length > 0 {
                label.attributedStringValue = newValue
                layoutCustomLabel()
            }
        }
    }

    override func applyTitleColor() {
        guard let label = customLabel else { return }
        label.textColor = isEnabled ? (defaultTitleColor ?? .white) : .gray
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        updateCustomLabelColor()
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        updateCustomLabelColor()
    }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        updateCustomLabelColor()
    }

    override func mouseUp(with event: NSEvent) {
        super.mouseUp(with: event)
        updateCustomLabelColor()
    }

    private func updateCustomLabelColor() {
        guard let label = customLabel else { return }
        let target: NSColor
        if !isEnabled {
            target = .gray
        } else {
            let isMouseDown = NSApp.currentEvent?.type == .leftMouseDown
            if isMouseDown, let c = downTitleColor {
                target = c
            } else if mouseInView(), let c = hoverTitleColor {
                target = c
            } else {
                target = defaultTitleColor ?? .white
            }
        }
        label.textColor = target
    }

    /// Uses the custom label instead of the NSButton title.
    override func setTitleColor() {
        updateCustomLabelColor()
    }

    override var isEnabled: Bool {
        didSet { customLabel?.textColor = isEnabled ? (defaultTitleColor ?? .white) : .gray }
    }

    func syncCellProperties() {
        syncCellPropertiesToLabel()
        layoutCustomLabel()
    }
}

/// Port of `KXBackButton` (round "<" back button with title colors).
class KXBackButton: KXImageButton {
    override func setUp() {
        setButtonType(.momentaryChange)
        isBordered = false
        defaultImage = NSImage(named: "back_btn_normal")
        hoverImage = NSImage(named: "back_btn_hover")
        downImage = NSImage(named: "back_btn_down")
        defaultTitleColor = NSColor(hex: 0x94979B)
        hoverTitleColor = NSColor(hex: 0xAFAFAF)
        downTitleColor = NSColor(hex: 0x7E7E7E)
        super.setUp()
    }
}

/// Port of `KXResultButton` ("View details" style result link button).
class KXResultButton: KXImageButton {
    override func setUp() {
        defaultImage = NSImage(named: "result_btn_normal")
        hoverImage = NSImage(named: "result_btn_hover")
        downImage = NSImage(named: "result_btn_down")
        defaultTitleColor = NSColor(hex: 0x717171)
        hoverTitleColor = NSColor(hex: 0x4CD19B)
        downTitleColor = NSColor(hex: 0x4CD19B)
        super.setUp()
    }
}

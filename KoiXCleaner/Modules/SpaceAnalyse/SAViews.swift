// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import QuartzCore

private let SATable = "SpaceAnalyse"

/// Port of KXImageView: an image view that ignores the mouse.
final class SAImageView: NSImageView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Port of KXTextField: a text field that ignores the mouse.
final class SATextField: NSTextField {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Port of KXSpaceButton: plain button with a light hover background.
final class SASpaceButton: NSButton {
    private var trackingArea: NSTrackingArea?
    private var mouseEnter = false

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        wantsLayer = true
        if !isEnabled {
            layer?.backgroundColor = NSColor.clear.cgColor
            return
        }
        layer?.backgroundColor = mouseEnter ? NSColor(hex: 0xBFBFBF, alpha: 0.2).cgColor : NSColor.clear.cgColor
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if trackingArea == nil {
            trackingArea = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeAlways, .mouseEnteredAndExited],
                                          owner: self, userInfo: nil)
        }
        if let trackingArea, !trackingAreas.contains(trackingArea) { addTrackingArea(trackingArea) }
    }

    override func mouseEntered(with event: NSEvent) {
        mouseEnter = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        mouseEnter = false
        needsDisplay = true
    }
}

/// Port of KXSpacePathView: draws the item name (path components without "/").
final class SASpacePathView: NSView {
    var rightAlignment = true
    private var pathArray: [NSMutableAttributedString] = []
    private var curMousePoint = NSPoint.zero
    private var xOffset: CGFloat = 0
    private var strWidth: CGFloat = 0
    private var trackingArea: NSTrackingArea?

    private var attrs: [NSAttributedString.Key: Any] {
        [.font: NSFont.systemFont(ofSize: 12),
         .foregroundColor: SAThemeManager.cureentTheme() ? NSColor(hex: 0xFFFFFF) : NSColor(hex: 0x515151)]
    }

    var path: String? {
        didSet {
            strWidth = 0
            xOffset = 0
            pathArray.removeAll()
            for component in (path ?? "").components(separatedBy: "/") where !component.isEmpty && component != "/" {
                let attrStr = NSMutableAttributedString(string: component, attributes: attrs)
                pathArray.append(attrStr)
                strWidth += attrStr.size().width
            }
            needsDisplay = true
        }
    }

    private func refreshXoffsetValue() {
        guard bounds.width > 1 else { return }
        xOffset = min(curMousePoint.x - (curMousePoint.x / (bounds.width - 1)) * strWidth, 0)
        xOffset = CGFloat(Int(xOffset))
        if rightAlignment { xOffset += max(0, bounds.width - strWidth) }
    }

    override var isHidden: Bool {
        didSet { if !isHidden { refreshXoffsetValue() } }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let first = pathArray.first else { return }
        if bounds.width > strWidth && rightAlignment {
            xOffset = max(0, bounds.width - strWidth)
        }
        var point = NSPoint(x: xOffset, y: (bounds.height - first.size().height) / 2)
        let current = attrs
        for attrStr in pathArray {
            attrStr.setAttributes(current, range: NSRange(location: 0, length: attrStr.length))
            attrStr.draw(at: point)
            point.x += attrStr.size().width
        }
    }

    private func refreshStrDisplay() {
        refreshXoffsetValue()
        let current = attrs
        for attrStr in pathArray {
            attrStr.setAttributes(current, range: NSRange(location: 0, length: attrStr.length))
        }
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if trackingArea == nil {
            trackingArea = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .mouseMoved, .activeAlways, .mouseEnteredAndExited],
                                          owner: self, userInfo: nil)
        }
        if let trackingArea, !trackingAreas.contains(trackingArea) { addTrackingArea(trackingArea) }
    }

    override func mouseMoved(with event: NSEvent) {
        curMousePoint = convert(event.locationInWindow, from: nil)
        refreshStrDisplay()
    }

    override func mouseEntered(with event: NSEvent) {
        curMousePoint = convert(event.locationInWindow, from: nil)
        refreshStrDisplay()
    }

    override func mouseExited(with event: NSEvent) {
        xOffset = 0
        needsDisplay = true
    }
}

/// Port of KXSpaceTableRowView (+ KXSpaceTableRowView.xib), 52 points high.
final class SASpaceTableRowView: NSTableRowView {
    static let identifier = NSUserInterfaceItemIdentifier("KXSpaceTableRowIdentifier")

    var fullPath = ""
    private let iconImage = SAImageView(frame: NSRect(x: 8, y: 11, width: 30, height: 30))
    private let spaceNameLabel = SASpacePathView(frame: NSRect(x: 46, y: 27, width: 106, height: 17))
    private let spaceSizeLabel = SATextField(frame: NSRect(x: 154, y: 21, width: 64, height: 14))
    private let spaceSubCountLabel = SATextField(frame: NSRect(x: 44, y: 8, width: 110, height: 17))
    private let nextButton = NSButton(frame: NSRect(x: 220, y: 18, width: 16, height: 16))
    private var sizeNum: Int64 = 0
    private var trackingArea: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: NSRect(x: 0, y: 0, width: max(frameRect.width, 244), height: 52))
        identifier = SASpaceTableRowView.identifier

        iconImage.imageScaling = .scaleProportionallyDown
        iconImage.image = NSImage(named: NSImage.computerName)
        addSubview(iconImage)
        addSubview(spaceNameLabel)

        for label in [spaceSizeLabel, spaceSubCountLabel] {
            label.isBordered = false
            label.isEditable = false
            label.isSelectable = false
            label.drawsBackground = false
            addSubview(label)
        }
        spaceSizeLabel.alignment = .right
        spaceSizeLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        spaceSizeLabel.textColor = .labelColor
        spaceSizeLabel.lineBreakMode = .byClipping
        spaceSubCountLabel.alignment = .left
        spaceSubCountLabel.font = .systemFont(ofSize: 12)
        spaceSubCountLabel.textColor = NSColor(srgbRed: 0.596, green: 0.604, blue: 0.620, alpha: 1)
        spaceSubCountLabel.lineBreakMode = .byCharWrapping
        spaceSubCountLabel.cell?.truncatesLastVisibleLine = true

        nextButton.image = NSImage(named: "icon-跳转")
        nextButton.imagePosition = .imageOnly
        nextButton.imageScaling = .scaleProportionallyUpOrDown
        nextButton.isBordered = false
        nextButton.bezelStyle = .shadowlessSquare
        nextButton.setButtonType(.momentaryPushIn)
        addSubview(nextButton)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Same layout as the xib constraints.
    override func layout() {
        super.layout()
        let w = bounds.width, h = bounds.height
        iconImage.frame = NSRect(x: 8, y: (h - 30) / 2, width: 30, height: 30)
        nextButton.frame = NSRect(x: w - 24, y: (h - 16) / 2, width: 16, height: 16)
        // Alignment rects: size 60×14 right of the name (+4), button 4 to its right.
        spaceSizeLabel.frame = NSRect(x: w - 24 - 4 - 60 - 2, y: (h - 14) / 2 + 2, width: 64, height: 14)
        let nameWidth = max(w - 46 - 4 - 60 - 4 - 16 - 8, 0)
        spaceNameLabel.frame = NSRect(x: 46, y: h - 8 - 17, width: nameWidth, height: 17)
        spaceSubCountLabel.frame = NSRect(x: 44, y: 8, width: nameWidth + 4, height: 17)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        changeSizeColor(sizeNum)
    }

    override func drawSelection(in dirtyRect: NSRect) {
        guard selectionHighlightStyle != .none else { return }
        if SAThemeManager.cureentTheme() {
            NSColor(srgbRed: 33 / 255, green: 32 / 255, blue: 41 / 255, alpha: 1).set()
        } else {
            NSColor(srgbRed: 222 / 255, green: 228 / 255, blue: 235 / 255, alpha: 0.4).set()
        }
        let selectionPath = NSBezierPath(roundedRect: dirtyRect, xRadius: 1, yRadius: 1)
        selectionPath.fill()
        selectionPath.stroke()
    }

    // MARK: NSResponder

    override func rightMouseDown(with event: NSEvent) {
        guard isSelected else { return }
        let menu = NSMenu()
        let item = NSMenuItem(title: KXL("Reveal in Finder", SATable), action: #selector(onGoToFinder), keyEquivalent: "")
        item.target = self
        menu.addItem(item)
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    @objc private func onGoToFinder() {
        SARevealInFinder(fullPath)
    }

    private var normalBackground: NSColor {
        SAThemeManager.cureentTheme() ? NSColor(srgbRed: 38 / 255, green: 39 / 255, blue: 50 / 255, alpha: 1) : .white
    }

    private var hoverBackground: NSColor {
        SAThemeManager.cureentTheme() ? NSColor(srgbRed: 33 / 255, green: 32 / 255, blue: 41 / 255, alpha: 0.6)
            : NSColor(srgbRed: 222 / 255, green: 228 / 255, blue: 235 / 255, alpha: 0.3)
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        guard let superview, let content = window?.contentView else { return }
        let point = content.convert(event.locationInWindow, to: superview)
        wantsLayer = true
        backgroundColor = NSPointInRect(point, frame) ? hoverBackground : normalBackground
    }

    override func mouseEntered(with event: NSEvent) {
        backgroundColor = hoverBackground
    }

    override func mouseExited(with event: NSEvent) {
        backgroundColor = normalBackground
    }

    override func scrollWheel(with event: NSEvent) {
        super.scrollWheel(with: event)
        backgroundColor = normalBackground
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if trackingArea == nil {
            trackingArea = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeAlways, .mouseEnteredAndExited],
                                          owner: self, userInfo: nil)
        }
        if let trackingArea, !trackingAreas.contains(trackingArea) { addTrackingArea(trackingArea) }
    }

    // MARK: public

    func initUI() {
        iconImage.image = nil
        iconImage.alphaValue = 1
        spaceSizeLabel.attributedStringValue = NSAttributedString()
        spaceSubCountLabel.attributedStringValue = NSAttributedString()
        backgroundColor = normalBackground
    }

    func setCountStr(_ num: Int) {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        spaceSubCountLabel.attributedStringValue = NSAttributedString(
            string: String(format: KXL("%lu items", SATable), num),
            attributes: [.paragraphStyle: style, .font: NSFont.systemFont(ofSize: 12)])
    }

    func setType(_ type: String?) {
        if let type { spaceSubCountLabel.stringValue = type }
    }

    func countStrIsHidden(_ result: Bool) { spaceSubCountLabel.isHidden = result }

    func nextButtonIsHidden(_ result: Bool) { nextButton.isHidden = result }

    func setIcon(_ image: NSImage?, isHidden: Bool) {
        iconImage.image = image
        if isHidden { iconImage.alphaValue = 0.5 }
    }

    func setNameStr(_ text: String) {
        spaceNameLabel.rightAlignment = false
        spaceNameLabel.path = text
    }

    func setSizeStr(_ text: Int64) {
        sizeNum = text
        changeSizeColor(text)
    }

    private func changeSizeColor(_ text: Int64) {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        style.alignment = .right
        spaceSizeLabel.attributedStringValue = NSAttributedString(
            string: SAChangeSizeStr(text),
            attributes: [.paragraphStyle: style, .font: NSFont.systemFont(ofSize: 12),
                         .foregroundColor: NSColor(hex: 0x989A9E)])
    }
}

// MARK: - KXSpaceView (one treemap tile)

@MainActor

protocol SASpaceViewDelegate: AnyObject {
    func spaceViewMouseDown(_ view: SASpaceView)
}

@MainActor

protocol SASpaceViewMoveDelegate: AnyObject {
    func spaceViewMouse(_ item: SAItem?)
    func spaceViewInfoClose(_ result: Bool)
    func spaceViewInfoPoint(_ point: NSPoint)
}

final class SASpaceView: NSButton {
    weak var delegate: SASpaceViewDelegate?
    weak var moveDelegate: SASpaceViewMoveDelegate?

    private let iconImageView = SAImageView()
    private let nameLabel = NSTextField()
    private let sizeLabel = NSTextField()
    private let frameRect: NSRect
    private var beSelected = false
    private var nameCenterY: NSLayoutConstraint!

    var item: SAItem? {
        didSet {
            guard let item else { return }
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byTruncatingTail
            style.alignment = .center
            let dict: [NSAttributedString.Key: Any] = [.paragraphStyle: style, .font: NSFont.systemFont(ofSize: 12)]
            nameLabel.attributedStringValue = NSAttributedString(string: item.fileName, attributes: dict)
            sizeLabel.attributedStringValue = NSAttributedString(string: SAChangeSizeStr(item.sizeInBytes), attributes: dict)
            iconImageView.image = NSWorkspace.shared.icon(forFile: item.fullPath)
            applyTextColors()
        }
    }

    override init(frame frameRect: NSRect) {
        self.frameRect = frameRect
        super.init(frame: frameRect)
        setupUI(frameRect)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func setupUI(_ frameRect: NSRect) {
        showsBorderOnlyWhileMouseInside = true
        isBordered = false
        wantsLayer = true
        layer?.borderColor = NSColor.green.cgColor
        layer?.backgroundColor = NSColor.clear.cgColor
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        title = ""

        for label in [nameLabel, sizeLabel] {
            label.isBordered = false
            label.isEditable = false
            label.alignment = .center
            label.backgroundColor = .clear
            label.drawsBackground = false
            label.font = .systemFont(ofSize: 12)
            label.translatesAutoresizingMaskIntoConstraints = false
            addSubview(label)
        }
        iconImageView.image = NSWorkspace.shared.icon(forFile: "/Users")
        iconImageView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(iconImageView)
        applyTextColors()

        nameCenterY = nameLabel.centerYAnchor.constraint(equalTo: centerYAnchor, constant: 6.5)
        NSLayoutConstraint.activate([
            nameLabel.heightAnchor.constraint(equalToConstant: 17),
            nameLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 5),
            nameLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -5),
            nameCenterY,
            iconImageView.widthAnchor.constraint(equalToConstant: 30),
            iconImageView.heightAnchor.constraint(equalToConstant: 30),
            iconImageView.bottomAnchor.constraint(equalTo: nameLabel.topAnchor, constant: -2),
            iconImageView.centerXAnchor.constraint(equalTo: centerXAnchor),
            sizeLabel.heightAnchor.constraint(equalToConstant: 17),
            sizeLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 5),
            sizeLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -5),
            sizeLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 2),
        ])

        if frameRect.width < 35 {
            sizeLabel.isHidden = true
            nameLabel.isHidden = true
            iconImageView.isHidden = true
        }
        if frameRect.height < 20 {
            sizeLabel.isHidden = true
            nameLabel.isHidden = true
            iconImageView.isHidden = true
        } else if frameRect.height < 90 {
            iconImageView.isHidden = true
            sizeLabel.isHidden = true
            nameCenterY.constant = 0
        }
    }

    private func applyTextColors() {
        if SAThemeManager.cureentTheme() {
            nameLabel.textColor = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
            sizeLabel.textColor = NSColor(srgbRed: 152 / 255, green: 154 / 255, blue: 158 / 255, alpha: 1)
        } else {
            nameLabel.textColor = NSColor(srgbRed: 81 / 255, green: 81 / 255, blue: 81 / 255, alpha: 1)
            sizeLabel.textColor = NSColor(srgbRed: 105 / 255, green: 105 / 255, blue: 105 / 255, alpha: 1)
        }
    }

    // MARK: mouse

    @objc private func onGoToFinder() {
        SARevealInFinder(item?.fullPath)
    }

    override func rightMouseDown(with event: NSEvent) {
        moveDelegate?.spaceViewInfoClose(true)
        let menu = NSMenu()
        let menuItem = NSMenuItem(title: KXL("Reveal in Finder", SATable), action: #selector(onGoToFinder), keyEquivalent: "")
        menuItem.target = self
        menu.addItem(menuItem)
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        guard let superview, let content = superview.window?.contentView else { return }
        let point = content.convert(event.locationInWindow, to: superview)
        if point.x > frameRect.minX + 2 && point.x < frameRect.maxX - 2 && point.y > frameRect.minY + 2 && point.y < frameRect.maxY - 2 {
            moveDelegate?.spaceViewInfoPoint(point)
            moveDelegate?.spaceViewMouse(item)
            beSelected = true
            needsDisplay = true
        } else {
            layer?.borderColor = NSColor.clear.cgColor
            beSelected = false
            needsDisplay = true
        }
    }

    override func mouseEntered(with event: NSEvent) {}

    override func mouseExited(with event: NSEvent) {
        layer?.borderColor = NSColor.clear.cgColor
        beSelected = false
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        guard item?.isDirectory == true else { return }
        delegate?.spaceViewMouseDown(self)
    }

    override func updateTrackingAreas() {
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways],
                                       owner: self, userInfo: nil))
    }

    // MARK: drawing

    override func draw(_ dirtyRect: NSRect) {
        let dark = SAThemeManager.cureentTheme()
        let startingColor: NSColor
        let endingColor: NSColor
        if dark {
            if beSelected {
                endingColor = NSColor(srgbRed: 36 / 255, green: 38 / 255, blue: 48 / 255, alpha: 1)
                startingColor = endingColor
            } else {
                endingColor = NSColor(hex: 0x292A36)
                startingColor = NSColor(hex: 0x244552)
            }
        } else {
            if beSelected {
                endingColor = .white
                startingColor = .white
            } else {
                endingColor = NSColor(hex: 0xE0F7F4)
                startingColor = NSColor(hex: 0xFFFFFF)
            }
        }

        wantsLayer = true
        layer?.borderWidth = 3
        layer?.cornerRadius = 4
        let shadow = NSShadow()
        shadow.shadowOffset = NSSize(width: 0, height: 3)
        shadow.shadowBlurRadius = 3
        if !beSelected {
            layer?.borderColor = NSColor.clear.cgColor
            shadow.shadowColor = dark ? NSColor(hex: 0x21222D, alpha: 0.15) : NSColor(hex: 0x676766, alpha: 0.25)
        } else {
            layer?.borderColor = NSColor(hex: 0x0C83F5).cgColor
            shadow.shadowColor = NSColor(hex: 0x1275CF, alpha: 0.25)
        }
        self.shadow = shadow
        applyTextColors()
        NSGradient(starting: startingColor, ending: endingColor)?.draw(in: bounds, angle: 135)
    }
}

// MARK: - KXBigSpaceView (treemap container, shows the info bubble)

final class SABigSpaceView: NSView, SASpaceViewMoveDelegate {
    private weak var item: SAItem?
    private var popoverVC: SASpaceBubbleViewController?
    private var _popover: NSPopover?

    override var isFlipped: Bool { true }

    private var popover: NSPopover {
        if let _popover { return _popover }
        let vc = SASpaceBubbleViewController()
        popoverVC = vc
        let pop = NSPopover()
        pop.animates = false
        pop.contentViewController = vc
        _popover = pop
        return pop
    }

    override func updateTrackingAreas() {
        for area in trackingAreas { removeTrackingArea(area) }
        let rect = NSRect(x: frame.minX + 5, y: frame.minY + 10, width: frame.width - 24, height: frame.height - 15)
        addTrackingArea(NSTrackingArea(rect: rect, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways],
                                       owner: self, userInfo: nil))
    }

    override func mouseMoved(with event: NSEvent) {}

    override func mouseEntered(with event: NSEvent) {}

    override func mouseExited(with event: NSEvent) {
        _popover?.close()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil { _popover?.close() }
    }

    func spaceViewMouse(_ item: SAItem?) {
        if self.item === item { return }
        self.item = item
        popoverVC?.setUpData(item)
    }

    func spaceViewInfoClose(_ result: Bool) {
        _popover?.close()
    }

    func spaceViewInfoPoint(_ point: NSPoint) {
        guard window != nil else { return }
        popover.show(relativeTo: NSRect(x: point.x, y: point.y + 10, width: 15, height: 15), of: self, preferredEdge: .maxX)
    }
}

// MARK: - KXPopoverRootView / KXPopoverBackgroundView

private final class SAPopoverBackgroundView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.set()
        bounds.fill()
    }
}

private final class SAPopoverRootView: NSView {
    override func viewDidMoveToWindow() {
        if let frameView = window?.contentView?.superview,
           !frameView.subviews.contains(where: { $0 is SAPopoverBackgroundView }) {
            let background = SAPopoverBackgroundView(frame: frameView.bounds)
            background.autoresizingMask = [.width, .height]
            frameView.addSubview(background, positioned: .below, relativeTo: nil)
        }
        super.viewDidMoveToWindow()
    }
}

// MARK: - KXSpaceBubbleViewController

final class SASpaceBubbleViewController: NSViewController {
    private let iconImage = NSImageView()
    private let nameLabel = SAScrollingTextField(frame: .zero)
    private let sizeLabel = NSTextField()
    private let subLabel = NSTextField()
    private let box = NSBox()
    private weak var item: SAItem?

    override func loadView() {
        view = SAPopoverRootView(frame: NSRect(x: 0, y: 0, width: 190, height: 48))
        setupViews()
    }

    private func setupViews() {
        iconImage.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(iconImage)

        nameLabel.font = .systemFont(ofSize: 14)
        nameLabel.isBordered = false
        nameLabel.isEditable = false
        nameLabel.alignment = .left
        nameLabel.textColor = .white
        nameLabel.backgroundColor = .black
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(nameLabel)
        nameLabel.scrollingOffset = 10

        for label in [sizeLabel, subLabel] {
            label.alignment = .left
            label.font = .systemFont(ofSize: 12)
            label.isBordered = false
            label.isEditable = false
            label.backgroundColor = .black
            label.translatesAutoresizingMaskIntoConstraints = false
        }
        sizeLabel.textColor = .white
        subLabel.textColor = NSColor(hex: 0xC0C0C0)
        view.addSubview(sizeLabel)

        box.boxType = .custom
        box.borderWidth = 0
        box.wantsLayer = true
        box.layer?.backgroundColor = NSColor(hex: 0xC0C0C0).cgColor
        box.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(box)
        view.addSubview(subLabel)

        NSLayoutConstraint.activate([
            iconImage.widthAnchor.constraint(equalToConstant: 30),
            iconImage.heightAnchor.constraint(equalToConstant: 30),
            iconImage.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 15),
            iconImage.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            nameLabel.heightAnchor.constraint(equalToConstant: 16),
            nameLabel.topAnchor.constraint(equalTo: view.topAnchor, constant: 8),
            nameLabel.leadingAnchor.constraint(equalTo: iconImage.trailingAnchor, constant: 8),
            sizeLabel.heightAnchor.constraint(equalToConstant: 14),
            sizeLabel.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -8),
            sizeLabel.leadingAnchor.constraint(equalTo: iconImage.trailingAnchor, constant: 8),
            box.heightAnchor.constraint(equalToConstant: 12),
            box.widthAnchor.constraint(equalToConstant: 1),
            box.leadingAnchor.constraint(equalTo: sizeLabel.trailingAnchor, constant: 3),
            box.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -8),
            subLabel.heightAnchor.constraint(equalToConstant: 14),
            subLabel.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -8),
            subLabel.leadingAnchor.constraint(equalTo: box.trailingAnchor, constant: 3),
        ])
    }

    func setUpData(_ item: SAItem?) {
        guard let item else { return }
        _ = view
        self.item = item
        if item.isDirectory {
            // The original never showed these again after a file; one bubble now serves the whole map.
            box.isHidden = false
            subLabel.isHidden = false
            let childNum = item.childItems.count
            if childNum > 9999 {
                subLabel.stringValue = KXL("more items", SATable)
            } else {
                subLabel.stringValue = String(format: KXL("%lu items", SATable), childNum)
            }
        } else {
            box.isHidden = true
            subLabel.isHidden = true
        }
        iconImage.image = NSWorkspace.shared.icon(forFile: item.fullPath)
        nameLabel.stringValue = item.fileName
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingMiddle
        style.alignment = .left
        sizeLabel.attributedStringValue = NSAttributedString(string: SAChangeSizeStr(item.sizeInBytes),
                                                             attributes: [.paragraphStyle: style, .font: NSFont.systemFont(ofSize: 12)])
    }
}

// MARK: - MPScrollingTextField (Denis Stas, 2014)

final class SAScrollingTextField: NSTextField, CAAnimationDelegate {
    /// Points per second. Defaults to 20.
    var scrollingRate: CGFloat = 20 { didSet { updateLayerFrames() } }
    /// Gap between the two scrolling copies. Defaults to 100.
    var scrollingOffset: CGFloat = 100 { didSet { updateLayerFrames() } }

    private let rootLayer = CALayer()
    private let firstLayer = CATextLayer()
    private let secondLayer = CATextLayer()
    private let maskLayer = CAGradientLayer()
    private var stringWidth: CGFloat = 0
    private var scrolling = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        commonInit()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func commonInit() {
        wantsLayer = true
        rootLayer.frame = bounds
        maskLayer.frame = bounds
        maskLayer.colors = [NSColor.clear.cgColor, NSColor.white.cgColor, NSColor.white.cgColor, NSColor.clear.cgColor]
        maskLayer.locations = [0, 0.05, 0.95, 1]
        maskLayer.startPoint = CGPoint(x: 0, y: 1)
        maskLayer.endPoint = CGPoint(x: 1, y: 1)
        rootLayer.mask = maskLayer
        for textLayer in [firstLayer, secondLayer] {
            textLayer.string = stringValue
            textLayer.fontSize = font?.pointSize ?? NSFont.systemFontSize
            textLayer.font = font
            textLayer.frame = bounds
            textLayer.alignmentMode = .left
            textLayer.foregroundColor = textColor?.cgColor
            rootLayer.addSublayer(textLayer)
        }
        secondLayer.isHidden = true
        layer = rootLayer
        updateLayerFrames()
    }

    override func draw(_ dirtyRect: NSRect) {}

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if !scrolling {
            firstLayer.frame = bounds
            secondLayer.frame = bounds
        }
        maskLayer.frame = bounds
    }

    override var textColor: NSColor? {
        didSet {
            firstLayer.foregroundColor = textColor?.cgColor
            secondLayer.foregroundColor = textColor?.cgColor
        }
    }

    override var stringValue: String {
        get { super.stringValue }
        set {
            let old = super.stringValue
            super.stringValue = newValue
            if old == newValue { return }
            firstLayer.string = newValue
            secondLayer.string = newValue
            updateLayerFrames()
        }
    }

    private func updateLayerFrames() {
        stringWidth = attributedStringValue.size().width
        if stringWidth > bounds.width {
            maskLayer.locations = [0, 0, 0.95, 1]
            secondLayer.isHidden = false
            firstLayer.removeAllAnimations()
            secondLayer.removeAllAnimations()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            var firstBounds = bounds
            var secondBounds = bounds
            firstBounds.size.width = stringWidth
            secondBounds.origin.x = stringWidth + scrollingOffset
            secondBounds.size.width = stringWidth
            firstLayer.frame = firstBounds
            secondLayer.frame = secondBounds
            CATransaction.commit()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                guard let self else { return }
                let width = NSAttributedString(string: "/" + self.stringValue,
                                               attributes: [.font: NSFont.systemFont(ofSize: 12)]).size().width
                if width > 137 { self.scrollTextField() }
            }
        } else {
            maskLayer.locations = [0, 0, 1, 1]
            firstLayer.removeAllAnimations()
            secondLayer.removeAllAnimations()
            firstLayer.frame = bounds
            secondLayer.frame = bounds
            secondLayer.isHidden = true
        }
    }

    private func scrollTextField() {
        maskLayer.locations = [0, 0.05, 0.95, 1]
        scrolling = true
        let duration = CFTimeInterval((stringWidth + scrollingOffset) / scrollingRate)

        let first = CABasicAnimation(keyPath: "position")
        first.fromValue = NSValue(point: firstLayer.position)
        first.toValue = NSValue(point: NSPoint(x: firstLayer.position.x - stringWidth - scrollingOffset, y: firstLayer.position.y))
        first.timingFunction = CAMediaTimingFunction(name: .linear)
        first.duration = duration
        firstLayer.add(first, forKey: "frameAnimation")

        let second = CABasicAnimation(keyPath: "position")
        second.delegate = self
        second.setValue(secondLayer, forKey: "targetLayer")
        second.fromValue = NSValue(point: secondLayer.position)
        second.toValue = NSValue(point: NSPoint(x: secondLayer.position.x - stringWidth - scrollingOffset, y: secondLayer.position.y))
        second.timingFunction = CAMediaTimingFunction(name: .linear)
        second.duration = duration
        secondLayer.add(second, forKey: "frameAnimation")
    }

    // Core Animation calls its delegate on the main thread.
    nonisolated func animationDidStop(_ anim: CAAnimation, finished flag: Bool) {
        guard flag, let target = anim.value(forKey: "targetLayer") as AnyObject? else { return }
        let targetID = ObjectIdentifier(target)
        MainActor.assumeIsolated {
            guard targetID == ObjectIdentifier(secondLayer) else { return }
            scrolling = false
            maskLayer.locations = [0, 0, 0.95, 1]
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                self?.updateLayerFrames()
            }
        }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        let scale = window?.backingScaleFactor ?? 0
        if scale > 0 {
            for sublayer in rootLayer.sublayers ?? [] { sublayer.contentsScale = scale }
        }
    }
}

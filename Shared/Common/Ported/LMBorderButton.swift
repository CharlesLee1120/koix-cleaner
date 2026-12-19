// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of QMUICommon `LMBorderButton`: the gray-bordered secondary ("Cancel") button.
/// The border is drawn with the backing layer; the title is drawn centered.
class LMBorderButton: NSButton {
    var titleNormalColor: NSColor?
    var titleHoverColor: NSColor?
    var titleDownColor: NSColor?
    var titleDisableColor: NSColor?
    var borderNormalColor: NSColor?
    var borderHoverColor: NSColor?
    var borderDownColor: NSColor?
    var borderDisableColor: NSColor?
    var radius: CGFloat = 0
    var borderWidth: CGFloat = 0
    var fontSize: CGFloat = 0
    var isFontLight = false

    private var trackingArea: NSTrackingArea?
    private var mouseEnter = false
    private var mouseDown = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setDefault()
    }

    convenience init() {
        self.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setDefault()
    }

    func setDefault() {
        focusRingType = .none
        bezelStyle = .texturedSquare
        setButtonType(.momentaryPushIn)
        isBordered = false
        wantsLayer = true

        radius = 2
        borderWidth = 1
        fontSize = 12
        isFontLight = true

        titleNormalColor = NSColor(hex: 0x94979B)
        titleHoverColor = NSColor(hex: 0xAFAFAF)
        titleDownColor = NSColor(hex: 0x7E7E7E)
        titleDisableColor = NSColor(hex: 0x94979B)

        let border = LMAppThemeHelper.getSmallBtnBorderColor()
        borderNormalColor = border
        borderHoverColor = border
        borderDownColor = border
        borderDisableColor = border
    }

    override func draw(_ dirtyRect: NSRect) {
        var strokeColor = borderNormalColor
        var textColor = titleNormalColor ?? .black
        if isEnabled {
            if mouseDown {
                if let c = borderDownColor { strokeColor = c }
                if let c = titleDownColor { textColor = c }
            } else if mouseEnter {
                if let c = borderHoverColor { strokeColor = c }
                if let c = titleHoverColor { textColor = c }
            }
        } else {
            if let c = borderDisableColor { strokeColor = c }
            if let c = titleDisableColor { textColor = c }
        }

        if let layer {
            layer.borderColor = strokeColor?.cgColor
            layer.borderWidth = borderWidth
            layer.cornerRadius = radius
            layer.masksToBounds = true
        }

        let wanted = isFontLight ? NSFontHelper.getLightSystemFont(fontSize) : NSFontHelper.getRegularSystemFont(fontSize)
        if font != wanted { font = wanted }
        let attrs: [NSAttributedString.Key: Any] = [.font: wanted, .foregroundColor: textColor]
        let str = title as NSString
        let tr = str.boundingRect(with: bounds.size, options: .usesLineFragmentOrigin, attributes: attrs)
        str.draw(at: NSPoint(x: (bounds.width - tr.width) / 2, y: (bounds.height - tr.height) / 2), withAttributes: attrs)
    }

    override var isEnabled: Bool {
        didSet { needsDisplay = true }
    }

    var isMouseEnter: Bool {
        mouseEnter && NSEvent.mouseInView(self)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if trackingArea == nil {
            trackingArea = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeAlways, .mouseEnteredAndExited], owner: self, userInfo: nil)
        }
        if let trackingArea, !trackingAreas.contains(trackingArea) {
            addTrackingArea(trackingArea)
        }
    }

    private func setHover(_ hover: Bool) {
        guard isEnabled else { return }
        mouseEnter = hover
        needsDisplay = true
    }

    override func mouseEntered(with event: NSEvent) { setHover(true) }
    override func mouseExited(with event: NSEvent) { setHover(false) }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        mouseDown = true
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard isEnabled else { return }
        mouseDown = false
        needsDisplay = true
        if NSEvent.mouseInView(self) {
            sendAction(action, to: target)
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        setHover(window != nil && NSEvent.mouseInView(self))
    }

    override func viewDidUnhide() {
        super.viewDidUnhide()
        setHover(NSEvent.mouseInView(self))
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

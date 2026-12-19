// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of KXUICommon `KXHoverButtonState` (values stored in `KXHoverButton.state`'s raw value).
enum KXHoverButtonState: Int {
    case mixed = -1   // NSMixedState
    case off = 0      // NSOffState
    case on = 1       // NSOnState
    case mouseOver = 2
    case mouseDown = 3
}

/// Port of `KXHoverButton`: image button with per-state images (off / on / mouseOver / mouseDown),
/// optional hand cursor and an optional 2pt-rounded "border" style.
class KXHoverButton: NSButton {
    var handCursor = false
    var borderType = false
    var pressState = true
    var borderButtonColor: NSColor?
    var mouseEnterColor: NSColor?
    var mouseExitColor: NSColor? {
        didSet {
            applyState(KXHoverButtonState.off.rawValue)
            if let mouseExitColor { recolorTitle(mouseExitColor) }
        }
    }

    private var buttonState = 0
    private var imageInfo: [Int: NSImage] = [:]
    private var isMouseDown = false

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
        buttonState = super.state.rawValue
        if let image = super.image { imageInfo[NSControl.StateValue.off.rawValue] = image }
        if let alt = super.alternateImage { imageInfo[NSControl.StateValue.on.rawValue] = alt }
        pressState = true
        borderType = false
    }

    private func recolorTitle(_ color: NSColor) {
        let attributed = NSMutableAttributedString(attributedString: attributedTitle)
        attributed.addAttribute(.foregroundColor, value: color, range: NSRange(location: 0, length: attributed.length))
        attributedTitle = attributed
    }

    override func draw(_ dirtyRect: NSRect) {
        if borderType, let borderButtonColor {
            NSGraphicsContext.saveGraphicsState()
            let path = NSBezierPath(roundedRect: bounds, xRadius: 2, yRadius: 2)
            path.addClip()
            (isMouseDown ? (borderButtonColor.shadow(withLevel: 0.5) ?? borderButtonColor) : borderButtonColor).set()
            path.stroke()
            if buttonState == KXHoverButtonState.mouseOver.rawValue { path.fill() }
            NSGraphicsContext.restoreGraphicsState()
        }
        if layer != nil { NSGraphicsContext.current?.cgContext.setShouldSmoothFonts(true) }
        super.draw(dirtyRect)
    }

    // MARK: images per state

    override var image: NSImage? {
        get { super.image }
        set {
            setImage(newValue, state: .off)
            super.image = newValue
        }
    }

    override var alternateImage: NSImage? {
        get { super.alternateImage }
        set {
            setImage(newValue, state: .on)
            super.alternateImage = newValue
        }
    }

    func setImage(_ image: NSImage?, state: KXHoverButtonState) {
        if let image { imageInfo[state.rawValue] = image }
    }

    // MARK: state

    /// Returns the extended state (may be `.mouseOver` / `.mouseDown` raw values while tracking).
    override var state: NSControl.StateValue {
        get { NSControl.StateValue(rawValue: buttonState) }
        set { applyState(newValue.rawValue) }
    }

    private func applyState(_ value: Int) {
        if value == NSControl.StateValue.mixed.rawValue || value == NSControl.StateValue.on.rawValue
            || value == NSControl.StateValue.off.rawValue {
            super.state = NSControl.StateValue(rawValue: value)
        }
        buttonState = value

        if value == KXHoverButtonState.mouseOver.rawValue, let mouseEnterColor {
            recolorTitle(mouseEnterColor)
        } else if let mouseExitColor {
            recolorTitle(mouseExitColor)
        }

        if borderType, borderButtonColor != nil {
            needsDisplay = true
            return
        }
        if let buttonImage = imageInfo[buttonState] ?? imageInfo[NSControl.StateValue.off.rawValue] {
            super.image = buttonImage
            super.alternateImage = buttonImage
        }
    }

    // MARK: mouse

    override func updateTrackingAreas() {
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways], owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) {
        guard isEnabled else { return }
        if handCursor { NSCursor.pointingHand.set() }
        applyState(KXHoverButtonState.mouseOver.rawValue)
    }

    override func mouseExited(with event: NSEvent) {
        guard isEnabled else { return }
        if handCursor { NSCursor.arrow.set() }
        applyState(super.state.rawValue)
    }

    override func sendAction(_ action: Selector?, to target: Any?) -> Bool {
        let ret = super.sendAction(action, to: target)
        if visibleRect == .zero {
            applyState(NSControl.StateValue.off.rawValue)
        } else {
            applyState(super.state.rawValue)
        }
        return ret
    }

    override func mouseDown(with event: NSEvent) {
        applyState(KXHoverButtonState.mouseDown.rawValue)
        var theEvent = event
        if borderType, pressState {
            isMouseDown = true
            needsDisplay = true
            while true {
                guard let next = window?.nextEvent(matching: [.leftMouseUp, .leftMouseDragged]) else { break }
                theEvent = next
                let loc = convert(next.locationInWindow, from: nil)
                if next.type == .leftMouseUp || !isMousePoint(loc, in: bounds) {
                    isMouseDown = false
                    break
                }
            }
        }
        super.mouseDown(with: theEvent)
        applyState(super.state.rawValue)
    }
}

/// Port of `KXBlueButton`.
class KXBlueButton: KXHoverButton {
    var selected = false {
        didSet {
            refreshColor()
            needsDisplay = true
        }
    }

    override func setUp() {
        super.setUp()
        refreshColor()
    }

    private func refreshColor() {
        let blue = NSColor(srgbRed: 16.0 / 255, green: 140.0 / 255, blue: 1, alpha: 1)
        borderType = true
        if selected {
            borderButtonColor = .white
            mouseEnterColor = blue
            mouseExitColor = .white
        } else {
            borderButtonColor = blue
            mouseEnterColor = .white
            mouseExitColor = blue
        }
    }
}

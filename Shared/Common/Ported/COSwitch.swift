// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import QuartzCore

/// Port of KXUICommon `COSwitch`: the animated green toggle switch.
class COSwitch: NSView {
    var onBorderColor: NSColor = COSwitch.rgb(0x00D899)
    var offBorderColor: NSColor = COSwitch.rgb(0xE5E5EA)
    var onToggleColor: NSColor = COSwitch.rgb(0xFFFFFF)
    var offToggleColor: NSColor = COSwitch.rgb(0xFFFFFF)
    var offFillColor: NSColor = KXAppThemeHelper.getMainBgColor()
    var isEnable = true
    var isAnimator = true
    /// Fired when `on` changes through the setter (clicks or code), not by `updateSwitchState`.
    var onValueChanged: ((COSwitch) -> Void)?
    /// Fired after a click.
    var onDidClicked: ((COSwitch) -> Void)?

    private var trackingArea: NSTrackingArea?

    @objc dynamic var hoverProgress: CGFloat = 0 { didSet { needsDisplay = true } }
    @objc dynamic var mouseDownProgress: CGFloat = 0 { didSet { needsDisplay = true } }
    @objc dynamic var progress: CGFloat = 0 { didSet { needsDisplay = true } }

    private static func rgb(_ hex: Int) -> NSColor {
        NSColor(deviceRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    override class func defaultAnimation(forKey key: NSAnimatablePropertyKey) -> Any? {
        if key == "progress" || key == "hoverProgress" || key == "mouseDownProgress" {
            return CABasicAnimation()
        }
        return super.defaultAnimation(forKey: key)
    }

    /// Original `isOn` getter / `setOn:`.
    var isOn: Bool {
        get { on }
        set { on = newValue }
    }

    var on: Bool = false {
        didSet {
            guard oldValue != on else { return }
            animateProgress()
            onValueChanged?(self)
        }
    }

    /// Changes the state without calling `onValueChanged`.
    func updateSwitchState(_ on: Bool) {
        guard on != self.on else { return }
        let handler = onValueChanged
        onValueChanged = nil
        self.on = on
        onValueChanged = handler
    }

    private func animateProgress() {
        let target: CGFloat = on ? 1 : 0
        if isAnimator {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.1
                self.animator().progress = target
            }
        } else {
            progress = target
        }
    }

    private func setHover(_ hover: Bool) {
        animator().hoverProgress = hover ? 1 : 0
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

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        let borderDefault: CGFloat = 2
        let border = borderDefault + hoverProgress
        let borderColor: NSColor
        let toggleColor: NSColor
        if (progress == borderDefault || progress == 0) && mouseDownProgress > 0 {
            borderColor = gradual(offBorderColor, onBorderColor, mouseDownProgress, reverse: on)
            toggleColor = gradual(offToggleColor, onToggleColor, mouseDownProgress, reverse: on)
        } else {
            borderColor = gradual(offBorderColor, onBorderColor, progress, reverse: false)
            toggleColor = gradual(offToggleColor, onToggleColor, progress, reverse: false)
        }
        borderColor.set()

        if on {
            let radius = bounds.height / 2
            let path = NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius)
            path.lineWidth = border
            path.fill()
        } else {
            let frame = bounds.insetBy(dx: border / 2, dy: border / 2)
            let radius = frame.height / 2
            let path = NSBezierPath(roundedRect: frame, xRadius: radius, yRadius: radius)
            offFillColor.set()
            path.fill()
            path.lineWidth = border
            borderColor.set()
            path.stroke()
        }

        toggleColor.set()
        let center = bounds.height / 2
        let x = center + (bounds.width - center - center) * progress
        let r = bounds.height - borderDefault * 2
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 2)
        ctx.addEllipse(in: CGRect(x: x - r / 2, y: center - r / 2, width: r, height: r))
        ctx.fillPath()
        ctx.restoreGState()
    }

    private func gradual(_ start: NSColor, _ end: NSColor, _ progress: CGFloat, reverse: Bool) -> NSColor {
        let a = (reverse ? end : start).usingColorSpace(.deviceRGB) ?? .black
        let b = (reverse ? start : end).usingColorSpace(.deviceRGB) ?? .black
        return NSColor(calibratedRed: a.redComponent + (b.redComponent - a.redComponent) * progress,
                       green: a.greenComponent + (b.greenComponent - a.greenComponent) * progress,
                       blue: a.blueComponent + (b.blueComponent - a.blueComponent) * progress,
                       alpha: a.alphaComponent + (b.alphaComponent - a.alphaComponent) * progress)
    }

    override func mouseUp(with event: NSEvent) {
        guard isEnable else { return }
        on.toggle()
        animator().mouseDownProgress = 0
        onDidClicked?(self)
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnable else { return }
        animator().mouseDownProgress = 1
    }

    override func mouseEntered(with event: NSEvent) {
        guard isEnable else { return }
        if isAnimator {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.1
                self.setHover(true)
            }
        } else {
            setHover(true)
        }
    }

    override func mouseExited(with event: NSEvent) {
        guard isEnable else { return }
        setHover(false)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

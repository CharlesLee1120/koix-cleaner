// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of KXUICommon `KXGradientTitleButton`: a borderless button that draws either a
/// gradient-filled rounded rect (`isGradient`) or a filled + stroked rounded rect, with a
/// centered title, and normal / hover / down / disabled colors.
///
/// Subclasses customize by overriding `setDefault()` (called from every init), exactly like
/// the original. A subclass override replaces the base defaults entirely (nil colors fall
/// back to the "normal" ones when drawing).
class KXGradientTitleButton: NSButton {
    var titleNormalColor: NSColor?
    var titleHoverColor: NSColor?
    var titleDownColor: NSColor?
    var titleDisableColor: NSColor?
    var normalColor: NSColor?
    var hoverColor: NSColor?
    var downColor: NSColor?
    var disableColor: NSColor?
    var fillColor: NSColor?
    var normalColorArray: [NSColor]?
    var hoverColorArray: [NSColor]?
    var downColorArray: [NSColor]?
    var disableColorArray: [NSColor]?
    var isGradient = false
    var isBorder = false
    var radius: CGFloat = 0
    var lineWidth: CGFloat = 0
    /// Gradient angle in degrees (0 = left to right).
    var angle: CGFloat = 0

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
        isBordered = false

        isGradient = true
        isBorder = true
        radius = 2
        lineWidth = 1
        titleNormalColor = NSColor(hex: 0x94979B)
        titleHoverColor = NSColor(hex: 0xAFAFAF)
        titleDownColor = NSColor(hex: 0x7E7E7E)
        titleDisableColor = NSColor(hex: 0x7E7E7E)
        normalColor = NSColor(hex: 0xE5E5E5)
        hoverColor = NSColor(hex: 0xF3F3F3)
        downColor = NSColor(hex: 0xD4D4D4)
        disableColor = NSColor(hex: 0x858585)
        fillColor = .white
        normalColorArray = [NSColor(hex: 0x64DFA7), NSColor(hex: 0x00D899)]
        hoverColorArray = [NSColor(hex: 0x69E8AE), NSColor(hex: 0x00E9A5)]
        downColorArray = [NSColor(hex: 0x61CE9C), NSColor(hex: 0x00D093)]
        disableColorArray = [NSColor(hex: 0xD7F7EC), NSColor(hex: 0xD7F7EC)]
    }

    private func gradient(_ colors: [NSColor]?) -> NSGradient? {
        guard let colors, !colors.isEmpty else { return nil }
        return NSGradient(colors: colors.count == 1 ? [colors[0], colors[0]] : colors)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        var textColor = titleNormalColor ?? .black
        if isGradient {
            let path = NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius)
            var grad = gradient(normalColorArray)
            if isEnabled {
                if mouseDown {
                    if let g = gradient(downColorArray) { grad = g }
                    if let c = titleDownColor { textColor = c }
                } else if mouseEnter {
                    if let g = gradient(hoverColorArray) { grad = g }
                    if let c = titleHoverColor { textColor = c }
                }
            } else {
                if let g = gradient(disableColorArray) { grad = g }
                if let c = titleDisableColor { textColor = c }
            }
            grad?.draw(in: path, angle: angle)
        } else {
            var strokeColor = normalColor
            if isEnabled {
                if mouseDown {
                    if let c = downColor { strokeColor = c }
                    if let c = titleDownColor { textColor = c }
                } else if mouseEnter {
                    if let c = hoverColor { strokeColor = c }
                    if let c = titleHoverColor { textColor = c }
                }
            } else {
                if let c = disableColor { strokeColor = c }
                if let c = titleDisableColor { textColor = c }
            }
            if let ctx = NSGraphicsContext.current?.cgContext {
                ctx.setFillColor((fillColor ?? .clear).cgColor)
                ctx.setLineWidth(lineWidth)
                ctx.setStrokeColor((strokeColor ?? .clear).cgColor)
                let rect = NSRect(x: lineWidth / 2, y: lineWidth / 2,
                                  width: bounds.width - lineWidth, height: bounds.height - lineWidth)
                ctx.addPath(NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).kxCGPath)
                ctx.drawPath(using: .fillStroke)
            }
        }
        drawCenteredTitle(textColor)
    }

    private func drawCenteredTitle(_ textColor: NSColor) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize),
            .foregroundColor: textColor,
        ]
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

    override func mouseEntered(with event: NSEvent) {
        guard isEnabled else { return }
        mouseEnter = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        guard isEnabled else { return }
        mouseEnter = false
        needsDisplay = true
    }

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
}

/// Port of `KXRectangleButton`: the standard green gradient primary button (light font).
class KXRectangleButton: KXGradientTitleButton {
    override func setDefault() {
        isBordered = false

        isGradient = true
        radius = 2
        titleNormalColor = NSColor(hex: 0xFFFFFF)
        normalColorArray = [NSColor(hex: 0x64DFA7), NSColor(hex: 0x00D899)]
        hoverColorArray = [NSColor(hex: 0x69E8AE), NSColor(hex: 0x00E9A5)]
        downColorArray = [NSColor(hex: 0x61CE9C), NSColor(hex: 0x00D093)]
        let disabledBg = KXAppThemeHelper.getRectangleBtnDisabledBgColor()
        disableColorArray = [disabledBg, disabledBg]
        titleDisableColor = KXAppThemeHelper.getRectangleBtnDisabledTextColor()
        // 默认使用light字体
        font = NSFontHelper.getLightSystemFont(font?.pointSize ?? NSFont.systemFontSize)
    }
}

/// Port of `KXOpenButton` (monitor's "open KoiX Cleaner" button).
class KXOpenButton: KXGradientTitleButton {
    override func setDefault() {
        isBordered = false

        isGradient = true
        radius = 2
        titleNormalColor = KXAppThemeHelper.getTitleColor()
        titleHoverColor = NSColor(hex: 0x94979B)
        titleDownColor = KXAppThemeHelper.getTitleColor()
        titleDisableColor = KXAppThemeHelper.getTitleColor()

        normalColorArray = getColorArray()
        hoverColorArray = getColorArray()
        downColorArray = getColorArray()
        disableColorArray = getColorArray()
    }

    private func getColorArray() -> [NSColor] {
        [KXAppThemeHelper.getMainBgColor(), KXAppThemeHelper.getMainBgColor()]
    }
}

extension NSBezierPath {
    /// CGPath of this bezier path (port of the `quartzPath` helper; macOS 13 has no `.cgPath`).
    var kxCGPath: CGPath {
        let path = CGMutablePath()
        var points = [NSPoint](repeating: .zero, count: 3)
        var didClosePath = true
        for i in 0..<elementCount {
            switch element(at: i, associatedPoints: &points) {
            case .moveTo:
                path.move(to: points[0])
            case .lineTo:
                path.addLine(to: points[0]); didClosePath = false
            case .curveTo:
                path.addCurve(to: points[2], control1: points[0], control2: points[1]); didClosePath = false
            case .closePath:
                path.closeSubpath(); didClosePath = true
            default:
                break
            }
        }
        if !didClosePath, elementCount > 0 { path.closeSubpath() }
        return path
    }
}

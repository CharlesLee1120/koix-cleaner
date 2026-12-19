// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Shared look of the Preferences window and the status bar popover:
/// one flat warm surface, soft fills instead of borders, SF Symbols for icons.
extension NSColor {
    /// Flat, slightly warm background.
    static let kxSurface = NSColor(name: "kxSurface") { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0.125, green: 0.125, blue: 0.122, alpha: 1)
            : NSColor(srgbRed: 0.98, green: 0.976, blue: 0.965, alpha: 1)
    }

    /// Soft fill for tiles, tracks and hovered controls.
    static var kxFill: NSColor { NSColor.labelColor.withAlphaComponent(0.05) }

    /// Raised fill (the selected segment of a switcher).
    static let kxRaised = NSColor(name: "kxRaised") { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(white: 1, alpha: 0.14)
            : NSColor.white
    }

    /// Hairline between rows.
    static var kxHairline: NSColor { NSColor.separatorColor.withAlphaComponent(0.5) }
}

extension NSFont {
    /// System serif (New York) for headings, falling back to the system font.
    static func kxSerif(_ size: CGFloat, weight: NSFont.Weight = .medium) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        guard let descriptor = base.fontDescriptor.withDesign(.serif) else { return base }
        return NSFont(descriptor: descriptor, size: size) ?? base
    }

    /// System rounded design, for big numbers.
    static func kxRounded(_ size: CGFloat, weight: NSFont.Weight = .semibold) -> NSFont {
        let base = NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
        guard let descriptor = base.fontDescriptor.withDesign(.rounded) else { return base }
        return NSFont(descriptor: descriptor, size: size) ?? base
    }
}

/// SF Symbol tinted with one colour.
@MainActor func KXSymbolImage(_ name: String, size: CGFloat, weight: NSFont.Weight = .regular,
                              color: NSColor) -> NSImage? {
    let config = NSImage.SymbolConfiguration(pointSize: size, weight: weight)
        .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
    return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config)
}

/// Image view showing an SF Symbol, re-tinted when the appearance changes.
final class KXSymbolView: NSImageView {
    var symbolName: String { didSet { refresh() } }
    var symbolColor: NSColor { didSet { refresh() } }
    private let pointSize: CGFloat
    private let weight: NSFont.Weight

    init(_ name: String, size: CGFloat, weight: NSFont.Weight = .regular, color: NSColor = .secondaryLabelColor) {
        symbolName = name
        symbolColor = color
        pointSize = size
        self.weight = weight
        super.init(frame: .zero)
        imageScaling = .scaleNone
        translatesAutoresizingMaskIntoConstraints = false
        refresh()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refresh()
    }

    private func refresh() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            image = KXSymbolImage(symbolName, size: pointSize, weight: weight, color: symbolColor)
        }
    }
}

/// Rounded rectangle filled with a (dynamic) colour.
final class KXFillView: NSView {
    var fillColor: NSColor { didSet { needsDisplay = true } }
    var radius: CGFloat { didSet { needsDisplay = true } }

    init(_ color: NSColor = .kxFill, radius: CGFloat = 10) {
        fillColor = color
        self.radius = radius
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        fillColor.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
    }
}

/// Text button drawn as a pill: `primary` filled with the accent colour, otherwise a soft fill.
final class KXPillButton: NSButton {
    var isPrimary = false { didSet { needsDisplay = true } }
    private var hovered = false
    private var tracking: NSTrackingArea?

    convenience init(_ title: String, primary: Bool, target: AnyObject?, action: Selector?) {
        self.init(frame: .zero)
        self.title = title
        isPrimary = primary
        self.target = target
        self.action = action
        isBordered = false
        font = .systemFont(ofSize: 12, weight: .medium)
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityLabel(title)
    }

    override var intrinsicContentSize: NSSize {
        let width = (title as NSString).size(withAttributes: [.font: font ?? .systemFont(ofSize: 12)]).width
        return NSSize(width: ceil(width) + 28, height: 26)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeAlways, .mouseEnteredAndExited],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { hovered = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovered = false; needsDisplay = true }

    override func draw(_ dirtyRect: NSRect) {
        var fill: NSColor = isPrimary ? .controlAccentColor : NSColor.labelColor.withAlphaComponent(hovered ? 0.1 : 0.065)
        if isPrimary && hovered { fill = fill.blended(withFraction: 0.12, of: .black) ?? fill }
        if isHighlighted { fill = fill.blended(withFraction: 0.15, of: .black) ?? fill }
        if !isEnabled { fill = fill.withAlphaComponent(0.4) }
        fill.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
        let ink: NSColor = isPrimary ? .white : .labelColor
        let attrs: [NSAttributedString.Key: Any] = [.font: font ?? .systemFont(ofSize: 12), .foregroundColor: ink]
        let size = (title as NSString).size(withAttributes: attrs)
        (title as NSString).draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2),
                                 withAttributes: attrs)
    }
}

/// Borderless SF Symbol button with a round hover background.
final class KXIconButton: NSButton {
    var symbol: String { didSet { needsDisplay = true } }
    var symbolSize: CGFloat = 14 { didSet { needsDisplay = true } }
    private var hovered = false
    private var tracking: NSTrackingArea?

    init(symbol: String, label: String, target: AnyObject?, action: Selector?) {
        self.symbol = symbol
        super.init(frame: .zero)
        self.target = target
        self.action = action
        title = ""
        isBordered = false
        toolTip = label
        setAccessibilityLabel(label)
        translatesAutoresizingMaskIntoConstraints = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeAlways, .mouseEnteredAndExited],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { hovered = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovered = false; needsDisplay = true }

    override func draw(_ dirtyRect: NSRect) {
        if hovered || isHighlighted {
            NSColor.labelColor.withAlphaComponent(isHighlighted ? 0.12 : 0.07).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 7, yRadius: 7).fill()
        }
        let ink: NSColor = hovered ? .labelColor : .secondaryLabelColor
        guard let image = KXSymbolImage(symbol, size: symbolSize, weight: .regular, color: ink) else { return }
        let size = image.size
        image.draw(in: NSRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2,
                              width: size.width, height: size.height))
    }
}

/// Text-only button in the accent colour, for inline actions ("释放", "硬件详情").
final class KXTextLinkButton: NSButton {
    convenience init(_ title: String, size: CGFloat = 12, target: AnyObject?, action: Selector?) {
        self.init(frame: .zero)
        self.target = target
        self.action = action
        isBordered = false
        setButtonType(.momentaryChange)
        attributedTitle = NSAttributedString(string: title, attributes: [
            .foregroundColor: NSColor.controlAccentColor, .font: NSFont.systemFont(ofSize: size, weight: .medium),
        ])
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.required, for: .horizontal)
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }
}

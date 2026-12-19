// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Building blocks for the Preferences window: a sidebar of pages on the left,
/// and on the right flat lists of rows (title, description, control) split by hairlines.
enum PREFMetrics {
    static let sidebarWidth: CGFloat = 208
    static let contentWidth: CGFloat = 520
    static let contentMargin: CGFloat = 44
    /// Room left under the transparent title bar.
    static let topInset: CGFloat = 56
    static let windowSize = NSSize(width: sidebarWidth + contentWidth + contentMargin * 2, height: 620)
    /// Width left for wrapping text in a row that has a trailing control.
    static let rowTextWidth: CGFloat = contentWidth - 96
}

extension NSColor {
    /// Flat, slightly warm window background, shared by the sidebar and the content.
    static let prefBackground = NSColor(name: "prefBackground") { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0.125, green: 0.125, blue: 0.122, alpha: 1)
            : NSColor(srgbRed: 0.98, green: 0.976, blue: 0.965, alpha: 1)
    }
}

extension NSFont {
    /// System serif (New York) for headings, falling back to the system font.
    static func prefSerif(_ size: CGFloat, weight: NSFont.Weight = .medium) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        guard let descriptor = base.fontDescriptor.withDesign(.serif) else { return base }
        return NSFont(descriptor: descriptor, size: size) ?? base
    }
}

// MARK: - Labels

@MainActor func PREFTextLabel(_ text: String, size: CGFloat = 13, weight: NSFont.Weight = .regular,
                              color: NSColor = .labelColor) -> NSTextField {
    let label = NSTextField(labelWithString: text)
    label.font = .systemFont(ofSize: size, weight: weight)
    label.textColor = color
    label.translatesAutoresizingMaskIntoConstraints = false
    return label
}

@MainActor func PREFWrappingLabel(_ text: String, size: CGFloat = 12, color: NSColor = .secondaryLabelColor,
                                  width: CGFloat = PREFMetrics.rowTextWidth) -> NSTextField {
    let label = NSTextField(wrappingLabelWithString: text)
    label.font = .systemFont(ofSize: size)
    label.textColor = color
    label.isSelectable = false
    label.preferredMaxLayoutWidth = width
    label.translatesAutoresizingMaskIntoConstraints = false
    return label
}

@MainActor func PREFRadio(_ title: String, target: AnyObject, action: Selector) -> NSButton {
    let radio = NSButton(radioButtonWithTitle: title, target: target, action: action)
    radio.font = .systemFont(ofSize: 13)
    radio.translatesAutoresizingMaskIntoConstraints = false
    return radio
}

/// Borderless text button drawn in the link colour, with a pointing-hand cursor.
final class PREFLinkButton: NSButton {
    convenience init(_ title: String, size: CGFloat = 12, target: AnyObject, action: Selector) {
        self.init(frame: .zero)
        self.target = target
        self.action = action
        isBordered = false
        setButtonType(.momentaryChange)
        attributedTitle = NSAttributedString(string: title, attributes: [
            .foregroundColor: NSColor.linkColor, .font: NSFont.systemFont(ofSize: size),
        ])
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.required, for: .horizontal)
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }
}

/// View that paints `NSColor.prefBackground`.
final class PREFBackgroundView: NSView {
    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.prefBackground.cgColor
    }
}

// MARK: - Sidebar

/// One page in the sidebar: monochrome symbol and title, soft rounded highlight when selected.
final class PREFSidebarItem: NSButton {
    var symbol = ""
    var isCurrent = false { didSet { needsDisplay = true } }
    private var hovered = false
    private var tracking: NSTrackingArea?

    convenience init(title: String, symbol: String, target: AnyObject, action: Selector) {
        self.init(frame: .zero)
        self.title = title
        self.symbol = symbol
        self.target = target
        self.action = action
        isBordered = false
        setAccessibilityLabel(title)
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: 32).isActive = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeInKeyWindow, .mouseEnteredAndExited],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { hovered = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovered = false; needsDisplay = true }

    override func draw(_ dirtyRect: NSRect) {
        let alpha: CGFloat = isCurrent ? 0.075 : hovered ? 0.04 : 0
        if alpha > 0 {
            NSColor.labelColor.withAlphaComponent(alpha).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 7, yRadius: 7).fill()
        }
        let ink: NSColor = isCurrent ? .labelColor : .secondaryLabelColor
        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
            .applying(NSImage.SymbolConfiguration(paletteColors: [ink]))
        if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(config) {
            let size = image.size
            image.draw(in: NSRect(x: 10 + (18 - size.width) / 2, y: (bounds.height - size.height) / 2,
                                  width: size.width, height: size.height))
        }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: isCurrent ? .medium : .regular),
            .foregroundColor: isCurrent ? NSColor.labelColor : NSColor.secondaryLabelColor,
        ]
        let text = title as NSString
        let height = text.size(withAttributes: attrs).height
        text.draw(at: NSPoint(x: 38, y: (bounds.height - height) / 2), withAttributes: attrs)
    }
}

// MARK: - Switch

/// `NSSwitch` with the small `COSwitch` API the Preferences logic was written against:
/// `isOn` fires `onValueChanged` when it changes, `updateSwitchState` doesn't.
final class PREFSwitch: NSSwitch {
    var onValueChanged: ((PREFSwitch) -> Void)?
    /// Short-lived lock while a change is being applied.
    var isEnable = true { didSet { refreshEnabled() } }
    /// Whether the option is reachable at all (e.g. the status bar is enabled).
    var isAvailable = true { didSet { refreshEnabled() } }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        controlSize = .small
        target = self
        action = #selector(toggled)
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.required, for: .horizontal)
    }

    convenience init() { self.init(frame: .zero) }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    var isOn: Bool {
        get { state == .on }
        set {
            guard newValue != isOn else { return }
            state = newValue ? .on : .off
            onValueChanged?(self)
        }
    }

    func updateSwitchState(_ on: Bool) {
        state = on ? .on : .off
    }

    private func refreshEnabled() {
        isEnabled = isEnable && isAvailable
    }

    @objc private func toggled() {
        onValueChanged?(self)
    }
}

// MARK: - Group

/// Rows stacked without a box, separated by full-width hairlines.
final class PREFGroup: NSView {
    let stack = NSStackView()

    init(rows: [NSView]) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: PREFMetrics.contentWidth),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        for (idx, row) in rows.enumerated() {
            if idx > 0 { addFullWidth(PREFSeparator()) }
            addFullWidth(row)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func addFullWidth(_ view: NSView) {
        stack.addArrangedSubview(view)
        view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }
}

/// Full-width hairline between two rows.
final class PREFSeparator: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: 1).isActive = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.separatorColor.withAlphaComponent(0.5).cgColor
    }
}

// MARK: - Row

/// Title (+ optional description) on the left, an optional control on the right,
/// and an optional body (radio options, …) underneath.
final class PREFRow: NSView {
    let titleLabel: NSTextField
    private(set) var detailLabel: NSTextField?

    init(title: String, detail: String? = nil, accessory: NSView? = nil, body: NSView? = nil) {
        titleLabel = PREFTextLabel(title, weight: .medium)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        let texts = NSStackView(views: [titleLabel])
        texts.orientation = .vertical
        texts.alignment = .leading
        texts.spacing = 4
        texts.translatesAutoresizingMaskIntoConstraints = false
        if let detail {
            let label = PREFWrappingLabel(detail)
            detailLabel = label
            texts.addArrangedSubview(label)
        }
        addSubview(texts)

        let padding: CGFloat = 16
        var constraints = [
            heightAnchor.constraint(greaterThanOrEqualToConstant: 52),
            texts.leadingAnchor.constraint(equalTo: leadingAnchor),
            texts.topAnchor.constraint(equalTo: topAnchor, constant: padding),
        ]

        if let accessory {
            accessory.translatesAutoresizingMaskIntoConstraints = false
            addSubview(accessory)
            constraints += [
                accessory.trailingAnchor.constraint(equalTo: trailingAnchor),
                texts.trailingAnchor.constraint(lessThanOrEqualTo: accessory.leadingAnchor, constant: -16),
                // With a body below, keep the control level with the title.
                accessory.centerYAnchor.constraint(equalTo: body == nil ? texts.centerYAnchor : titleLabel.centerYAnchor),
            ]
        } else {
            constraints.append(texts.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor))
        }

        if let body {
            body.translatesAutoresizingMaskIntoConstraints = false
            addSubview(body)
            constraints += [
                body.topAnchor.constraint(equalTo: texts.bottomAnchor, constant: 12),
                body.leadingAnchor.constraint(equalTo: leadingAnchor),
                body.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
                body.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -padding),
            ]
        } else {
            constraints.append(texts.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -padding))
        }
        NSLayoutConstraint.activate(constraints)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}

// MARK: - Theme picker

/// Thumbnail of a tiny window in light, dark or split ("auto") colours, with a caption.
final class PREFThemeOption: NSView {
    enum Style { case light, dark, auto }

    let style: Style
    var isSelected = false { didSet { needsDisplay = true; updateCaption() } }
    var onSelect: (() -> Void)?
    private let caption: NSTextField
    private static let previewSize = NSSize(width: 112, height: 72)

    init(style: Style, title: String) {
        self.style = style
        caption = PREFTextLabel(title, size: 12, color: .secondaryLabelColor)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        addSubview(caption)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: Self.previewSize.width + 6),
            heightAnchor.constraint(equalToConstant: Self.previewSize.height + 30),
            caption.centerXAnchor.constraint(equalTo: centerXAnchor),
            caption.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.radioButton)
        setAccessibilityLabel(title)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isFlipped: Bool { true }

    override func mouseDown(with event: NSEvent) {
        onSelect?()
    }

    override func accessibilityPerformPress() -> Bool {
        onSelect?()
        return true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    private func updateCaption() {
        caption.textColor = isSelected ? .labelColor : .secondaryLabelColor
        caption.font = .systemFont(ofSize: 12, weight: isSelected ? .medium : .regular)
        setAccessibilityValue(isSelected)
    }

    override func draw(_ dirtyRect: NSRect) {
        let frame = NSRect(x: 3, y: 3, width: Self.previewSize.width, height: Self.previewSize.height)
        let shape = NSBezierPath(roundedRect: frame, xRadius: 8, yRadius: 8)

        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        switch style {
        case .light: Self.drawWindow(in: frame, dark: false)
        case .dark: Self.drawWindow(in: frame, dark: true)
        case .auto:
            Self.drawWindow(in: frame, dark: false)
            NSBezierPath(rect: NSRect(x: frame.midX, y: frame.minY, width: frame.width / 2, height: frame.height)).addClip()
            Self.drawWindow(in: frame, dark: true)
        }
        NSGraphicsContext.restoreGraphicsState()

        if isSelected {
            let ring = NSBezierPath(roundedRect: frame.insetBy(dx: -2, dy: -2), xRadius: 10, yRadius: 10)
            ring.lineWidth = 2
            NSColor.controlAccentColor.setStroke()
            ring.stroke()
        } else {
            shape.lineWidth = 1
            NSColor.separatorColor.setStroke()
            shape.stroke()
        }
    }

    /// A miniature window: sidebar, title line and a few text lines.
    private static func drawWindow(in frame: NSRect, dark: Bool) {
        let back = dark ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.97, alpha: 1)
        let side = dark ? NSColor(white: 0.21, alpha: 1) : NSColor(white: 0.91, alpha: 1)
        let ink = dark ? NSColor(white: 0.45, alpha: 1) : NSColor(white: 0.74, alpha: 1)
        back.setFill()
        frame.fill()
        side.setFill()
        NSRect(x: frame.minX, y: frame.minY, width: 30, height: frame.height).fill()
        ink.setFill()
        for idx in 0..<3 {
            NSBezierPath(roundedRect: NSRect(x: frame.minX + 6, y: frame.minY + 14 + CGFloat(idx) * 9, width: 18, height: 4),
                         xRadius: 2, yRadius: 2).fill()
        }
        NSBezierPath(roundedRect: NSRect(x: frame.minX + 40, y: frame.minY + 13, width: 42, height: 6), xRadius: 3, yRadius: 3).fill()
        for (idx, width) in [62.0, 54, 64].enumerated() {
            NSBezierPath(roundedRect: NSRect(x: frame.minX + 40, y: frame.minY + 29 + CGFloat(idx) * 10, width: width, height: 4),
                         xRadius: 2, yRadius: 2).fill()
        }
    }
}

// MARK: - Page

/// Vertical list of sections (header, rows, footer), `PREFMetrics.contentWidth` wide.
final class PREFPageView: NSView {
    private let stack = NSStackView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: PREFMetrics.contentWidth),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    convenience init() { self.init(frame: .zero) }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// `headerAccessory` sits at the trailing end of the header line (e.g. a warning).
    func addSection(_ title: String?, group: NSView, footer: NSView? = nil, headerAccessory: NSView? = nil) {
        if let last = stack.arrangedSubviews.last { stack.setCustomSpacing(36, after: last) }
        if let title {
            let header = NSView()
            header.translatesAutoresizingMaskIntoConstraints = false
            let label = PREFTextLabel(title, size: 15, weight: .semibold)
            header.addSubview(label)
            var constraints = [
                header.widthAnchor.constraint(equalToConstant: PREFMetrics.contentWidth),
                label.leadingAnchor.constraint(equalTo: header.leadingAnchor),
                label.topAnchor.constraint(equalTo: header.topAnchor),
                label.bottomAnchor.constraint(equalTo: header.bottomAnchor),
            ]
            if let headerAccessory {
                headerAccessory.translatesAutoresizingMaskIntoConstraints = false
                header.addSubview(headerAccessory)
                constraints += [
                    headerAccessory.trailingAnchor.constraint(equalTo: header.trailingAnchor),
                    headerAccessory.firstBaselineAnchor.constraint(equalTo: label.firstBaselineAnchor),
                ]
            }
            NSLayoutConstraint.activate(constraints)
            stack.addArrangedSubview(header)
            stack.setCustomSpacing(4, after: header)
        }
        stack.addArrangedSubview(group)
        if let footer {
            stack.setCustomSpacing(2, after: group)
            footer.translatesAutoresizingMaskIntoConstraints = false
            stack.addArrangedSubview(footer)
        }
    }
}

/// Root view controller for one Preferences page; its view is sized by the page.
class PREFPageViewController: NSViewController {
    let page = PREFPageView()

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: PREFMetrics.contentWidth, height: 400))
    }

    /// Call once all sections have been added.
    func finishPage() {
        view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(page)
        NSLayoutConstraint.activate([
            page.topAnchor.constraint(equalTo: view.topAnchor),
            page.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            page.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            page.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }
}

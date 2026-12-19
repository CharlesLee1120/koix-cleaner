// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Building blocks for the System Settings–style Preferences pages:
/// section headers, rounded cards of rows, native switches and radios.
enum PREFMetrics {
    static let pageWidth: CGFloat = 560
    static let pageMargin: CGFloat = 20
    static let cardWidth: CGFloat = pageWidth - pageMargin * 2
    static let rowInset: CGFloat = 14
    static let cardRadius: CGFloat = 10
    /// Width left for wrapping text in a row that has a trailing control.
    static let rowTextWidth: CGFloat = cardWidth - rowInset * 2 - 64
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

@MainActor func PREFWrappingLabel(_ text: String, size: CGFloat = 11, color: NSColor = .secondaryLabelColor,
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
    convenience init(_ title: String, size: CGFloat = 11, target: AnyObject, action: Selector) {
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
        controlSize = .mini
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

// MARK: - Card

/// Rounded group of rows separated by inset hairlines.
final class PREFCard: NSView {
    let stack = NSStackView()

    init(rows: [NSView], contentInset: NSEdgeInsets = NSEdgeInsetsZero) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: PREFMetrics.cardWidth),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: contentInset.top),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -contentInset.bottom),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: contentInset.left),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -contentInset.right),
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

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5),
                                xRadius: PREFMetrics.cardRadius, yRadius: PREFMetrics.cardRadius)
        NSColor.labelColor.withAlphaComponent(0.035).setFill()
        path.fill()
        NSColor.separatorColor.withAlphaComponent(0.5).setStroke()
        path.lineWidth = 1
        path.stroke()
    }
}

/// Hairline between two rows, inset like the row content.
final class PREFSeparator: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: 1).isActive = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.separatorColor.setFill()
        NSRect(x: PREFMetrics.rowInset, y: 0, width: bounds.width - PREFMetrics.rowInset * 2, height: 1).fill()
    }
}

// MARK: - Row

/// Title (+ optional description) on the left, an optional control on the right,
/// and an optional body (radio options, …) underneath.
final class PREFRow: NSView {
    let titleLabel: NSTextField
    private(set) var detailLabel: NSTextField?

    init(title: String, detail: String? = nil, accessory: NSView? = nil, body: NSView? = nil) {
        titleLabel = PREFTextLabel(title)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        let inset = PREFMetrics.rowInset
        let texts = NSStackView(views: [titleLabel])
        texts.orientation = .vertical
        texts.alignment = .leading
        texts.spacing = 3
        texts.translatesAutoresizingMaskIntoConstraints = false
        if let detail {
            let label = PREFWrappingLabel(detail)
            detailLabel = label
            texts.addArrangedSubview(label)
        }
        addSubview(texts)

        var constraints = [
            heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            texts.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset),
            texts.topAnchor.constraint(equalTo: topAnchor, constant: 12),
        ]

        if let accessory {
            accessory.translatesAutoresizingMaskIntoConstraints = false
            addSubview(accessory)
            constraints += [
                accessory.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -inset),
                texts.trailingAnchor.constraint(lessThanOrEqualTo: accessory.leadingAnchor, constant: -12),
                // With a body below, keep the control level with the title.
                accessory.centerYAnchor.constraint(equalTo: body == nil ? texts.centerYAnchor : titleLabel.centerYAnchor),
            ]
        } else {
            constraints.append(texts.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -inset))
        }

        if let body {
            body.translatesAutoresizingMaskIntoConstraints = false
            addSubview(body)
            constraints += [
                body.topAnchor.constraint(equalTo: texts.bottomAnchor, constant: 10),
                body.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset),
                body.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -inset),
                body.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
            ]
        } else {
            constraints.append(texts.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12))
        }
        NSLayoutConstraint.activate(constraints)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}

// MARK: - Page

/// Vertical list of sections (header, card, footer) with page margins.
final class PREFPageView: NSView {
    private let stack = NSStackView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 0
        stack.edgeInsets = NSEdgeInsets(top: 20, left: PREFMetrics.pageMargin, bottom: 24, right: PREFMetrics.pageMargin)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: PREFMetrics.pageWidth),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    convenience init() { self.init(frame: .zero) }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// `headerAccessory` sits at the trailing end of the header line (e.g. a warning).
    func addSection(_ title: String?, card: NSView, footer: NSView? = nil, headerAccessory: NSView? = nil) {
        if let last = stack.arrangedSubviews.last { stack.setCustomSpacing(22, after: last) }
        if let title {
            let header = NSView()
            header.translatesAutoresizingMaskIntoConstraints = false
            let label = PREFTextLabel(title, weight: .semibold)
            header.addSubview(label)
            var constraints = [
                header.widthAnchor.constraint(equalToConstant: PREFMetrics.cardWidth),
                label.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 4),
                label.topAnchor.constraint(equalTo: header.topAnchor),
                label.bottomAnchor.constraint(equalTo: header.bottomAnchor),
            ]
            if let headerAccessory {
                headerAccessory.translatesAutoresizingMaskIntoConstraints = false
                header.addSubview(headerAccessory)
                constraints += [
                    headerAccessory.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -4),
                    headerAccessory.firstBaselineAnchor.constraint(equalTo: label.firstBaselineAnchor),
                ]
            }
            NSLayoutConstraint.activate(constraints)
            stack.addArrangedSubview(header)
            stack.setCustomSpacing(8, after: header)
        }
        stack.addArrangedSubview(card)
        if let footer {
            stack.setCustomSpacing(8, after: card)
            let wrapper = NSView()
            wrapper.translatesAutoresizingMaskIntoConstraints = false
            footer.translatesAutoresizingMaskIntoConstraints = false
            wrapper.addSubview(footer)
            NSLayoutConstraint.activate([
                footer.leadingAnchor.constraint(equalTo: wrapper.leadingAnchor, constant: 4),
                footer.trailingAnchor.constraint(lessThanOrEqualTo: wrapper.trailingAnchor),
                footer.topAnchor.constraint(equalTo: wrapper.topAnchor),
                footer.bottomAnchor.constraint(equalTo: wrapper.bottomAnchor),
            ])
            stack.addArrangedSubview(wrapper)
        }
    }
}

/// Root view controller for one Preferences tab: hosts a `PREFPageView`
/// and reports its fitted size so the window resizes per tab.
class PREFPageViewController: NSViewController {
    let page = PREFPageView()

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: PREFMetrics.pageWidth, height: 400))
    }

    /// Call once all sections have been added.
    func finishPage() {
        view.addSubview(page)
        NSLayoutConstraint.activate([
            page.topAnchor.constraint(equalTo: view.topAnchor),
            page.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            page.bottomAnchor.constraint(lessThanOrEqualTo: view.bottomAnchor),
        ])
        page.layoutSubtreeIfNeeded()
        let size = NSSize(width: PREFMetrics.pageWidth, height: ceil(page.fittingSize.height))
        preferredContentSize = size
        view.setFrameSize(size)
    }
}

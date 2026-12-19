// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of KXUICommon `KXBubbleStyle`.
enum KXBubbleStyle: UInt {
    /// Container only; content is added by the caller.
    case custom = 0
    /// Plain text.
    case text = 1
    /// Text + link-style button.
    case textButton = 2
}

/// Port of `KXBubbleArrowDirection`.
enum KXBubbleArrowDirection: UInt {
    case none = 0
    case topLeft = 1
    case topRight = 2
    case bottomLeft = 3
    case bottomRight = 4
}

/// Port of `KXBubbleProtocol`.
@MainActor
protocol KXBubbleProtocol: AnyObject {
    var style: KXBubbleStyle { get set }
    var arrowDirection: KXBubbleArrowDirection { get set }
    var arrowOffset: CGFloat { get set }
    var isDarkModeSupported: Bool { get set }
    func setBubbleTitle(_ title: String?)
    func setBubbleButtonText(_ text: String, clickCallback: (() -> Void)?)
}

/// Port of `KXBubbleView`: 42pt-high tip bubble (KXPopupBubbleView background, 6×12 arrow,
/// 4pt radius, 1pt border) placed with Auto Layout. With `autoHide` it removes itself when the
/// mouse leaves.
class KXBubbleView: NSView, KXBubbleProtocol {
    static let bubbleHeight: CGFloat = 42

    var autoHide = true

    let bubbleBGView: KXPopupBubbleView = {
        let view = KXPopupBubbleView(frame: .zero)
        view.drawArrow = true
        view.arrowHeight = 6
        view.arrowWidth = 12
        view.cornerRadius = 4
        view.borderWidth = 1
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()

    private let titleLabel: NSTextField = {
        let label = NSTextField(frame: .zero)
        label.isEditable = false
        label.isBordered = false
        label.backgroundColor = .clear
        label.font = .systemFont(ofSize: 12)
        label.textColor = KXAppThemeHelper.getColor(.subTextDark)
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

    private lazy var button: NSButton = {
        let button = NSButton(frame: .zero)
        button.setButtonType(.momentaryPushIn)
        button.bezelStyle = .rounded
        button.target = self
        button.action = #selector(buttonClicked(_:))
        button.isEnabled = true
        button.isBordered = false
        button.wantsLayer = true
        button.layer?.backgroundColor = NSColor.clear.cgColor
        button.translatesAutoresizingMaskIntoConstraints = false
        return button
    }()

    private var title: String?
    private var buttonText: String?
    private var buttonClickCallback: (() -> Void)?

    private var selfConstraints: [NSLayoutConstraint] = []
    private var bgConstraints: [NSLayoutConstraint] = []
    private var styleConstraints: [NSLayoutConstraint] = []
    private var titleCenterY: NSLayoutConstraint?

    var style: KXBubbleStyle = .custom {
        didSet { applyStyle() }
    }

    var arrowDirection: KXBubbleArrowDirection = .none {
        didSet {
            switch arrowDirection {
            case .topLeft: bubbleBGView.direction = .topLeft
            case .topRight: bubbleBGView.direction = .topRight
            case .bottomLeft: bubbleBGView.direction = .bottomLeft
            case .bottomRight: bubbleBGView.direction = .bottomRight
            case .none: break
            }
        }
    }

    var arrowOffset: CGFloat = 0 {
        didSet { bubbleBGView.arrowDistance = Double(arrowOffset) }
    }

    var isDarkModeSupported = true {
        didSet { updateSubviewsColor() }
    }

    /// Port of `+bubbleWithStyle:arrowDirection:`.
    convenience init(style: KXBubbleStyle, arrowDirection: KXBubbleArrowDirection) {
        self.init(frame: .zero)
        self.style = style
        self.arrowDirection = arrowDirection
    }

    static func bubbleWithStyle(_ style: KXBubbleStyle, arrowDirection: KXBubbleArrowDirection) -> KXBubbleView {
        KXBubbleView(style: style, arrowDirection: arrowDirection)
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        addSubview(bubbleBGView)
        bgConstraints = [
            bubbleBGView.leadingAnchor.constraint(equalTo: leadingAnchor),
            bubbleBGView.trailingAnchor.constraint(equalTo: trailingAnchor),
            bubbleBGView.topAnchor.constraint(equalTo: topAnchor),
            bubbleBGView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ]
        NSLayoutConstraint.activate(bgConstraints)
        updateSubviewsColor()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func applyStyle() {
        NSLayoutConstraint.deactivate(styleConstraints)
        styleConstraints = []
        titleLabel.removeFromSuperview()
        button.removeFromSuperview()
        titleCenterY = nil
        switch style {
        case .custom:
            break
        case .text:
            addSubview(titleLabel)
            styleConstraints = [titleLabel.centerXAnchor.constraint(equalTo: centerXAnchor)]
        case .textButton:
            addSubview(titleLabel)
            addSubview(button)
            styleConstraints = [
                titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
                button.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor),
                button.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            ]
        }
        NSLayoutConstraint.activate(styleConstraints)
    }

    func setBubbleTitle(_ title: String?) {
        self.title = title
        titleLabel.stringValue = title ?? ""
    }

    func setBubbleButtonText(_ text: String, clickCallback: (() -> Void)?) {
        buttonText = text
        buttonClickCallback = clickCallback
        button.attributedTitle = NSAttributedString(string: text, attributes: buttonAttributes())
    }

    func showInView(_ inView: NSView, pointAtView: NSView) {
        showInView(inView, pointAtView: pointAtView, horizontalOffset: 0)
    }

    /// `pointAtView` must be a descendant of `inView`.
    func showInView(_ inView: NSView, pointAtView: NSView, horizontalOffset: CGFloat) {
        guard pointAtView.isDescendant(of: inView), superview !== inView else { return }
        removeFromSuperview()
        translatesAutoresizingMaskIntoConstraints = false
        inView.addSubview(self)

        var cs = [
            widthAnchor.constraint(equalToConstant: calculateViewWidth()),
            heightAnchor.constraint(equalTo: pointAtView.heightAnchor, constant: Self.bubbleHeight),
        ]
        if isArrowVerticalDirectionTop {
            cs.append(topAnchor.constraint(equalTo: pointAtView.topAnchor, constant: 2))
        } else {
            cs.append(bottomAnchor.constraint(equalTo: pointAtView.bottomAnchor, constant: -2))
        }
        if isArrowHorizontalAlignmentLeft {
            cs.append(leftAnchor.constraint(equalTo: pointAtView.centerXAnchor, constant: -arrowOffset + horizontalOffset))
        } else {
            cs.append(rightAnchor.constraint(equalTo: pointAtView.centerXAnchor, constant: arrowOffset + horizontalOffset))
        }
        remakeSelfConstraints(cs)
        updateLayout()
    }

    /// `position` is the top-left offset inside `inView`.
    func showInView(_ inView: NSView, atPosition position: CGPoint) {
        guard superview !== inView else { return }
        removeFromSuperview()
        translatesAutoresizingMaskIntoConstraints = false
        inView.addSubview(self)
        remakeSelfConstraints([
            widthAnchor.constraint(equalToConstant: calculateViewWidth()),
            heightAnchor.constraint(equalToConstant: Self.bubbleHeight),
            leftAnchor.constraint(equalTo: inView.leftAnchor, constant: position.x),
            topAnchor.constraint(equalTo: inView.topAnchor, constant: position.y),
        ])
        updateLayout()
    }

    func calculateViewSize() -> CGSize {
        CGSize(width: calculateViewWidth(), height: Self.bubbleHeight)
    }

    private func remakeSelfConstraints(_ cs: [NSLayoutConstraint]) {
        NSLayoutConstraint.deactivate(selfConstraints)
        selfConstraints = cs
        NSLayoutConstraint.activate(cs)
    }

    // MARK: mouse

    override func layout() {
        super.layout()
        updateTrackingAreas()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInActiveApp, .mouseMoved, .activeAlways, .activeInKeyWindow], owner: self, userInfo: nil))
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        if autoHide { removeFromSuperview() }
    }

    @objc private func buttonClicked(_ sender: Any?) {
        buttonClickCallback?()
    }

    // MARK: dark mode

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateSubviewsColor()
    }

    private func updateSubviewsColor() {
        bubbleBGView.backgroudColor = isDarkModeSupported && KXAppThemeHelper.isDarkMode()
            ? KXAppThemeHelper.getColor(.defaultBackground) : KXAppThemeHelper.getColor(.white)
        bubbleBGView.borderColor = KXAppThemeHelper.getColor(.border2, lightModeOnly: !isDarkModeSupported)
        titleLabel.textColor = KXAppThemeHelper.getColor(.subTextDark, lightModeOnly: !isDarkModeSupported)
    }

    // MARK: private

    private func buttonAttributes() -> [NSAttributedString.Key: Any] {
        [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: KXAppThemeHelper.getColor(.blueNormal)]
    }

    private var isArrowVerticalDirectionTop: Bool {
        arrowDirection == .topLeft || arrowDirection == .topRight
    }

    private var isArrowHorizontalAlignmentLeft: Bool {
        arrowDirection == .topLeft || arrowDirection == .bottomLeft
    }

    private func calculateViewWidth() -> CGFloat {
        let labelWidth = (title ?? "").size(withAttributes: [.font: titleLabel.font ?? NSFont.systemFont(ofSize: 12)]).width
        let buttonWidth = (buttonText ?? "").size(withAttributes: buttonAttributes()).width
        let margin: CGFloat = style == .textButton ? 28 : 20
        return labelWidth + buttonWidth + margin
    }

    private func updateLayout() {
        NSLayoutConstraint.deactivate(bgConstraints)
        bgConstraints = [
            bubbleBGView.leftAnchor.constraint(equalTo: leftAnchor),
            bubbleBGView.rightAnchor.constraint(equalTo: rightAnchor),
            bubbleBGView.heightAnchor.constraint(equalToConstant: Self.bubbleHeight),
            isArrowVerticalDirectionTop
                ? bubbleBGView.bottomAnchor.constraint(equalTo: bottomAnchor)
                : bubbleBGView.topAnchor.constraint(equalTo: topAnchor),
        ]
        NSLayoutConstraint.activate(bgConstraints)

        titleCenterY?.isActive = false
        titleCenterY = nil
        if titleLabel.superview === self {
            let half = CGFloat(bubbleBGView.arrowHeight) / 2
            let c = titleLabel.centerYAnchor.constraint(equalTo: bubbleBGView.centerYAnchor,
                                                        constant: isArrowVerticalDirectionTop ? half : -half)
            c.isActive = true
            titleCenterY = c
        }
    }
}

/// Port of `KXBubbleWindow`: an `KXBubbleView` in its own borderless window (for tips that
/// must float outside the parent window, e.g. from the status bar monitor).
class KXBubbleWindow: NSWindowController, KXBubbleProtocol {
    let bubbleView: KXBubbleView = {
        let view = KXBubbleView(style: .custom, arrowDirection: .topLeft)
        view.autoHide = false
        return view
    }()

    var style: KXBubbleStyle = .custom { didSet { bubbleView.style = style } }
    var arrowDirection: KXBubbleArrowDirection = .none { didSet { bubbleView.arrowDirection = arrowDirection } }
    var arrowOffset: CGFloat = 0 { didSet { bubbleView.arrowOffset = arrowOffset } }
    var isDarkModeSupported = false { didSet { bubbleView.isDarkModeSupported = isDarkModeSupported } }

    init() {
        let window = NSWindow(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.level = .mainMenu
        window.backgroundColor = .clear
        window.isReleasedWhenClosed = false
        super.init(window: window)
    }

    convenience init(style: KXBubbleStyle, arrowDirection: KXBubbleArrowDirection) {
        self.init()
        self.style = style
        self.arrowDirection = arrowDirection
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func setBubbleTitle(_ title: String?) { bubbleView.setBubbleTitle(title) }

    func setBubbleButtonText(_ text: String, clickCallback: (() -> Void)?) {
        bubbleView.setBubbleButtonText(text, clickCallback: clickCallback)
    }

    func showAndPointAtView(_ pointAtView: NSView) {
        showAndPointAtView(pointAtView, verticalOffset: 0)
    }

    /// Bottom-center of the bubble is placed at the top-center of `pointAtView` (+ offset).
    func showAndPointAtView(_ pointAtView: NSView, verticalOffset: CGFloat) {
        guard let window = pointAtView.window else { return }
        let inWindow = pointAtView.convert(pointAtView.bounds, to: nil)
        let onScreen = window.convertToScreen(inWindow)
        let size = bubbleView.calculateViewSize()
        showAtPosition(CGPoint(x: onScreen.midX - size.width / 2, y: onScreen.maxY + verticalOffset))
    }

    func showAtPosition(_ position: CGPoint) {
        let size = bubbleView.calculateViewSize()
        window?.setFrame(NSRect(origin: position, size: size), display: false)
        window?.orderFront(nil)
        if let content = window?.contentView {
            bubbleView.showInView(content, atPosition: .zero)
        }
    }

    func hide() {
        window?.orderOut(nil)
    }
}

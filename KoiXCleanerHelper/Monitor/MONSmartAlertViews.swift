// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import QuartzCore

extension MONSmartAlert.Kind {
    var title: String {
        switch self {
        case .disk: return MONL("磁盘空间提醒")
        case .memory: return MONL("内存压力提醒")
        case .temperature: return MONL("高温提醒")
        case .download: return MONL("大文件下载提醒")
        }
    }

    var symbol: String {
        switch self {
        case .disk: return "internaldrive"
        case .memory: return "memorychip"
        case .temperature: return "thermometer.medium"
        case .download: return "arrow.down.circle"
        }
    }

    /// When the alert fires, shown as the card's tooltip.
    var hint: String {
        switch self {
        case .disk: return MONL("启动磁盘可用空间低于 10 GB 时提醒")
        case .memory: return MONL("系统内存压力升高时提醒")
        case .temperature: return MONL("CPU 温度持续 2 分钟不低于 95°C 时提醒")
        case .download: return MONL("「下载」文件夹出现 1 GB 以上的文件时提醒")
        }
    }
}

/// One smart alert card: symbol and title on top, state and switch below.
/// Clicking the card flips the switch, or opens the notification settings when the switch is
/// on but notifications are not allowed.
final class MONSmartAlertCardView: NSView {
    let kind: MONSmartAlert.Kind

    private let iconView: KXSymbolView
    private let titleLabel: NSTextField
    private let subtitleLabel: NSTextField
    private let switchButton = MONAccentSwitch()
    private var hovered = false
    private var tracking: NSTrackingArea?

    init(kind: MONSmartAlert.Kind) {
        self.kind = kind
        iconView = KXSymbolView(kind.symbol, size: 13, weight: .medium)
        titleLabel = NSTextField(labelWithString: kind.title)
        subtitleLabel = NSTextField(labelWithString: "")
        super.init(frame: .zero)
        toolTip = kind.hint

        titleLabel.font = .systemFont(ofSize: 12, weight: .medium)
        titleLabel.textColor = .labelColor
        titleLabel.lineBreakMode = .byTruncatingTail
        subtitleLabel.font = .systemFont(ofSize: 11)
        subtitleLabel.lineBreakMode = .byTruncatingTail
        switchButton.target = self
        switchButton.action = #selector(switchToggled(_:))

        monAdd(iconView)
        monAdd(titleLabel)
        monAdd(subtitleLabel)
        monAdd(switchButton)
        MONActivate([
            iconView.centerXAnchor.constraint(equalTo: leftAnchor, constant: 21),
            iconView.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 11),
            titleLabel.leftAnchor.constraint(equalTo: leftAnchor, constant: 34),
            titleLabel.rightAnchor.constraint(lessThanOrEqualTo: rightAnchor, constant: -8),
            subtitleLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -11),
            subtitleLabel.leftAnchor.constraint(equalTo: leftAnchor, constant: 12),
            subtitleLabel.rightAnchor.constraint(lessThanOrEqualTo: switchButton.leftAnchor, constant: -6),
            switchButton.centerYAnchor.constraint(equalTo: subtitleLabel.centerYAnchor),
            switchButton.rightAnchor.constraint(equalTo: rightAnchor, constant: -10),
        ])
        NotificationCenter.default.addObserver(self, selector: #selector(stateChanged(_:)),
                                               name: MONSmartAlert.stateChanged, object: nil)
        updateUI()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func updateUI() {
        let alert = MONSmartAlert.shared
        let on = alert.isEnabled(kind)
        let blocked = on && alert.authorization == .denied
        switchButton.isOn = on
        iconView.symbolColor = blocked ? .systemOrange : (on ? .controlAccentColor : .secondaryLabelColor)
        if blocked {
            subtitleLabel.stringValue = MONL("通知未开启")
            subtitleLabel.textColor = .systemOrange
        } else {
            subtitleLabel.stringValue = on ? MONL("监控中") : MONL("未开启")
            subtitleLabel.textColor = .secondaryLabelColor
        }
        toolTip = blocked ? MONL("点击前往系统设置，允许 KoiX Cleaner 状态栏发送通知") : kind.hint
    }

    @objc private func stateChanged(_ note: Notification) { updateUI() }

    @objc private func switchToggled(_ sender: MONAccentSwitch) {
        MONSmartAlert.shared.setEnabled(kind, sender.isOn)
    }

    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point) else { return }
        let alert = MONSmartAlert.shared
        if alert.isEnabled(kind), alert.authorization == .denied {
            NotificationCenter.default.post(name: HelperConst.popoverDismiss, object: nil)
            alert.openNotificationSettings()
        } else {
            alert.setEnabled(kind, !alert.isEnabled(kind))
        }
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

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.labelColor.withAlphaComponent(hovered ? 0.075 : 0.05).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10).fill()
    }
}

/// A small switch that always draws its "on" track in the accent color.
/// `NSSwitch` turns gray whenever its window is not key, which happens in the
/// menu bar popover most of the time, so an enabled alert looked switched off.
final class MONAccentSwitch: NSControl {
    private static let trackSize = NSSize(width: 36, height: 16)
    private static let knobInset: CGFloat = 1.5

    var isOn = false {
        didSet {
            guard oldValue != isOn else { return }
            let target: CGFloat = isOn ? 1 : 0
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.15
                self.animator().progress = target
            }
            setAccessibilityValue(isOn)
        }
    }

    /// 0 = off, 1 = on; animated.
    @objc dynamic var progress: CGFloat = 0 { didSet { needsDisplay = true } }
    private var pressed = false { didSet { needsDisplay = true } }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(true)
        setAccessibilityRole(.checkBox)
        setAccessibilitySubrole(.switch)
        setAccessibilityValue(false)
        NotificationCenter.default.addObserver(self, selector: #selector(systemColorsChanged(_:)),
                                               name: NSColor.systemColorsDidChangeNotification, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override class func defaultAnimation(forKey key: NSAnimatablePropertyKey) -> Any? {
        key == "progress" ? CABasicAnimation() : super.defaultAnimation(forKey: key)
    }

    override var intrinsicContentSize: NSSize { Self.trackSize }

    /// Toggle on the first click even though the popover window is not key.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        pressed = true
    }

    override func mouseUp(with event: NSEvent) {
        guard isEnabled, pressed else { return }
        pressed = false
        guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        toggle()
    }

    override func accessibilityPerformPress() -> Bool {
        guard isEnabled else { return false }
        toggle()
        return true
    }

    private func toggle() {
        isOn.toggle()
        sendAction(action, to: target)
    }

    @objc private func systemColorsChanged(_ note: Notification) { needsDisplay = true }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let size = Self.trackSize
        let track = NSRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2,
                           width: size.width, height: size.height)
        let radius = track.height / 2
        let trackPath = NSBezierPath(roundedRect: track, xRadius: radius, yRadius: radius)

        // Off track, then the accent fading in on top of it.
        NSColor.labelColor.withAlphaComponent(pressed ? 0.2 : 0.12).setFill()
        trackPath.fill()
        if progress > 0 {
            NSColor.controlAccentColor.withAlphaComponent(progress).setFill()
            trackPath.fill()
        }

        let diameter = track.height - Self.knobInset * 2
        let travel = track.width - Self.knobInset * 2 - diameter
        let knob = NSRect(x: track.minX + Self.knobInset + travel * progress, y: track.minY + Self.knobInset,
                          width: diameter, height: diameter)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.25)
        shadow.shadowBlurRadius = 1.5
        shadow.shadowOffset = NSSize(width: 0, height: -0.5)
        shadow.set()
        NSColor.white.setFill()
        NSBezierPath(ovalIn: knob).fill()
        NSGraphicsContext.restoreGraphicsState()

        if !isEnabled {
            NSColor.windowBackgroundColor.withAlphaComponent(0.5).setFill()
            trackPath.fill()
        }
    }
}

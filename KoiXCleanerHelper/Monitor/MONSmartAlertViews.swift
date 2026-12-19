// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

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
    private let switchButton = NSSwitch()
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
        switchButton.controlSize = .mini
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
        switchButton.state = on ? .on : .off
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

    @objc private func switchToggled(_ sender: NSSwitch) {
        MONSmartAlert.shared.setEnabled(kind, sender.state == .on)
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

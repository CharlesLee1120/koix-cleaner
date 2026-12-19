// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// What the popover needs from the privacy protection (Owl) module.
///
/// The protection engine (OWLManager, started by OWLWatcher) still runs in the monitor, so the switch
/// states and the "一键开启" guide state come from it, but the privacy window lives in the main
/// app: clicks open it there, with the switch the user flipped in the notification's userInfo
/// ("action": video/audio/screen/automatic/oneClick, "on": Bool); the main app toggles it through
/// OWLWindowController's onClickVideo/oneClick, which also asks for the needed permissions.
@MainActor
enum MONOwlBridge {
    enum Kind: String {
        case video, audio, screen, automatic
    }

    static func isWatching(_ kind: Kind) -> Bool {
        let owl = OWLManager.shared
        switch kind {
        case .video: return owl.isWatchVideo
        case .audio: return owl.isWatchAudio
        case .screen: return owl.isWatchScreen
        case .automatic: return owl.isWatchAutomatic
        }
    }

    static var oneClickGuideViewClosed: Bool {
        get { OWLManager.shared.oneClickGuideViewClosed }
        set { OWLManager.shared.oneClickGuideViewClosed = newValue }
    }

    static var oneClickGuideViewClicked: Bool {
        get { OWLManager.shared.oneClickGuideViewClicked }
        set { OWLManager.shared.oneClickGuideViewClicked = newValue }
    }

    static var guideViewShowType: OWLShowGuideViewType { OWLManager.shared.guideViewShowType() }

    /// Opens the Owl window in the main app; `action` (with `on`) asks it to flip a switch.
    static func showOwl(action: String? = nil, on: Bool? = nil) {
        var info: [String: Any] = [:]
        if let action { info["action"] = action }
        if let on { info["on"] = on }
        MONMainApp.showOwl(userInfo: info.isEmpty ? nil : info)
    }
}

/// One privacy card: symbol and title on top, state and switch below; clicking the card opens the window.
final class MONPPSmallComponentView: NSView {
    var onClickBackgroundHandler: (() -> Void)?
    var onClickSwitchHandler: ((Bool) -> Void)?

    private let type: MONOwlBridge.Kind
    private let iconView: KXSymbolView
    private let titleLabel: NSTextField
    private let subtitleLabel: NSTextField
    private let switchButton = NSSwitch()
    private var hovered = false
    private var tracking: NSTrackingArea?

    init(type: MONOwlBridge.Kind, title: String, symbol: String) {
        self.type = type
        iconView = KXSymbolView(symbol, size: 13, weight: .medium)
        titleLabel = NSTextField(labelWithString: title)
        subtitleLabel = NSTextField(labelWithString: "")
        super.init(frame: .zero)

        titleLabel.font = .systemFont(ofSize: 12, weight: .medium)
        titleLabel.textColor = .labelColor
        titleLabel.lineBreakMode = .byTruncatingTail
        subtitleLabel.font = .systemFont(ofSize: 11)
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
            switchButton.centerYAnchor.constraint(equalTo: subtitleLabel.centerYAnchor),
            switchButton.rightAnchor.constraint(equalTo: rightAnchor, constant: -10),
        ])
        updateUI()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func updateUI() {
        updateUI(withState: MONOwlBridge.isWatching(type))
    }

    private func updateUI(withState on: Bool) {
        switchButton.state = on ? .on : .off
        iconView.symbolColor = on ? .controlAccentColor : .secondaryLabelColor
        subtitleLabel.stringValue = on ? MONL("监控中") : MONL("未开启")
        subtitleLabel.textColor = on ? .secondaryLabelColor : .systemOrange
    }

    @objc private func switchToggled(_ sender: NSSwitch) {
        onClickSwitchHandler?(sender.state == .on)
    }

    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point) else { return }
        onClickBackgroundHandler?()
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

/// The "一键开启" banner above the privacy cards: soft orange, shield symbol, action and close.
final class MONPPOneClickGuideView: NSView {
    var oneClickBlock: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        let english = !KXLanguage.isChinese
        let special = MONOwlBridge.guideViewShowType == .special

        let bgView = KXFillView(NSColor.systemOrange.withAlphaComponent(0.12), radius: 10)
        let tipImageView = KXSymbolView("shield.lefthalf.filled", size: 13, weight: .medium, color: .systemOrange)

        let tipTF = NSTextField(wrappingLabelWithString: special ? MONL("新增自动操作提示，监控电脑不明使用")
                                                                 : MONL("升级守护，全场景保护设备隐私"))
        tipTF.font = .systemFont(ofSize: 12)
        tipTF.textColor = .labelColor
        tipTF.isSelectable = false
        tipTF.maximumNumberOfLines = english ? 2 : 1

        let oneClickButton = KXTextLinkButton(special ? MONL("开启") : MONL("一键开启"),
                                              target: self, action: #selector(oneClickButtonClicked(_:)))
        let closeButton = KXIconButton(symbol: "xmark", label: MONL("关闭"), target: self, action: #selector(closeButtonClicked(_:)))
        closeButton.symbolSize = 10

        monAdd(bgView)
        monAdd(tipImageView)
        monAdd(tipTF)
        monAdd(oneClickButton)
        monAdd(closeButton)
        MONActivate([
            bgView.leftAnchor.constraint(equalTo: leftAnchor),
            bgView.rightAnchor.constraint(equalTo: rightAnchor),
            bgView.topAnchor.constraint(equalTo: topAnchor),
            bgView.bottomAnchor.constraint(equalTo: bottomAnchor),
            tipImageView.centerXAnchor.constraint(equalTo: leftAnchor, constant: 20),
            tipImageView.centerYAnchor.constraint(equalTo: centerYAnchor),
            tipTF.leftAnchor.constraint(equalTo: leftAnchor, constant: 34),
            tipTF.centerYAnchor.constraint(equalTo: centerYAnchor),
            tipTF.rightAnchor.constraint(lessThanOrEqualTo: oneClickButton.leftAnchor, constant: -8),
            closeButton.rightAnchor.constraint(equalTo: rightAnchor, constant: -6),
            closeButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: 22),
            closeButton.heightAnchor.constraint(equalToConstant: 22),
            oneClickButton.rightAnchor.constraint(equalTo: closeButton.leftAnchor, constant: -4),
            oneClickButton.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        tipTF.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    @objc private func oneClickButtonClicked(_ sender: Any?) {
        isHidden = true
        oneClickBlock?()
    }

    @objc private func closeButtonClicked(_ sender: Any?) {
        MONOwlBridge.oneClickGuideViewClosed = true
        isHidden = true
    }
}

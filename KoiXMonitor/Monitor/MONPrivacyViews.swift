// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import QuartzCore

/// What the popover needs from the privacy protection (Owl) module.
///
/// In the original the monitor hosted Owl2Manager / OwlWindowController in-process. Here the
/// protection engine (OWLManager, started by OWLWatcher) still runs in the monitor, so the switch
/// states and the "一键开启" guide state come from it, but the privacy window lives in the main
/// app: clicks open it there, with the switch the user flipped in the notification's userInfo
/// ("action": video/audio/screen/automatic/oneClick, "on": Bool) — the original toggled through
/// OwlWindowController's onClickVideo:/oneClick, which also asks for the needed permissions.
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

    /// Port of -[Owl2Manager guideViewShowType].
    static var guideViewShowType: OWLShowGuideViewType { OWLManager.shared.guideViewShowType() }

    /// Opens the Owl window in the main app; `action` (with `on`) asks it to flip a switch.
    static func showOwl(action: String? = nil, on: Bool? = nil) {
        var info: [String: Any] = [:]
        if let action { info["action"] = action }
        if let on { info["on"] = on }
        MONMainApp.showOwl(userInfo: info.isEmpty ? nil : info)
    }
}

/// Port of KXPPSmallComponentView: one 150 x 62 privacy card (icon, title, state, switch).
final class MONPPSmallComponentView: NSView {
    var onClickBackgroundHandler: (() -> Void)?
    var onClickSwitchHandler: ((Bool) -> Void)?

    private let type: MONOwlBridge.Kind
    private let enableImage: NSImage?
    private let disableImage: NSImage?
    private let iconView = NSImageView()
    private let titleLabel: NSTextField
    private let subtitleLabel: NSTextField
    private let switchButton = COSwitch(frame: NSRect(x: 0, y: 0, width: 30, height: 14))

    init(type: MONOwlBridge.Kind, title: String, enableImage: NSImage?, disableImage: NSImage?) {
        self.type = type
        self.enableImage = enableImage
        self.disableImage = disableImage
        titleLabel = KXViewHelper.createNormalLabel(12, fontColor: KXAppThemeHelper.getTitleColor())
        subtitleLabel = KXViewHelper.createNormalLabel(12, fontColor: KXAppThemeHelper.getTitleColor())
        super.init(frame: .zero)

        wantsLayer = true
        layer?.cornerRadius = 4
        layer?.borderWidth = 1
        updateBackgroundBorderColor()

        iconView.imageScaling = .scaleProportionallyUpOrDown
        titleLabel.alignment = .left
        titleLabel.stringValue = title
        titleLabel.maximumNumberOfLines = 1
        subtitleLabel.stringValue = title
        subtitleLabel.maximumNumberOfLines = 1
        switchButton.offFillColor = KXAppThemeHelper.getFixedMainBgColor()
        switchButton.onValueChanged = { [weak self] button in
            self?.onClickSwitchHandler?(button.on)
        }

        monAdd(iconView)
        monAdd(titleLabel)
        monAdd(subtitleLabel)
        monAdd(switchButton)
        MONActivate([
            iconView.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            iconView.leftAnchor.constraint(equalTo: leftAnchor, constant: 10),
            iconView.widthAnchor.constraint(equalToConstant: 16),
            iconView.heightAnchor.constraint(equalToConstant: 16),
            titleLabel.centerYAnchor.constraint(equalTo: iconView.centerYAnchor),
            titleLabel.leftAnchor.constraint(equalTo: iconView.rightAnchor, constant: 10),
            titleLabel.widthAnchor.constraint(equalToConstant: 120),
            subtitleLabel.topAnchor.constraint(equalTo: iconView.bottomAnchor, constant: 10),
            subtitleLabel.leftAnchor.constraint(equalTo: iconView.leftAnchor),
            subtitleLabel.widthAnchor.constraint(equalToConstant: 100),
            switchButton.centerYAnchor.constraint(equalTo: subtitleLabel.centerYAnchor),
            switchButton.rightAnchor.constraint(equalTo: rightAnchor, constant: -11),
            switchButton.widthAnchor.constraint(equalToConstant: 30),
            switchButton.heightAnchor.constraint(equalToConstant: 14),
        ])
        updateUI()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func updateUI() {
        updateUI(withState: MONOwlBridge.isWatching(type))
    }

    private func updateUI(withState on: Bool) {
        switchButton.updateSwitchState(on)
        iconView.image = on ? enableImage : disableImage
        subtitleLabel.stringValue = on ? MONL("监控中") : MONL("未开启")
        subtitleLabel.textColor = NSColor(hex: on ? 0x94979B : 0xFFAA00)
    }

    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point) else { return }
        onClickBackgroundHandler?()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        switchButton.offFillColor = KXAppThemeHelper.getFixedMainBgColor()
        updateBackgroundBorderColor()
    }

    private func updateBackgroundBorderColor() {
        layer?.borderColor = KXAppThemeHelper.isDarkMode()
            ? NSColor(hex: 0x9A9A9A, alpha: 0.2).cgColor
            : NSColor(hex: 0xF6F6F6).cgColor
    }
}

/// Port of KXPPOneClickGuideBgView: orange horizontal gradient.
private final class MONPPOneClickGuideBgView: NSView {
    private lazy var gradientLayer: CAGradientLayer = {
        let layer = CAGradientLayer()
        layer.colors = [NSColor(hex: 0xFF9900, alpha: 0.8).cgColor, NSColor(hex: 0xFF9900, alpha: 0.4).cgColor]
        layer.startPoint = CGPoint(x: 0, y: 0.5)
        layer.endPoint = CGPoint(x: 1, y: 0.5)
        return layer
    }()

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        if gradientLayer.superlayer == nil { layer?.addSublayer(gradientLayer) }
    }

    override func layout() {
        super.layout()
        gradientLayer.frame = bounds
    }
}

/// Port of KXPPOneClickGuideView: the "一键开启" banner above the privacy cards.
final class MONPPOneClickGuideView: NSView {
    var oneClickBlock: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        let english = !KXLanguage.isChinese
        let special = MONOwlBridge.guideViewShowType == .special

        let bgView = MONPPOneClickGuideBgView()
        bgView.wantsLayer = true
        bgView.layer?.opacity = 0.2
        bgView.layer?.cornerRadius = 8
        bgView.layer?.masksToBounds = true

        let tipImageView = NSImageView()
        tipImageView.image = NSImage(named: "KX_warn_icon")
        tipImageView.imageScaling = .scaleProportionallyUpOrDown

        let tipTF = KXViewHelper.createNormalLabel(12, fontColor: KXAppThemeHelper.getTitleColor())
        tipTF.stringValue = special ? MONL("新增自动操作提示，监控电脑不明使用") : MONL("升级守护，全场景保护设备隐私")
        tipTF.maximumNumberOfLines = english ? 2 : 1

        let oneClickButton = KXTitleButton(frame: NSRect(x: 0, y: 0, width: 48, height: 16))
        oneClickButton.bezelStyle = .push
        oneClickButton.isBordered = false
        let title = special ? MONL("开启") : MONL("一键开启")
        oneClickButton.attributedTitle = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: .regular),
            .foregroundColor: NSColor(hex: 0x1A83F7),
        ])
        oneClickButton.target = self
        oneClickButton.action = #selector(oneClickButtonClicked(_:))

        let closeButton = KXImageButton(frame: NSRect(x: 0, y: 0, width: 27, height: 16))
        closeButton.isBordered = false
        closeButton.bezelStyle = .push
        closeButton.image = NSImage(named: "KX_close_icon")
        closeButton.imageScaling = .scaleNone
        closeButton.target = self
        closeButton.action = #selector(closeButtonClicked(_:))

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
            tipImageView.leftAnchor.constraint(equalTo: leftAnchor, constant: 10),
            tipImageView.centerYAnchor.constraint(equalTo: centerYAnchor),
            tipTF.leftAnchor.constraint(equalTo: tipImageView.rightAnchor, constant: 8),
            tipTF.centerYAnchor.constraint(equalTo: centerYAnchor),
            tipTF.widthAnchor.constraint(equalToConstant: 210),
            closeButton.rightAnchor.constraint(equalTo: rightAnchor),
            closeButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: 24),
            closeButton.heightAnchor.constraint(equalToConstant: 16),
            oneClickButton.rightAnchor.constraint(equalTo: closeButton.leftAnchor, constant: -2),
            oneClickButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            oneClickButton.widthAnchor.constraint(equalToConstant: english ? 52 : 50),
            oneClickButton.heightAnchor.constraint(equalToConstant: 16),
        ])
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

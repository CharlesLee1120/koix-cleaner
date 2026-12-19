// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of KXHoverButton: borderless link button with the pointing-hand cursor.
private final class MONHoverButton: NSButton {
    private var hoverArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if hoverArea == nil {
            hoverArea = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeAlways, .mouseEnteredAndExited],
                                       owner: self, userInfo: nil)
        }
        if let hoverArea, !trackingAreas.contains(hoverArea) { addTrackingArea(hoverArea) }
    }

    override func mouseEntered(with event: NSEvent) { NSCursor.pointingHand.set() }
    override func mouseExited(with event: NSEvent) { NSCursor.arrow.set() }
}

/// Port of KXAboutWindow as shown from the popover's settings menu ("关于 KoiX Cleaner"), 360 x 270.
final class MONAboutWindowController: NSWindowController {
    private static let grayColor = NSColor(hex: 0x989A9E)

    init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 360, height: 270),
                              styleMask: [.titled, .closable], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        build(window)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private var versionTimeString: String {
        if let saved = UserDefaults.standard.string(forKey: "kKoiXCleaner_Version_Time"), !saved.isEmpty { return saved }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy"
        return formatter.string(from: Date())
    }

    private func linkButton(_ key: String, action: Selector) -> MONHoverButton {
        let button = MONHoverButton()
        button.target = self
        button.action = action
        button.font = .systemFont(ofSize: 12)
        button.attributedTitle = NSAttributedString(string: MONL(key), attributes: [
            .foregroundColor: Self.grayColor, .font: NSFont.systemFont(ofSize: 12),
        ])
        button.isBordered = false
        button.imagePosition = .imageLeft
        return button
    }

    private func label(_ text: String, size: CGFloat, bold: Bool = false, color: NSColor) -> NSTextField {
        let label = NSTextField.labelWithStringCompat(text)
        label.font = bold ? .boldSystemFont(ofSize: size) : .systemFont(ofSize: size)
        label.textColor = color
        return label
    }

    private func build(_ window: NSWindow) {
        window.backgroundColor = KXAppThemeHelper.getMainBgColor()
        window.title = MONL("关于 KoiX Cleaner")
        guard let content = window.contentView else { return }

        let icon = NSImageView(frame: NSRect(x: 0, y: 0, width: 10, height: 10))
        icon.image = NSImage(named: "new_app_icon")
        content.monAdd(icon)
        let name = label(MONL("KoiX Cleaner"), size: 16, bold: true, color: KXAppThemeHelper.getTitleColor())
        content.monAdd(name)
        let info = Bundle.main.infoDictionary ?? [:]
        let version = "\(info["CFBundleShortVersionString"] as? String ?? "")(\(info["CFBundleVersion"] as? String ?? ""))"
        let versionLabel = label(version, size: 12, color: Self.grayColor)
        content.monAdd(versionLabel)
        let service = linkButton("服务协议", action: #selector(serviceAgreeBtn))
        content.monAdd(service)
        let lineOne = NSImageView()
        lineOne.image = NSImage(named: "Line_about")
        content.monAdd(lineOne)
        let lineTwo = NSImageView()
        lineTwo.image = NSImage(named: "Line_about")
        content.monAdd(lineTwo)
        let website = linkButton("官网网站", action: #selector(websiteBtn))
        content.monAdd(website)
        let privacy = linkButton("隐私政策", action: #selector(privacyPolicyBtn))
        content.monAdd(privacy)
        let company = label("KoiX Cleaner 版权所有", size: 11, color: Self.grayColor)
        content.monAdd(company)
        company.isHidden = !KXLanguage.isChinese
        let copyright = label("Copyright © \(versionTimeString) KoiX Cleaner. All Rights Reserved", size: 11, color: Self.grayColor)
        content.monAdd(copyright)

        let serviceOffset: CGFloat = KXLanguage.isChinese ? 0 : 16
        MONActivate([
            icon.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            icon.topAnchor.constraint(equalTo: content.topAnchor, constant: 25),
            icon.heightAnchor.constraint(equalToConstant: 85),
            icon.widthAnchor.constraint(equalToConstant: 85),
            name.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            name.topAnchor.constraint(equalTo: icon.bottomAnchor, constant: 12),
            versionLabel.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            versionLabel.topAnchor.constraint(equalTo: name.bottomAnchor, constant: 5),
            service.centerXAnchor.constraint(equalTo: content.centerXAnchor, constant: -serviceOffset),
            service.topAnchor.constraint(equalTo: versionLabel.bottomAnchor, constant: 17),
            service.heightAnchor.constraint(equalToConstant: 17),
            lineOne.centerYAnchor.constraint(equalTo: service.centerYAnchor),
            lineOne.trailingAnchor.constraint(equalTo: service.leadingAnchor, constant: -12),
            lineOne.heightAnchor.constraint(equalToConstant: 13),
            lineTwo.centerYAnchor.constraint(equalTo: service.centerYAnchor),
            lineTwo.leadingAnchor.constraint(equalTo: service.trailingAnchor, constant: 12),
            lineTwo.heightAnchor.constraint(equalToConstant: 13),
            website.centerYAnchor.constraint(equalTo: service.centerYAnchor),
            website.trailingAnchor.constraint(equalTo: lineOne.leadingAnchor, constant: -12),
            privacy.centerYAnchor.constraint(equalTo: service.centerYAnchor),
            privacy.leadingAnchor.constraint(equalTo: lineTwo.trailingAnchor, constant: 12),
            company.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            company.topAnchor.constraint(equalTo: service.bottomAnchor, constant: 11),
            copyright.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            copyright.topAnchor.constraint(equalTo: company.bottomAnchor, constant: 5),
        ])
    }

    @objc private func serviceAgreeBtn() {
        if let url = URL(string: MONConst.serviceLicenseLink) { NSWorkspace.shared.open(url) }
    }

    @objc private func websiteBtn() {
        if let url = URL(string: MONConst.officialWebsite) { NSWorkspace.shared.open(url) }
    }

    @objc private func privacyPolicyBtn() {
        if let url = URL(string: MONConst.privacyLicenseLink) { NSWorkspace.shared.open(url) }
    }
}

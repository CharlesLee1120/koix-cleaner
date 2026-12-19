// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of KXHoverButton: a borderless link button showing the pointing-hand cursor on hover.
final class KXAboutHoverButton: NSButton {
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

/// Port of KXAboutWindow (360 x 270 about panel) wrapped in a single-instance window controller.
final class KXAboutWindowController: NSWindowController {
    private static var instance: KXAboutWindowController?

    /// Shows the about window (creating it once and centering it the first time).
    static func show() {
        if instance == nil {
            let controller = KXAboutWindowController()
            controller.window?.center()
            instance = controller
        }
        NSApp.activate(ignoringOtherApps: true)
        instance?.showWindow(nil)
        instance?.window?.makeKeyAndOrderFront(nil)
    }

    private static let grayColor = NSColor(hex: 0x989A9E)

    private init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 360, height: 270),
                              styleMask: [.titled, .closable], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        Self.build(window)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private static var versionTimeString: String {
        if let saved = UserDefaults.standard.string(forKey: "kKoiXCleaner_Version_Time"), !saved.isEmpty { return saved }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy"
        return formatter.string(from: Date())
    }

    private static func linkButton(_ key: String, action: Selector) -> KXAboutHoverButton {
        let button = KXAboutHoverButton()
        button.target = self
        button.action = action
        button.font = .systemFont(ofSize: 12)
        button.attributedTitle = NSAttributedString(string: KXL(key, "Main"),
                                                    attributes: [.foregroundColor: grayColor, .font: NSFont.systemFont(ofSize: 12)])
        button.isBordered = false
        button.imagePosition = .imageLeft
        button.translatesAutoresizingMaskIntoConstraints = false
        return button
    }

    private static func label(_ text: String, size: CGFloat, bold: Bool = false, color: NSColor) -> NSTextField {
        let label = NSTextField.labelWithStringCompat(text)
        label.font = bold ? .boldSystemFont(ofSize: size) : .systemFont(ofSize: size)
        label.textColor = color
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }

    // swiftlint:disable:next function_body_length
    private static func build(_ window: NSWindow) {
        window.backgroundColor = KXAppThemeHelper.getMainBgColor()
        window.title = KXL("关于 KoiX Cleaner", "Main")
        guard let content = window.contentView else { return }

        let icon = NSImageView(frame: NSRect(x: 0, y: 0, width: 10, height: 10))
        icon.image = NSImage(named: "new_app_icon")
        icon.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(icon)

        let name = label(KXL("KoiX Cleaner", "Main"), size: 16, bold: true, color: KXAppThemeHelper.getTitleColor())
        content.addSubview(name)

        let info = Bundle.main.infoDictionary ?? [:]
        let version = "\(info["CFBundleShortVersionString"] as? String ?? "")(\(info["CFBundleVersion"] as? String ?? ""))"
        let versionLabel = label(version, size: 12, color: grayColor)
        content.addSubview(versionLabel)

        let service = linkButton("服务协议", action: #selector(serviceAgreeBtn))
        content.addSubview(service)
        let lineOne = NSImageView()
        lineOne.image = NSImage(named: "Line_about")
        lineOne.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(lineOne)
        let lineTwo = NSImageView()
        lineTwo.image = NSImage(named: "Line_about")
        lineTwo.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(lineTwo)
        let website = linkButton("官网网站", action: #selector(websiteBtn))
        content.addSubview(website)
        let privacy = linkButton("隐私政策", action: #selector(privacyPolicyBtn))
        content.addSubview(privacy)

        let company = label("KoiX Cleaner 版权所有", size: 11, color: grayColor)
        content.addSubview(company)
        company.isHidden = !KXLanguage.isChinese
        let copyright = label("Copyright © \(versionTimeString) KoiX Cleaner. All Rights Reserved", size: 11, color: grayColor)
        content.addSubview(copyright)

        let serviceOffset: CGFloat = KXLanguage.isChinese ? 0 : 16 // original NSInteger truncation of 16.5
        NSLayoutConstraint.activate([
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

    @objc private static func serviceAgreeBtn() {
        NSWorkspace.shared.open(KXConstants.homepageURL.appendingPathComponent("blob/master/LICENSE.txt"))
    }

    @objc private static func websiteBtn() {
        NSWorkspace.shared.open(KXConstants.homepageURL)
    }

    @objc private static func privacyPolicyBtn() {
        if let url = URL(string: KXConstants.homepageURL.absoluteString + "#readme") {
            NSWorkspace.shared.open(url)
        }
    }
}

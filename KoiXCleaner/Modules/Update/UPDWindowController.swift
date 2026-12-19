// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// The one update window: mirrors `UPDUpdater.shared.state`.
@MainActor
final class UPDWindowController: NSWindowController, NSWindowDelegate {
    private static var instance: UPDWindowController?
    private static let contentWidth: CGFloat = 440

    static func show() {
        let controller: UPDWindowController
        if let instance {
            controller = instance
        } else {
            controller = UPDWindowController()
            instance = controller
        }
        if controller.window?.isVisible != true { controller.window?.center() }
        controller.render(UPDUpdater.shared.state)
        NSApp.activate(ignoringOtherApps: true)
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
    }

    private let root = NSStackView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let detailLabel = NSTextField(wrappingLabelWithString: "")
    private let notesScroll = NSTextView.scrollableTextView()
    private let progress = NSProgressIndicator()
    private let buttonRow = NSStackView()

    private init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: Self.contentWidth, height: 140),
                              styleMask: [.titled, .closable], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.title = KXText("软件更新", "Software Update")
        window.backgroundColor = KXAppThemeHelper.getMainBgColor()
        super.init(window: window)
        window.delegate = self
        build()
        UPDUpdater.shared.onStateChange = { [weak self] state in self?.render(state) }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: - Layout

    private func build() {
        guard let content = window?.contentView else { return }

        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 52).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 52).isActive = true

        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLabel.textColor = .labelColor
        titleLabel.lineBreakMode = .byTruncatingTail
        detailLabel.font = .systemFont(ofSize: 12)
        detailLabel.textColor = .secondaryLabelColor
        detailLabel.isSelectable = false
        detailLabel.preferredMaxLayoutWidth = Self.contentWidth - 44 - 52 - 14

        let texts = NSStackView(views: [titleLabel, detailLabel])
        texts.orientation = .vertical
        texts.alignment = .leading
        texts.spacing = 4
        let header = NSStackView(views: [icon, texts])
        header.orientation = .horizontal
        header.alignment = .centerY
        header.spacing = 14

        notesScroll.hasVerticalScroller = true
        notesScroll.autohidesScrollers = true
        notesScroll.borderType = .noBorder
        notesScroll.drawsBackground = true
        notesScroll.backgroundColor = .kxFill
        notesScroll.wantsLayer = true
        notesScroll.layer?.cornerRadius = 8
        notesScroll.layer?.masksToBounds = true
        notesScroll.heightAnchor.constraint(equalToConstant: 170).isActive = true
        if let notes = notesScroll.documentView as? NSTextView {
            notes.isEditable = false
            notes.drawsBackground = false
            notes.textContainerInset = NSSize(width: 8, height: 10)
            notes.font = .systemFont(ofSize: 12)
            notes.textColor = .labelColor
        }

        progress.style = .bar
        progress.minValue = 0
        progress.maxValue = 1
        progress.controlSize = .small

        buttonRow.orientation = .horizontal
        buttonRow.spacing = 8

        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 16
        root.edgeInsets = NSEdgeInsets(top: 20, left: 22, bottom: 18, right: 22)
        root.translatesAutoresizingMaskIntoConstraints = false
        for view in [header, notesScroll, progress, buttonRow] as [NSView] {
            root.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -44).isActive = true
        }
        content.addSubview(root)
        NSLayoutConstraint.activate([
            root.topAnchor.constraint(equalTo: content.topAnchor),
            root.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            root.widthAnchor.constraint(equalToConstant: Self.contentWidth),
        ])
    }

    // MARK: - State

    // swiftlint:disable:next function_body_length
    private func render(_ state: UPDUpdater.State) {
        let current = String(format: KXText("当前版本 %@", "Current version %@"), UPDVersion.current)
        var notes: String?
        var bar: Double?          // nil hides the bar, a negative value means indeterminate
        var buttons: [KXPillButton] = []
        var closable = true

        switch state {
        case .idle, .checking:
            titleLabel.stringValue = KXText("正在检查更新…", "Checking for updates…")
            detailLabel.stringValue = current
            bar = -1
            buttons = [button(KXText("取消", "Cancel"), #selector(closeAction))]
        case .upToDate:
            titleLabel.stringValue = KXText("已是最新版本", "You're up to date")
            detailLabel.stringValue = String(format: KXText("%@ %@ 是目前的最新版本。", "%@ %@ is the latest version."),
                                             KXConstants.appName, UPDVersion.current)
            buttons = [button(KXText("好", "OK"), #selector(closeAction), primary: true)]
        case .available(let release):
            titleLabel.stringValue = String(format: KXText("发现新版本 %@", "Version %@ is available"), release.version)
            let automatic = release.archiveURL != nil && UPDInstaller.canInstallInPlace
            if automatic {
                var detail = current
                if release.archiveSize > 0 {
                    detail += " · " + String(format: KXText("下载大小 %@", "%@ download"),
                                             ByteCountFormatter.string(fromByteCount: release.archiveSize, countStyle: .file))
                }
                detailLabel.stringValue = detail
            } else {
                detailLabel.stringValue = current + "\n" + KXText(
                    "无法在当前位置自动更新，请下载后手动替换。把 KoiX Cleaner 移到「应用程序」文件夹后即可自动更新。",
                    "KoiX Cleaner can't update itself from its current location. Download the new version and replace it "
                        + "manually; move the app to the Applications folder to update automatically.")
            }
            notes = release.notes
            buttons = [
                button(KXText("跳过此版本", "Skip This Version"), #selector(skipAction)),
                button(KXText("以后再说", "Later"), #selector(closeAction)),
                automatic ? button(KXText("更新并重新打开", "Update and Relaunch"), #selector(installAction), primary: true)
                          : button(KXText("前往下载", "Download…"), #selector(openPageAction), primary: true),
            ]
        case .downloading(let release, let fraction):
            titleLabel.stringValue = String(format: KXText("正在下载 %@…", "Downloading %@…"), release.version)
            detailLabel.stringValue = String(format: "%d%%", Int((fraction * 100).rounded(.down)))
            bar = fraction
            buttons = [button(KXText("取消", "Cancel"), #selector(cancelAction))]
        case .installing:
            titleLabel.stringValue = KXText("正在安装更新…", "Installing update…")
            detailLabel.stringValue = KXText("完成后 KoiX Cleaner 会自动重新打开。", "KoiX Cleaner will reopen when it's done.")
            bar = -1
            closable = false
        case .failed(let message):
            titleLabel.stringValue = KXText("更新失败", "Update failed")
            detailLabel.stringValue = message
            buttons = [
                button(KXText("前往下载页面", "Open Downloads Page"), #selector(openPageAction)),
                button(KXText("关闭", "Close"), #selector(closeAction), primary: true),
            ]
        }

        if let notes, !notes.isEmpty {
            (notesScroll.documentView as? NSTextView)?.string = notes
            notesScroll.isHidden = false
        } else {
            notesScroll.isHidden = true
        }

        if let bar {
            progress.isHidden = false
            progress.isIndeterminate = bar < 0
            if bar < 0 { progress.startAnimation(nil) } else { progress.stopAnimation(nil); progress.doubleValue = bar }
        } else {
            progress.stopAnimation(nil)
            progress.isHidden = true
        }

        // Same buttons (a download tick): leave the row alone so clicks are not lost.
        if buttonRow.arrangedSubviews.dropFirst().compactMap({ ($0 as? NSButton)?.title }) != buttons.map(\.title) {
            buttonRow.arrangedSubviews.forEach { $0.removeFromSuperview() }
            let spacer = NSView()
            spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
            buttonRow.addArrangedSubview(spacer)
            buttons.forEach(buttonRow.addArrangedSubview)
        }
        buttonRow.isHidden = buttons.isEmpty

        window?.standardWindowButton(.closeButton)?.isEnabled = closable
        resizeToFit()
    }

    private func button(_ title: String, _ action: Selector, primary: Bool = false) -> KXPillButton {
        let button = KXPillButton(title, primary: primary, target: self, action: action)
        if primary { button.keyEquivalent = "\r" }
        return button
    }

    /// Fits the window to the stack, keeping its top edge where it is.
    private func resizeToFit() {
        guard let window else { return }
        root.layoutSubtreeIfNeeded()
        let size = NSSize(width: Self.contentWidth, height: ceil(root.fittingSize.height))
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        frame.origin = NSPoint(x: window.frame.minX, y: window.frame.maxY - frame.height)
        window.setFrame(frame, display: true, animate: window.isVisible)
    }

    private var release: UPDRelease? {
        if case .available(let release) = UPDUpdater.shared.state { return release }
        return nil
    }

    // MARK: - Actions

    @objc private func closeAction() { window?.close() }

    @objc private func cancelAction() { UPDUpdater.shared.cancelDownload() }

    @objc private func installAction() {
        if let release { UPDUpdater.shared.install(release) }
    }

    @objc private func skipAction() {
        let skipped = release
        window?.close()
        if let skipped { UPDUpdater.shared.skip(skipped) }
    }

    @objc private func openPageAction() {
        NSWorkspace.shared.open(release?.pageURL ?? KXConstants.releasesURL)
        window?.close()
    }

    // MARK: - NSWindowDelegate

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if case .installing = UPDUpdater.shared.state { return false }
        return true
    }

    func windowWillClose(_ notification: Notification) {
        UPDUpdater.shared.dismiss()
    }
}

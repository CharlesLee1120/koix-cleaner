// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Opens tool windows by their original class name (port of LMToolViewController's
/// openTool: + LemonVCModel.toolConMap). One window controller per tool is kept alive
/// until its window closes.
final class KXToolRouter: KXWindowDelegate {
    static let shared = KXToolRouter()

    static let bigFile = "McBigFileWndController"
    static let duplicate = "LMDuplicateWindowController"
    static let photo = "LMPhotoCleanerWndController"
    static let spaceAnalyse = "McSpaceAnalyseWndController"
    static let uninstall = "McUninstallWindowController"
    static let loginItem = "LMLoginItemManageWindowController"
    static let privacy = "PrivacyWindowController"
    static let fileMove = "LMFileMoveWnController"
    static let lemonLab = "lemon_lab"
    static let moreFunction = "more_function"

    private var controllers: [String: KXBaseWindowController] = [:]

    private func makeController(_ name: String) -> KXBaseWindowController? {
        switch name {
        case Self.bigFile: return BFWindowController()
        case Self.duplicate: return DFWindowController()
        case Self.photo: return PCWindowController()
        case Self.spaceAnalyse: return SAWindowController()
        case Self.uninstall: return UNWindowController()
        case Self.loginItem: return LIWindowController()
        case Self.privacy: return PVWindowController()
        case Self.fileMove: return FMWindowController()
        default: return nil
        }
    }

    /// Tools whose results depend on Full Disk Access.
    private static let needsFullDiskAccess: Set<String> = [spaceAnalyse, bigFile, duplicate, photo, uninstall, loginItem]
    private static let accessButtonTag = 87291

    func controller(for name: String) -> KXBaseWindowController? {
        if let existing = controllers[name] { return existing }
        guard let created = makeController(name) else { return nil }
        created.delegate = self
        created.routerKey = name
        controllers[name] = created
        return created
    }

    func openTool(_ name: String?) {
        guard let name, !name.isEmpty, name != Self.moreFunction else {
            NSWorkspace.shared.open(KXConstants.feedbackURL)
            return
        }
        if name == Self.lemonLab {
            NSWorkspace.shared.open(KXConstants.homepageURL)
            return
        }
        let source = NSApp.keyWindow
        guard let controller = controller(for: name), let window = controller.window else { return }
        controller.showWindow(self)
        window.backgroundColor = .windowBackgroundColor
        if let source, source !== window {
            controller.setWindowCenterPosition(NSPoint(x: source.frame.midX, y: source.frame.midY))
        } else {
            window.center()
        }
        NSApp.activate(ignoringOtherApps: true)
        if Self.needsFullDiskAccess.contains(name), let host = window.contentView {
            let existing = host.viewWithTag(Self.accessButtonTag)
            if QMFullDiskAccessManager.isAuthorized {
                existing?.removeFromSuperview()
            } else if existing == nil {
                let access = NSButton(title: KXText("访问受限 · 查看权限", "Limited access · Permissions"),
                                            target: self, action: #selector(showToolPermissions(_:)))
                access.tag = Self.accessButtonTag
                access.font = .systemFont(ofSize: 12)
                access.isBordered = false
                access.contentTintColor = .systemBlue
                access.frame = NSRect(x: host.bounds.width - 296, y: host.bounds.height - 35, width: 184, height: 25)
                access.autoresizingMask = [.minXMargin, .minYMargin]
                host.addSubview(access)
            }
        }
    }

    @objc private func showToolPermissions(_ sender: NSButton) {
        if QMFullDiskAccessManager.isAuthorized {
            sender.removeFromSuperview()
            return
        }
        KXFullDiskAccess.request(from: sender.window,
                                 message: KXText("当前仅能访问部分文件。要扫描受保护的位置，请开启完全磁盘访问权限。",
                                                 "Only accessible files are shown. Allow Full Disk Access to scan protected folders."))
    }

    func windowWillDismiss(_ identifier: String) {
        controllers[identifier] = nil
    }
}

/// Full Disk Access prompt used by the main window and tools.
enum KXFullDiskAccess {
    static func request(from window: NSWindow?, message: String) {
        let alert = NSAlert()
        alert.icon = NSImage(named: "KXStar")
        alert.messageText = KXText("需要完全磁盘访问权限", "Full Disk Access required")
        alert.informativeText = message + "\n\n" + KXText("在“系统设置 > 隐私与安全性 > 完全磁盘访问权限”中打开 KoiX Cleaner，然后重新打开应用。",
                                                          "Turn on KoiX Cleaner in System Settings > Privacy & Security > Full Disk Access, then reopen the app.")
        alert.addButton(withTitle: KXText("前往设置", "Open Settings"))
        alert.addButton(withTitle: KXText("取消", "Cancel"))
        let handler: (NSApplication.ModalResponse) -> Void = { result in
            if result == .alertFirstButtonReturn { QMFullDiskAccessManager.openFullDiskAuthPrefreence() }
        }
        if let window { alert.beginSheetModal(for: window, completionHandler: handler) } else { handler(alert.runModal()) }
    }
}

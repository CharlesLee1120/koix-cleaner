// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of LemonMainWndController: the 1000×618 KoiX dashboard window.
final class KXMainWindowController: NSWindowController, NSWindowDelegate {
    static let shared = KXMainWindowController()
    static let dockOnOffStateKey = "dock_on_off_state"

    let scanner = SCSmartCleanController()
    private(set) var dashboard: KXDashboard!

    private init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 618),
                              styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        super.init(window: window)
        configureWindow()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func configureWindow() {
        guard let window else { return }
        window.delegate = self
        window.title = KXConstants.appName
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.center()
        let host = window.contentView!
        scanner.hostWindow = window
        dashboard = KXDashboard(scanner: scanner, tools: KXToolRouter.shared)
        host.addSubview(dashboard)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        dashboard.refreshDisk()
    }

    func windowWillClose(_ notification: Notification) {
        let isDockOn = KXSharedDefaults.bool(Self.dockOnOffStateKey)
        if !isDockOn { NSApp.terminate(self) }
    }
}

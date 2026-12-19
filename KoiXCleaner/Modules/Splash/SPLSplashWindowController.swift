// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of KXSplashWindowController: the first-launch guide (two pages).
/// `onFinish` runs once, when the user taps "立即体验" or closes the window.
final class SPLSplashWindowController: NSWindowController, NSWindowDelegate {
    private static let windowIdentifier = NSUserInterfaceItemIdentifier("KoiXCleanerSplashWindowIdentifier")
    private var onFinish: (() -> Void)?

    init(onFinish: @escaping () -> Void) {
        self.onFinish = onFinish
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 780, height: 482),
                              styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                              backing: .buffered, defer: true)
        window.titleVisibility = .visible
        window.title = ""
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isRestorable = false
        window.isReleasedWhenClosed = false
        window.standardWindowButton(.zoomButton)?.isHidden = true
        window.identifier = Self.windowIdentifier
        super.init(window: window)
        window.delegate = self
        if let close = window.standardWindowButton(.closeButton) {
            close.target = self
            close.action = #selector(customClose)
        }
        showBaseViewController()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func showBaseViewController() {
        contentViewController = SPLSplashViewController()
    }

    override func showWindow(_ sender: Any?) {
        if window?.contentViewController == nil { showBaseViewController() }
        super.showWindow(sender)
    }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        guard let window, window.occlusionState.contains(.visible), window.contentViewController == nil else { return }
        showBaseViewController()
    }

    func windowWillClose(_ notification: Notification) {
        window?.contentViewController = nil
    }

    /// Close button and "立即体验" both end the guide.
    @objc func customClose() {
        finish()
    }

    func finish() {
        guard let onFinish else { return }
        self.onFinish = nil
        close()
        onFinish()
    }
}

// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

final class PREFWindowController: NSWindowController, NSWindowDelegate {
    static let shared = PREFWindowController()

    private init() {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: PREFMetrics.windowSize),
                              styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                              backing: .buffered, defer: true)
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.backgroundColor = .prefBackground
        window.standardWindowButton(.zoomButton)?.isHidden = true
        super.init(window: window)
        window.delegate = self
        showBaseViewController()
        window.center()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func showBaseViewController() {
        guard let window else { return }
        let frame = window.frame
        window.contentViewController = PREFTabViewController()
        window.setFrame(frame, display: false)
    }

    override func showWindow(_ sender: Any?) {
        if window?.contentViewController == nil { showBaseViewController() }
        super.showWindow(sender)
    }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        guard let window, window.occlusionState.contains(.visible) else { return }
        if window.contentViewController == nil { showBaseViewController() }
    }

    func windowWillClose(_ notification: Notification) {
        window?.contentViewController = nil
    }
}

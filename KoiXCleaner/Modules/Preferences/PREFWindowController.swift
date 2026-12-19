// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

final class PREFWindowController: NSWindowController, NSWindowDelegate {
    static let shared = PREFWindowController()

    private init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: PREFMetrics.pageWidth, height: 480),
                              styleMask: [.titled, .closable, .miniaturizable],
                              backing: .buffered, defer: true)
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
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
        // Assigning a content view controller resizes the window; keep its top edge where it was.
        window.setFrameTopLeftPoint(NSPoint(x: frame.minX, y: frame.maxY))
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

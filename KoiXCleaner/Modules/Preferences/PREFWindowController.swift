// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of PreferenceWindowController (non-App-Store branch: KXPreferenceTabViewController).
final class PREFWindowController: NSWindowController, NSWindowDelegate {
    static let shared = PREFWindowController()

    private init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 482),
                              styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                              backing: .buffered, defer: true)
        window.titleVisibility = .visible
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.center()
        window.standardWindowButton(.zoomButton)?.isHidden = true
        super.init(window: window)
        window.delegate = self
        showBaseViewController()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func showBaseViewController() {
        window?.contentViewController = PREFTabViewController()
        window?.title = ""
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

// MARK: - Shared helpers

/// Port of the `-buildLabel:font:color:` / `-createLabel:font:color:` helpers.
@MainActor func PREFLabel(_ title: String, _ font: NSFont, _ color: NSColor) -> NSTextField {
    let label = NSTextField()
    label.stringValue = title
    label.font = font
    label.alignment = .left
    label.isBordered = false
    label.isEditable = false
    label.textColor = color
    label.backgroundColor = .clear
    label.drawsBackground = false
    label.translatesAutoresizingMaskIntoConstraints = false
    return label
}

/// Small Masonry replacement used by the Preferences screens.
extension NSView {
    @discardableResult
    func prefPin(_ make: (NSView) -> [NSLayoutConstraint]) -> Self {
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate(make(self))
        return self
    }
}

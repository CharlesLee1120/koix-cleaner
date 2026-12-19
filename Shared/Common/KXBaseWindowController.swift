// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of KXWindowDelegate.
@MainActor
protocol KXWindowDelegate: AnyObject {
    func windowWillDismiss(_ identifier: String)
}

/// Port of KXBaseWindowController. Every tool window controller subclasses this.
///
/// Subclasses build their window in `init()` (no nibs), typically through
/// `KXBaseWindowController.makeToolWindow(size:)`, and call `notifyDismiss()`
/// (done automatically in `windowWillClose`) so the router can drop them.
class KXBaseWindowController: NSWindowController, NSWindowDelegate {
    weak var delegate: KXWindowDelegate?

    /// Set by KXToolRouter to the original Objective-C class name (e.g. "McBigFileWndController").
    var routerKey: String?

    /// Router key; defaults to `routerKey`, then the Swift class name.
    var toolIdentifier: String { routerKey ?? String(describing: type(of: self)) }

    /// Standard tool window: transparent titlebar, full size content, no zoom button,
    /// movable by background, like the original tool nibs.
    static func makeToolWindow(size: NSSize, resizable: Bool = false) -> NSWindow {
        var style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        if resizable { style.insert(.resizable) }
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: style,
                              backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.backgroundColor = .windowBackgroundColor
        window.standardWindowButton(.zoomButton)?.isHidden = true
        window.center()
        return window
    }

    override init(window: NSWindow?) {
        super.init(window: window)
        window?.delegate = self
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Port of -setWindowCenterPositon:.
    func setWindowCenterPosition(_ center: NSPoint) {
        guard let window else { return }
        let size = window.frame.size
        window.setFrame(NSRect(x: center.x - size.width / 2, y: center.y - size.height / 2,
                               width: size.width, height: size.height), display: true)
    }

    func windowWillClose(_ notification: Notification) {
        toolWindowWillClose()
        delegate?.windowWillDismiss(toolIdentifier)
    }

    /// Override to stop scans / release managers when the window closes.
    func toolWindowWillClose() {}
}

/// Port of KXBaseViewController: white / 0x242633 background depending on appearance;
/// clear inside the main window, which paints its own background behind tools.
class KXBaseViewController: NSViewController {
    override func viewWillLayout() {
        super.viewWillLayout()
        view.wantsLayer = true
        let fill: NSColor = view.kxToolHost != nil ? .clear : view.kxIsDark ? NSColor(hex: 0x242633) : .white
        view.layer?.backgroundColor = fill.cgColor
    }

    var isDarkMode: Bool { NSApp.effectiveAppearance.kxIsDark }
}

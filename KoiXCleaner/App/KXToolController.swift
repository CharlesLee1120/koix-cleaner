// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// A tool shown in the main window's content area instead of a window of its own.
/// It owns `view` (KXToolPage.size) and swaps its pages inside it; it lives as long as the
/// app, so a scan or its results are still there when the user comes back to the tool.
@MainActor
class KXToolController: NSObject {
    let view = KXToolHostView(frame: NSRect(origin: .zero, size: KXToolPage.size))

    var window: NSWindow? { view.window }

    override init() {
        super.init()
        view.owner = self
        view.autoresizingMask = []
    }

    /// Shows `page` filling the tool, below anything else in it.
    func place(_ page: NSView) {
        page.frame = view.bounds
        if page.superview !== view { view.addSubview(page, positioned: .below, relativeTo: nil) }
    }

    /// Called every time the tool is shown.
    func toolWillAppear() {}

    /// Asked before the main window closes; return false (and ask the user) to keep it open.
    func toolShouldClose() -> Bool { true }
}

extension NSView {
    /// The tool this view is shown in.
    var kxToolController: KXToolController? { kxToolHost?.owner as? KXToolController }
}

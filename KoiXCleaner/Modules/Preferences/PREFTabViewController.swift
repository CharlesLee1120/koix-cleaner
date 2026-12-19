// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Toolbar-style tabs ("General / Status bar"), like macOS Settings windows.
/// The window title follows the selected tab and the window resizes to fit it.
final class PREFTabViewController: NSTabViewController {
    init() {
        super.init(nibName: nil, bundle: nil)
        tabStyle = .toolbar
        transitionOptions = [.crossfade, .allowUserInteraction]

        let general = PREFGeneralViewController()
        general.title = KXL(" 通用 ", "Main").trimmingCharacters(in: .whitespaces)
        let statusBar = PREFStatusBarViewController()
        statusBar.title = KXL("状态栏", "Main")

        for (controller, symbol) in [(general as NSViewController, "gearshape"), (statusBar, "menubar.rectangle")] {
            let item = NSTabViewItem(viewController: controller)
            item.label = controller.title ?? ""
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: item.label)
            addTabViewItem(item)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewWillAppear() {
        super.viewWillAppear()
        updateWindowTitle()
    }

    private func updateWindowTitle() {
        guard selectedTabViewItemIndex >= 0 else { return }
        view.window?.title = tabViewItems[selectedTabViewItemIndex].label
    }

    override func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        super.tabView(tabView, didSelect: tabViewItem)
        updateWindowTitle()
        guard let size = tabViewItem?.viewController?.preferredContentSize, size != .zero else { return }
        resizeWindow(toContentSize: size)
    }

    /// Keeps the window's top edge in place while fitting the selected page.
    private func resizeWindow(toContentSize size: NSSize) {
        guard let window = view.window else {
            view.setFrameSize(size)
            return
        }
        let contentRect = window.contentRect(forFrameRect: window.frame)
        guard contentRect.size != size else { return }
        var frame = window.frameRect(forContentRect: NSRect(origin: contentRect.origin, size: size))
        frame.origin.y = window.frame.maxY - frame.height
        window.setFrame(frame, display: true, animate: window.isVisible)
    }
}

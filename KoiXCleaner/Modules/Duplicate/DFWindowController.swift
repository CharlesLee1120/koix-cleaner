// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Base of the duplicate pages (port of QMBaseViewController use in LemonDuplicateFile).
class DFBaseViewController: KXBaseViewController {
    var dfWindowController: DFWindowController? { view.window?.windowController as? DFWindowController }
}

/// Port of LMDuplicateWindowController (780 × 482): the Duplicates tool.
///
/// The original swapped `window.contentViewController`; here the pages are swapped inside a
/// fixed content view so views the router adds there (the Full Disk Access link) stay visible.
final class DFWindowController: KXBaseWindowController {
    private(set) var itemManager = DFItemManager()
    private(set) var currentController: NSViewController?

    init() {
        let window = KXBaseWindowController.makeToolWindow(size: NSSize(width: 780, height: 482))
        super.init(window: window)
        window.titleVisibility = .visible
        window.title = ""
        window.isMovableByWindowBackground = false
        window.contentView?.wantsLayer = true
        showBaseViewController()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Port of `window.contentViewController = controller`.
    func setContentController(_ controller: NSViewController?) {
        if let old = currentController {
            old.view.removeFromSuperview()
        }
        currentController = controller
        guard let controller, let host = window?.contentView else { return }
        let view = controller.view
        view.frame = host.bounds
        view.autoresizingMask = [.width, .height]
        // Below anything else in the host (e.g. the router's permission link).
        host.addSubview(view, positioned: .below, relativeTo: nil)
    }

    func showBaseViewController() {
        resetData()
        setContentController(DFSelectFoldersViewController())
    }

    private func clearViewController() {
        setContentController(nil)
    }

    private func resetData() {
        itemManager = DFItemManager()
    }

    override func toolWindowWillClose() {
        (currentController as? DFScanViewController)?.stopScan()
        clearViewController()
    }

    @objc func windowDidChangeOcclusionState(_ notification: Notification) {
        guard let window, window.occlusionState.contains(.visible) else { return }
        if currentController == nil { showBaseViewController() }
    }

    // MARK: window should close

    @objc func windowShouldClose(_ sender: NSWindow) -> Bool {
        if itemManager.isCleaning {
            showAlertDuplicateWindowShouldClose()
            return false
        }
        return true
    }

    private func showAlertDuplicateWindowShouldClose() {
        guard let window else { return }
        let table = "Duplicate"
        let alert = NSAlert()
        alert.addButton(withTitle: KXL("LMDuplicateCleanViewController_cancelAlert_button_continue", table))
        alert.addButton(withTitle: KXL("LMDuplicateCleanViewController_cancelAlert_button_stop", table))
        alert.messageText = KXL("LMDuplicateCleanViewController_cancelAlert_messageText", table)
        alert.informativeText = KXL("LMDuplicateCleanViewController_cancelAlert_informativeText", table)
        alert.beginSheetModal(for: window) { [weak self] returnCode in
            if returnCode == .alertSecondButtonReturn {
                self?.itemManager.cancelCleaning()
                self?.window?.close()
            }
        }
    }
}

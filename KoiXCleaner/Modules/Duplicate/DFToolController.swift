// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Base of the duplicate pages.
class DFBaseViewController: KXBaseViewController {
    var dfTool: DFToolController? { view.kxToolController as? DFToolController }
}

/// Port of KXDuplicateWindowController: the Duplicates tool, shown in the main window.
/// Pages are swapped inside the tool.
final class DFToolController: KXToolController {
    private(set) var itemManager = DFItemManager()
    private(set) var currentController: NSViewController?

    override init() {
        super.init()
        view.wantsLayer = true
        showBaseViewController()
    }

    /// Port of `window.contentViewController = controller`.
    func setContentController(_ controller: NSViewController?) {
        currentController?.view.removeFromSuperview()
        currentController = controller
        guard let controller else { return }
        place(controller.view)
    }

    func showBaseViewController() {
        itemManager = DFItemManager()
        setContentController(DFSelectFoldersViewController())
    }

    // MARK: closing the main window

    /// Closing the main window while files are being moved to the Trash asks first.
    override func toolShouldClose() -> Bool {
        guard itemManager.isCleaning, let window else { return true }
        let table = "Duplicate"
        let alert = NSAlert()
        alert.addButton(withTitle: KXL("KXDuplicateCleanViewController_cancelAlert_button_continue", table))
        alert.addButton(withTitle: KXL("KXDuplicateCleanViewController_cancelAlert_button_stop", table))
        alert.messageText = KXL("KXDuplicateCleanViewController_cancelAlert_messageText", table)
        alert.informativeText = KXL("KXDuplicateCleanViewController_cancelAlert_informativeText", table)
        alert.beginSheetModal(for: window) { [weak self] returnCode in
            if returnCode == .alertSecondButtonReturn {
                self?.itemManager.cancelCleaning()
                self?.window?.close()
            }
        }
        return false
    }
}

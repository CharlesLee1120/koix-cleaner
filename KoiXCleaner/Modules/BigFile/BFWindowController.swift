// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of McBigFileWndController (+ McBigFileWndController.xib, 780 × 482): the Large Files
/// tool. The main / result / remove pages live side by side in the content view and are
/// switched by hiding, like the original.
final class BFWindowController: KXBaseWindowController {
    private let mainVC = BFMainViewController()
    private let resultVC = BFResultViewController()
    private let removeVC = BFRemoveViewController()

    init() {
        let window = KXBaseWindowController.makeToolWindow(size: NSSize(width: 780, height: 482))
        super.init(window: window)
        window.backgroundColor = .white
        window.isMovableByWindowBackground = true
        window.contentView?.wantsLayer = true
        // Not using contentViewController, like the original (crash fix there).
        window.contentView?.addSubview(mainVC.view)
        window.contentView?.addSubview(resultVC.view)
        window.contentView?.addSubview(removeVC.view)
        mainVC.view.isHidden = false
        resultVC.view.isHidden = true
        removeVC.view.isHidden = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func showMainView() {
        mainVC.view.isHidden = false
        resultVC.view.isHidden = true
        removeVC.view.isHidden = true
        mainVC.showStartView()
    }

    func showResultView() {
        mainVC.view.isHidden = true
        resultVC.view.isHidden = false
        removeVC.view.isHidden = true
        resultVC.reloadDataView()
    }

    func showCleanView() {
        mainVC.view.isHidden = true
        resultVC.view.isHidden = true
        removeVC.view.isHidden = false
        removeVC.showCleaningView()
    }

    override func toolWindowWillClose() {
        let visible: BFBaseViewController
        if !removeVC.view.isHidden {
            visible = removeVC
        } else if !resultVC.view.isHidden {
            visible = resultVC
        } else {
            visible = mainVC
        }
        visible.windowWillClose()
        BFLargeOldManager.destroyManager()
    }
}

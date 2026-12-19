// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// The Large Files tool, shown in the main window. The main /
/// result / remove pages live side by side in the tool and are switched by hiding.
final class BFToolController: KXToolController {
    private let mainVC = BFMainViewController()
    private let resultVC = BFResultViewController()
    private let removeVC = BFRemoveViewController()

    override init() {
        super.init()
        view.wantsLayer = true
        for page in [removeVC.view, resultVC.view, mainVC.view] { place(page) }
        mainVC.view.isHidden = false
        resultVC.view.isHidden = true
        removeVC.view.isHidden = true
    }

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
}

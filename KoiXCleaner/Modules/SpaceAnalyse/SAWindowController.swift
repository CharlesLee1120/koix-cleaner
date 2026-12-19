// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of McSpaceAnalyseWndController (+ McSpaceAnalyseWndController.xib): the Disk Analyzer window
/// (1056×640) hosting the start/scanning page and the result page.
final class SAWindowController: KXBaseWindowController, SASpaceMainViewControllerDelegate {
    private let mainVC = SASpaceMainViewController()
    private let resultVC = SASpaceResultViewController()
    private let mainView: NSView

    override var toolIdentifier: String { "McSpaceAnalyseWndController" }

    init() {
        let window = KXBaseWindowController.makeToolWindow(size: NSSize(width: 1056, height: 640))
        window.title = KXLocalized("空间分析", "Disk Analyzer")
        window.backgroundColor = .white
        mainView = window.contentView ?? NSView(frame: NSRect(x: 0, y: 0, width: 1056, height: 640))
        super.init(window: window)

        mainVC.delegete = self
        mainVC.showResultView = { [weak self] in self?.showResultView() }
        resultVC.restartScanView = { [weak self] in self?.restartScanView() }
        // Not contentViewController, like the original (it avoided a crash there).
        mainView.addSubview(mainVC.view)
        mainView.addSubview(resultVC.view)
        mainVC.view.isHidden = false
        resultVC.view.isHidden = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func showMainView() {
        mainVC.view.isHidden = false
        resultVC.view.isHidden = true
        mainVC.showStartView()
    }

    func restartScanView() {
        mainVC.view.isHidden = false
        resultVC.view.isHidden = true
        mainVC.restartScan()
    }

    func showResultView() {
        mainVC.view.isHidden = true
        resultVC.view.isHidden = false
    }

    // MARK: SASpaceMainViewControllerDelegate

    func spaceMainViewControllerEnd(_ topItem: SAItem?) {
        resultVC.initItemData(topItem)
    }

    // MARK: window

    override func toolWindowWillClose() {
        var vc: SASpaceBaseViewController?
        if !mainVC.view.isHidden { vc = mainVC }
        if !resultVC.view.isHidden { vc = resultVC }
        vc?.windowWillClose()
    }

    /// Ask before closing while a scan is running.
    @objc func windowShouldClose(_ sender: NSWindow) -> Bool {
        if !mainVC.view.isHidden && !mainVC.scanView.isHidden {
            mainVC.spaceMainWindowShouldClose()
            return false
        }
        return true
    }
}

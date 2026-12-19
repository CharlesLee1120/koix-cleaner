// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of LMFileMoveWnController ("文件搬家" / Files Transfer): moves WeChat, WeCom and QQ chat
/// media to an external disk or a chosen folder. 1000×618 window hosting the main, progress and
/// result pages.
final class FMWindowController: KXBaseWindowController {
    private let mainVC = FMMainViewController()
    private let processVC = FMProcessViewController()
    private let resultVC = FMResultViewController()

    init() {
        let window = KXBaseWindowController.makeToolWindow(size: NSSize(width: 1000, height: 618))
        super.init(window: window)
        window.titleVisibility = .hidden
        window.title = FML("Files Transfer")
        window.standardWindowButton(.zoomButton)?.isHidden = true
        window.isMovableByWindowBackground = true
        FMDiskArbitration.initialize()

        // Pages are added as subviews (not contentViewController), like the original.
        guard let mainView = window.contentView else { return }
        for page in [mainVC.view, processVC.view, resultVC.view] {
            page.frame = mainView.bounds
            mainView.addSubview(page)
        }
        showMainView()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Router key: the original class name (KXToolRouter.fileMove).
    override var toolIdentifier: String { "LMFileMoveWnController" }

    // MARK: - Pages

    func showMainView() {
        mainVC.view.isHidden = false
        processVC.view.isHidden = true
        resultVC.view.isHidden = true
        mainVC.showStartView()
    }

    func showProcessView() {
        mainVC.view.isHidden = true
        processVC.view.isHidden = false
        resultVC.view.isHidden = true
        processVC.startMoveFile()
    }

    func showResultView(successStatus isSucceed: Bool) {
        mainVC.view.isHidden = true
        processVC.view.isHidden = true
        resultVC.view.isHidden = false
        if isSucceed {
            resultVC.showSuccessView()
        } else {
            resultVC.showFailureView()
        }
    }

    // MARK: - Window

    override func toolWindowWillClose() {
        FMFileMoveManager.shareInstance.stopScan()
        FMDiskArbitration.unregister()
    }

    /// While moving, ask before closing.
    @objc func windowShouldClose(_ sender: NSWindow) -> Bool {
        if !processVC.view.isHidden {
            processVC.showCloseWindowAlert()
            return false
        }
        return true
    }
}

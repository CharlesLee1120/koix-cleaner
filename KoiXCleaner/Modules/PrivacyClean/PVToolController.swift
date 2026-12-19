// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of PrivacyWindowController: the Privacy tool, shown in the main window. Swaps the
/// start, scan, result and clean-result pages inside the tool.
final class PVToolController: KXToolController {
    private var current: NSViewController?

    override init() {
        super.init()
        showStartViewController()
    }

    private func setContent(_ viewController: NSViewController) {
        // The scan page polls a timer; stop it once it is replaced.
        (current as? PVScanViewController)?.resetDataAndStopTimer()
        current?.view.removeFromSuperview()
        current = viewController
        place(viewController.view)
    }

    func showStartViewController() {
        setContent(PVStartViewController())
    }

    func showScanViewController() {
        let viewController = PVScanViewController(.get)
        setContent(viewController)
        viewController.startToScan()
    }

    func showDataResultViewController(_ data: PVPrivacyData?) {
        let viewController = PVResultViewController()
        setContent(viewController)
        viewController.updateViews(by: data)
    }

    func showCleanProcessViewController(_ data: PVPrivacyData?, runningApps apps: [PVBrowserApp]?, needKill killFlag: Bool) {
        let viewController = PVScanViewController(.clean)
        setContent(viewController)
        viewController.startToClean(with: data, runningApps: apps, needKill: killFlag)
    }

    func showCleanResultViewController(_ data: PVPrivacyData?) {
        let viewController = PVCleanResultViewController()
        if let data { viewController.cleanNum = data.selectedSubItemNum }
        setContent(viewController)
    }
}

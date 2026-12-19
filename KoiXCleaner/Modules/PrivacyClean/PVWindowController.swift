// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of PrivacyWindowController: hosts the start, scan, result and clean-result screens.
final class PVWindowController: KXBaseWindowController {
    override var toolIdentifier: String { KXToolRouter.privacy }

    init() {
        let window = KXBaseWindowController.makeToolWindow(size: NSSize(width: 780, height: 482))
        super.init(window: window)
        showStartViewController()
    }

    override init(window: NSWindow?) {
        super.init(window: window)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func setContent(_ viewController: NSViewController) {
        let frame = window?.frame
        contentViewController = viewController
        // Keep the window where it is when screens are swapped.
        if let frame, let window { window.setFrameTopLeftPoint(NSPoint(x: frame.minX, y: frame.maxY)) }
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

    @objc func windowDidChangeOcclusionState(_ notification: Notification) {
        if window?.occlusionState.contains(.visible) == true, window?.contentViewController == nil {
            showStartViewController()
        }
    }

    override func toolWindowWillClose() {
        if let result = contentViewController as? PVResultViewController {
            result.hostWindowWillClose()
        }
        if let scan = contentViewController as? PVScanViewController {
            scan.resetDataAndStopTimer()
        }
        contentViewController = nil
    }
}

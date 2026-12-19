// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of KXPhotoCleanerWndController: the Similar Photos tool window. Every page is a
/// content view controller of the 780×482 window.
final class PCWindowController: KXBaseWindowController {
    private var addViewController: PCFolderAddViewController?
    private var scanViewController: PCScanViewController?
    private var resultViewController: PCSimilarPhotoResultViewController?
    private var cleanViewController: PCPhotoCleanViewController?
    private var cleanFinishViewController: PCPhotoCleanFinishedViewController?
    private var noSimilarPhotoViewController: PCNoSimilarPhotoResultViewController?
    private var checkDeleteSystemPhotoViewController: PCCheckDeleteSystemPhotoViewController?

    override var toolIdentifier: String { KXToolRouter.photo }

    init() {
        super.init(window: KXBaseWindowController.makeToolWindow(size: NSSize(width: 780, height: 482)))
        showAddView()
        window?.center()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func setContent(_ controller: NSViewController) {
        guard let window else { return }
        let frame = window.frame
        window.contentViewController = controller
        // Keep the window where it was (contentViewController may resize it around its origin).
        window.setFrame(NSRect(x: frame.minX, y: frame.maxY - window.frame.height,
                               width: window.frame.width, height: window.frame.height), display: true)
    }

    func showAddView() {
        let controller = PCFolderAddViewController()
        addViewController = controller
        setContent(controller)
        scanViewController = nil
        resultViewController = nil
    }

    func showScanView(_ scanPaths: [String]) {
        let controller = PCScanViewController()
        scanViewController = controller
        setContent(controller)
        controller.scan(scanPaths)
    }

    func showResultView(_ result: [PCSimilarPhotoGroup]) {
        let controller = PCSimilarPhotoResultViewController()
        resultViewController = controller
        setContent(controller)
        controller.updateScanResult(result)
        scanViewController = nil
    }

    func showCleanView(_ result: [PCSimilarPhotoGroup]) {
        let controller = PCPhotoCleanViewController()
        cleanViewController = controller
        setContent(controller)
        controller.deleteSelectItem(result)
    }

    func showCleanFinishView(_ deleteCount: Int) {
        let controller = PCPhotoCleanFinishedViewController()
        controller.deleteCount = deleteCount
        cleanFinishViewController = controller
        setContent(controller)
        cleanViewController = nil
    }

    func showNoSimilarPhotoViewController(_ descriptionString: String) {
        let controller = PCNoSimilarPhotoResultViewController()
        controller.descriptionString = descriptionString
        noSimilarPhotoViewController = controller
        setContent(controller)
    }

    func showCheckDeleteSystemPhotoViewController(_ result: [PCSimilarPhotoGroup], authorizedForCreateAlbum: Bool,
                                                  systemPhotoArray: [String]) {
        let controller = PCCheckDeleteSystemPhotoViewController()
        controller.result = result
        controller.authorizedForCreateAlbum = authorizedForCreateAlbum
        controller.systemPhotoArray = systemPhotoArray
        checkDeleteSystemPhotoViewController = controller
        setContent(controller)
    }

    /// Port of -windowWillClose: (SimilatorImageScanCancel) and -setPropotyNil.
    override func toolWindowWillClose() {
        scanViewController?.cancelAction()
        resultViewController?.cancelAllOptionAndData()
        cleanViewController?.stop()
        window?.contentViewController = nil
        addViewController = nil
        scanViewController = nil
        resultViewController = nil
        cleanViewController = nil
        cleanFinishViewController = nil
        noSimilarPhotoViewController = nil
        checkDeleteSystemPhotoViewController = nil
    }
}

/// Base of the module's pages: KXBaseViewController background, 780×482 root view.
class PCBaseViewController: KXBaseViewController {
    static let pageSize = NSSize(width: 780, height: 482)

    override func loadView() {
        view = NSView(frame: NSRect(origin: .zero, size: Self.pageSize))
    }

    var photoWindowController: PCWindowController? {
        view.window?.windowController as? PCWindowController
    }

    /// Port of KXBaseViewController -setTitleColorForTextField:.
    func setTitleColorForTextField(_ textField: NSTextField) {
        KXAppThemeHelper.setTitleColorForTextField(textField)
    }
}

/// Non-editable label like the xib text fields.
@MainActor func PCLabel(_ frame: NSRect, _ text: String, font: NSFont, color: NSColor, alignment: NSTextAlignment = .left) -> NSTextField {
    let label = NSTextField(frame: frame)
    label.isBordered = false
    label.isEditable = false
    label.isSelectable = false
    label.drawsBackground = false
    label.stringValue = text
    label.font = font
    label.textColor = color
    label.alignment = alignment
    label.lineBreakMode = .byClipping
    label.autoresizingMask = [.maxXMargin, .minYMargin]
    return label
}

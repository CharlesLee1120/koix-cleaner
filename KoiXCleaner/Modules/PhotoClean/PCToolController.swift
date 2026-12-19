// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of KXPhotoCleanerWndController: the Similar Photos tool, shown in the main window.
/// Every page replaces the previous one inside the tool.
final class PCToolController: KXToolController {
    private var current: PCBaseViewController?

    override init() {
        super.init()
        showAddView()
    }

    private func setContent(_ controller: PCBaseViewController) {
        current?.view.removeFromSuperview()
        current = controller
        controller.fitToTool()
        place(controller.view)
    }

    func showAddView() {
        setContent(PCFolderAddViewController())
    }

    func showScanView(_ scanPaths: [String]) {
        let controller = PCScanViewController()
        setContent(controller)
        controller.scan(scanPaths)
    }

    func showResultView(_ result: [PCSimilarPhotoGroup]) {
        let controller = PCSimilarPhotoResultViewController()
        setContent(controller)
        controller.updateScanResult(result)
    }

    func showCleanView(_ result: [PCSimilarPhotoGroup]) {
        let controller = PCPhotoCleanViewController()
        setContent(controller)
        controller.deleteSelectItem(result)
    }

    func showCleanFinishView(_ deleteCount: Int) {
        let controller = PCPhotoCleanFinishedViewController()
        controller.deleteCount = deleteCount
        setContent(controller)
    }

    func showNoSimilarPhotoViewController(_ descriptionString: String) {
        let controller = PCNoSimilarPhotoResultViewController()
        controller.descriptionString = descriptionString
        setContent(controller)
    }

    func showCheckDeleteSystemPhotoViewController(_ result: [PCSimilarPhotoGroup], authorizedForCreateAlbum: Bool,
                                                  systemPhotoArray: [String]) {
        let controller = PCCheckDeleteSystemPhotoViewController()
        controller.result = result
        controller.authorizedForCreateAlbum = authorizedForCreateAlbum
        controller.systemPhotoArray = systemPhotoArray
        setContent(controller)
    }
}

/// Base of the module's pages: KXBaseViewController background, root view laid out for the
/// 780 × 482 tool window and fitted to the main window by `fitToTool()`.
class PCBaseViewController: KXBaseViewController {
    static let pageSize = NSSize(width: 780, height: 482)

    override func loadView() {
        view = NSView(frame: NSRect(origin: .zero, size: Self.pageSize))
    }

    /// Called once the page is built: centres its content in the tool.
    func fitToTool() {
        KXToolPage.fitCentered(view)
    }

    var photoTool: PCToolController? { view.kxToolController as? PCToolController }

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

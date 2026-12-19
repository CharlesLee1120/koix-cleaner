// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Shared layout of the duplicate progress / status pages (Masonry in the original). The offsets
/// from the page bottom were measured in the 780 × 482 window; they are lifted so the content
/// stays centred in the taller tool area.
@MainActor private func DFPin(_ view: NSView, in host: NSView, _ constraints: [NSLayoutConstraint]) {
    view.translatesAutoresizingMaskIntoConstraints = false
    if view.superview == nil { host.addSubview(view) }
    for constraint in constraints {
        if constraint.secondItem === host && constraint.secondAttribute == .bottom { constraint.constant -= KXToolPage.lift }
        if constraint.firstItem === host && constraint.firstAttribute == .bottom { constraint.constant += KXToolPage.lift }
    }
    NSLayoutConstraint.activate(constraints)
}

/// Port of KXDuplicateScanViewController: runs the scan and shows its progress.
final class DFScanViewController: DFBaseViewController, DFDuplicateFilesDelegate {
    private let table = "Duplicate"
    var pathArray: [String] = []
    /// The window controller's result store (set before the page is shown).
    // Set before the scan starts; read by the scanner callbacks on the scan thread.
    nonisolated(unsafe) weak var itemManager: DFItemManager?

    private var duplicateFilesScan: DFDuplicateFiles?
    private var resultArray: [DFDuplicateBatch] = []
    // Cancel flag polled by the scan thread (as in the original).
    private nonisolated(unsafe) var interrupt = false
    private var lastUpdateTime: CFAbsoluteTime = 0
    private var scanStartTime: CFAbsoluteTime = 0

    private let scanProgressView = KXProgressView(frame: NSRect(x: 61, y: 192, width: 300, height: 5))
    private let scanProgressCircleView = NSImageView()
    private var scanProgressTextField: NSTextField!
    private var scanProgressDotTextField: NSTextField!

    override func loadView() {
        view = NSView(frame: NSRect(origin: .zero, size: KXToolPage.size))
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        setProgressViews()
        setupTextViews()
        KXToolUI.status(in: view, title: nil)
        startScan()
        scanStartTime = CFAbsoluteTimeGetCurrent()
    }

    private func setupTextViews() {
        let titleLabel = KXViewHelper.createNormalLabel(32, fontColor: KXAppThemeHelper.getTitleColor())
        titleLabel.stringValue = KXL("KXDuplicateScanViewController_setupTextViews_titleLabel_1", table)
        scanProgressTextField = KXViewHelper.createNormalLabel(12, fontColor: NSColor(hex: 0x94979B))
        scanProgressTextField.font = NSFontHelper.getLightSystemFont(12)
        scanProgressTextField.lineBreakMode = .byTruncatingMiddle
        scanProgressDotTextField = KXViewHelper.createNormalLabel(12, fontColor: NSColor(hex: 0x94979B))
        scanProgressDotTextField.font = NSFontHelper.getLightSystemFont(12)
        let cancelButton = KXBorderButton()
        cancelButton.title = KXL("KXDuplicateScanViewController_setupTextViews_cancelButton_2", table)
        cancelButton.target = self
        cancelButton.action = #selector(cancelButtonClick)
        cancelButton.font = .systemFont(ofSize: 12)

        DFPin(titleLabel, in: view, [
            titleLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            titleLabel.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -128),
        ])
        DFPin(scanProgressTextField, in: view, [
            scanProgressTextField.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -96),
            scanProgressTextField.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            scanProgressTextField.widthAnchor.constraint(lessThanOrEqualToConstant: 380),
        ])
        DFPin(scanProgressDotTextField, in: view, [
            scanProgressDotTextField.centerYAnchor.constraint(equalTo: scanProgressTextField.centerYAnchor),
            scanProgressDotTextField.leftAnchor.constraint(equalTo: scanProgressTextField.rightAnchor),
        ])
        DFPin(cancelButton, in: view, [
            cancelButton.widthAnchor.constraint(equalToConstant: 60),
            cancelButton.heightAnchor.constraint(equalToConstant: 24),
            cancelButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor, constant: 2),
            cancelButton.leftAnchor.constraint(equalTo: titleLabel.rightAnchor, constant: 16),
        ])
    }

    private func setProgressViews() {
        scanProgressCircleView.image = NSImage(named: "KXStar")
        scanProgressView.minValue = 0
        scanProgressView.maxValue = 1
        scanProgressView.value = 0
        scanProgressView.wantsLayer = true
        DFPin(scanProgressCircleView, in: view, [
            scanProgressCircleView.widthAnchor.constraint(equalToConstant: 180),
            scanProgressCircleView.heightAnchor.constraint(equalToConstant: 180),
            scanProgressCircleView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            scanProgressCircleView.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -200),
        ])
        DFPin(scanProgressView, in: view, [
            scanProgressView.widthAnchor.constraint(equalToConstant: 300),
            scanProgressView.heightAnchor.constraint(equalToConstant: 5),
            scanProgressView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            scanProgressView.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -77),
        ])
    }

    private func startScan() {
        let scan = DFDuplicateFiles()
        duplicateFilesScan = scan
        scan.start(self, path: pathArray, excludeArray: nil)
        scanProgressView.value = 0
    }

    @objc private func cancelButtonClick() {
        interrupt = true
    }

    // MARK: DFDuplicateFilesDelegate (called on the scan thread)

    @discardableResult
    nonisolated func progressRate(_ value: Float, progressStr path: String?) -> Bool {
        let comparing = KXL("KXDuplicateScanViewController_progressRate_1553072147_1", table)
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if let path {
                var tempPath = path
                // Keep the "comparing..." dots in their own label so the text does not jump.
                if path.contains(comparing) {
                    let suffix: String
                    if path.contains("...") {
                        tempPath = path.replacingOccurrences(of: "...", with: "")
                        suffix = "..."
                    } else if path.contains("..") {
                        tempPath = path.replacingOccurrences(of: "..", with: "")
                        suffix = ".."
                    } else {
                        tempPath = String(path.dropLast())
                        suffix = "."
                    }
                    self.scanProgressDotTextField.stringValue = suffix
                } else {
                    self.scanProgressDotTextField.stringValue = ""
                }
                if !tempPath.isEmpty {
                    self.scanProgressTextField.stringValue = tempPath
                }
            }
            // Throttle progress bar updates.
            let now = CFAbsoluteTimeGetCurrent()
            if now - self.lastUpdateTime > 0.10 {
                self.scanProgressView.value = value
                self.lastUpdateTime = now
            }
        }
        return interrupt
    }

    nonisolated func addDuplicateFileRecord(_ pathArray: [String], totalSize size: UInt64) {
        itemManager?.addDuplicateItem(pathArray, fileSize: size)
    }

    nonisolated func duplicateFileSearchEnd() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if let manager = self.dfTool?.itemManager {
                self.resultArray = manager.duplicateArrayWithType(.all)
            }
            self.toResultViewController()
        }
    }

    private func toResultViewController() {
        guard let tool = dfTool else { return }
        if resultArray.isEmpty {
            let controller = DFNotFoundViewController()
            controller.isScanCancel = interrupt
            tool.setContentController(controller)
        } else {
            let controller = DFScanResultViewController()
            controller.resultArray = resultArray
            tool.setContentController(controller)
        }
    }

    nonisolated func cancelScan() -> Bool { interrupt }
}

/// Port of KXDuplicateFileNotFoundViewController.
final class DFNotFoundViewController: DFBaseViewController {
    var isScanCancel = false
    private let descLabel = KXViewHelper.createNormalLabel(32, fontColor: KXAppThemeHelper.getTitleColor())

    override func loadView() {
        view = NSView(frame: NSRect(origin: .zero, size: KXToolPage.size))
        title = ""
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let imageView = NSImageView()
        imageView.image = NSImage(named: "duplicate_main")
        let button = KXViewHelper.createNormalGreenButton(20, title: KXL("KXDuplicateFileNotFoundViewController_initView_button _1", "Duplicate"))
        button.target = self
        button.action = #selector(turnToSelectFileController)
        DFPin(imageView, in: view, [
            imageView.widthAnchor.constraint(equalToConstant: 180),
            imageView.heightAnchor.constraint(equalToConstant: 180),
            imageView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            imageView.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -211),
        ])
        DFPin(descLabel, in: view, [
            descLabel.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -131),
            descLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
        ])
        DFPin(button, in: view, [
            button.widthAnchor.constraint(equalToConstant: 148),
            button.heightAnchor.constraint(equalToConstant: 48),
            button.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -58),
            button.centerXAnchor.constraint(equalTo: view.centerXAnchor),
        ])
        updateText()
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        updateText()
    }

    private func updateText() {
        descLabel.stringValue = isScanCancel
            ? KXL("KXDuplicateFileNotFoundViewController_viewWillAppear_descLabel_1", "Duplicate")
            : KXL("KXDuplicateFileNotFoundViewController_viewWillAppear_descLabel_2", "Duplicate")
    }

    @objc private func turnToSelectFileController() {
        dfTool?.showBaseViewController()
    }
}

/// Port of KXDuplicateCleanViewController: Trash progress.
final class DFCleanViewController: DFBaseViewController, DFItemManagerDelegate {
    private let table = "Duplicate"
    private let cleanProgressView = KXProgressView(frame: NSRect(x: 61, y: 192, width: 300, height: 5))
    private let cleanProgressCircleView = NSImageView()
    private var cleanProgressTextField: NSTextField!

    override func loadView() {
        view = NSView(frame: NSRect(origin: .zero, size: KXToolPage.size))
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        setProgressViews()
        setupTextViews()
        cleanProgressView.value = 0
    }

    private func setupTextViews() {
        let titleLabel = KXViewHelper.createNormalLabel(32, fontColor: KXAppThemeHelper.getTitleColor())
        titleLabel.stringValue = KXL("KXDuplicateCleanViewController_setupTextViews_titleLabel_1", table)
        cleanProgressTextField = KXViewHelper.createNormalLabel(12, fontColor: NSColor(hex: 0x94979B))
        cleanProgressTextField.font = NSFontHelper.getLightSystemFont(12)
        cleanProgressTextField.lineBreakMode = .byTruncatingMiddle
        let cancelButton = KXBorderButton()
        cancelButton.title = KXL("KXDuplicateScanViewController_setupTextViews_cancelButton_2", table)
        cancelButton.target = self
        cancelButton.action = #selector(cancelButtonClick)
        cancelButton.font = .systemFont(ofSize: 12)
        DFPin(titleLabel, in: view, [
            titleLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            titleLabel.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -128),
        ])
        DFPin(cleanProgressTextField, in: view, [
            cleanProgressTextField.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -96),
            cleanProgressTextField.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            cleanProgressTextField.widthAnchor.constraint(lessThanOrEqualToConstant: 380),
        ])
        DFPin(cancelButton, in: view, [
            cancelButton.widthAnchor.constraint(equalToConstant: 60),
            cancelButton.heightAnchor.constraint(equalToConstant: 24),
            cancelButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor, constant: 2),
            cancelButton.leftAnchor.constraint(equalTo: titleLabel.rightAnchor, constant: 16),
        ])
    }

    private func setProgressViews() {
        cleanProgressCircleView.image = NSImage(named: "duplicate_main")
        cleanProgressView.minValue = 0
        cleanProgressView.maxValue = 1
        cleanProgressView.value = 0
        cleanProgressView.wantsLayer = true
        DFPin(cleanProgressCircleView, in: view, [
            cleanProgressCircleView.widthAnchor.constraint(equalToConstant: 180),
            cleanProgressCircleView.heightAnchor.constraint(equalToConstant: 180),
            cleanProgressCircleView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            cleanProgressCircleView.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -200),
        ])
        DFPin(cleanProgressView, in: view, [
            cleanProgressView.widthAnchor.constraint(equalToConstant: 300),
            cleanProgressView.heightAnchor.constraint(equalToConstant: 5),
            cleanProgressView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            cleanProgressView.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -77),
        ])
    }

    @objc private func cancelButtonClick() {
        dfTool?.itemManager.cancelCleaning()
    }

    // MARK: DFItemManagerDelegate

    nonisolated func cleanDuplicateItemBegin() {}

    nonisolated func cleanDuplicateItem(_ path: String, currentIndex index: Int, totalItemCounts total: Int) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let progress = min(1, max(0, Float(index + 1) / Float(max(total, 1))))
            self.cleanProgressView.value = progress
            self.cleanProgressTextField.stringValue = path
        }
    }

    nonisolated func cleanDuplicateItemEnd(_ cleanSize: UInt64) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let controller = DFCleanResultViewController()
            controller.cleanSize = Double(cleanSize)
            self.dfTool?.setContentController(controller)
        }
    }
}

/// Port of KXDuplicateCleanResultViewController.
final class DFCleanResultViewController: DFBaseViewController {
    private let table = "Duplicate"
    var cleanSize: Double = 0
    private let imageView = NSImageView()
    private var cleanTitleLabel: NSTextField!
    private var cleanSubTitleLabel: NSTextField!

    override func loadView() {
        view = NSView(frame: NSRect(origin: .zero, size: KXToolPage.size))
        title = ""
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        imageView.image = NSImage(named: "icon_duplicate_clean_complete")
        imageView.imageScaling = .scaleProportionallyUpOrDown
        cleanTitleLabel = KXViewHelper.createNormalLabel(32, fontColor: KXAppThemeHelper.getTitleColor())
        cleanTitleLabel.stringValue = KXL("KXDuplicateCleanResultViewController_initView_cleanTitleLabel_1", table)
        cleanSubTitleLabel = KXViewHelper.createNormalLabel(14, fontColor: NSColor(hex: 0x94979b), fonttype: .light)
        cleanSubTitleLabel.stringValue = KXL("KXDuplicateCleanResultViewController_initView_cleanSubTitleLabel_2", table)
        let cleanButton = KXViewHelper.createNormalGreenButton(20, title: KXL("KXDuplicateCleanResultViewController_initView_cleanButton _3", table))
        cleanButton.target = self
        cleanButton.action = #selector(turnToSelectFileController)
        DFPin(imageView, in: view, [
            imageView.widthAnchor.constraint(equalToConstant: 180),
            imageView.heightAnchor.constraint(equalToConstant: 180),
            imageView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            imageView.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -211),
        ])
        DFPin(cleanTitleLabel, in: view, [
            cleanTitleLabel.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -156),
            cleanTitleLabel.centerXAnchor.constraint(equalTo: imageView.centerXAnchor),
        ])
        DFPin(cleanSubTitleLabel, in: view, [
            cleanSubTitleLabel.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -131),
            cleanSubTitleLabel.centerXAnchor.constraint(equalTo: imageView.centerXAnchor),
        ])
        DFPin(cleanButton, in: view, [
            cleanButton.widthAnchor.constraint(equalToConstant: 148),
            cleanButton.heightAnchor.constraint(equalToConstant: 48),
            cleanButton.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -58),
            cleanButton.centerXAnchor.constraint(equalTo: imageView.centerXAnchor),
        ])
        updateText()
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        updateText()
    }

    private func updateText() {
        if cleanSize > 0 {
            let numberString = DFSizeHelper.getFileSizeStringBySize(cleanSize)
            let totalString = KXLF("KXDuplicateCleanResultViewController_viewWillAppear_NSString_1", table, numberString)
            let attributed = NSMutableAttributedString(string: totalString, attributes: [
                .foregroundColor: NSColor(hex: 0x94979B), .font: NSFontHelper.getLightSystemFont(14),
            ])
            attributed.addAttributes([.foregroundColor: NSColor(hex: 0x04D999)],
                                     range: NSRange(location: 0, length: (numberString as NSString).length))
            cleanSubTitleLabel.attributedStringValue = attributed
        } else {
            cleanSubTitleLabel.stringValue = KXL("KXDuplicateCleanResultViewController_viewWillAppear_cleanSubTitleLabel_2", table)
        }
    }

    @objc private func turnToSelectFileController() {
        dfTool?.showBaseViewController()
    }
}

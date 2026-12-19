// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of KXBigMainViewController (+ KXBigMainViewController.xib): start page, scanning
/// page and "no result" page.
final class BFMainViewController: BFBaseViewController, BFLargeOldScannerDelegate {
    private let table = "BigFile"

    // Shared with the scan thread through the nonisolated scanner callbacks (as in the original).
    private nonisolated(unsafe) var isStopScan = false
    private nonisolated(unsafe) var scanEnd = false
    private var startScanTime: CFAbsoluteTime = 0
    private var loopCount = 0
    private var scanProgressTimer: Timer?
    private var scanPathTimer: Timer?
    private var scanPath: String?
    // Set before the scan starts; read by largeOldFileSearchEnd on the scan thread.
    private nonisolated(unsafe) var largeOldScanner: BFLargeOldScanner?

    private var startView: NSView!
    private var scanView: NSView!
    private var noResultView: NSView!
    private var scanTitleLabel: NSTextField!
    private var scanProgressView: KXProgressView!
    private var scanPathLabel: NSTextField!
    private var picView: NSImageView!
    private var mainViewBtn: KXRectangleButton!
    private var noResultTitleLabel: NSTextField!
    private var noResultDescLabel: NSTextField!
    private var scanDoneBtn: KXRectangleButton!
    private var cancelBtn: KXBorderButton!

    override func loadView() {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 780, height: 482))
        view.autoresizingMask = [.maxXMargin, .minYMargin]
        self.view = view
        buildStartView()
        buildScanView()
        buildNoResultView()
    }

    private func makePage() -> NSView {
        let page = NSView(frame: NSRect(x: 0, y: 0, width: 780, height: 482))
        page.autoresizingMask = [.maxXMargin, .minYMargin]
        return page
    }

    private func makeRectangleButton(_ frame: NSRect, title: String, action: Selector) -> KXRectangleButton {
        let button = KXRectangleButton(frame: frame)
        button.focusRingType = .none
        button.bezelStyle = .shadowlessSquare
        button.imagePosition = .imageOverlaps
        button.font = .systemFont(ofSize: 20)
        button.title = title
        button.target = self
        button.action = action
        button.autoresizingMask = [.maxXMargin, .minYMargin]
        return button
    }

    private func buildStartView() {
        startView = makePage()
        view.addSubview(startView)
        // mainVIewTitleLabel / mainViewDescLabel are hidden by the KoiX start page.
        mainViewBtn = makeRectangleButton(NSRect(x: 72, y: 201, width: 148, height: 48),
                                          title: KXL("KXBigMainViewController_initViewText_mainViewBtn_2", table),
                                          action: #selector(startScanAction(_:)))
        startView.addSubview(mainViewBtn)
    }

    private func buildScanView() {
        scanView = makePage()
        picView = NSImageView(frame: NSRect(x: 300, y: 200, width: 180, height: 180))
        picView.imageScaling = .scaleProportionallyDown
        picView.image = NSImage(named: "big_file_icon")
        picView.autoresizingMask = [.maxXMargin, .minYMargin]
        scanView.addSubview(picView)

        scanTitleLabel = BFMakeLabel(NSRect(x: 274, y: 128, width: 231, height: 39),
                                     KXL("KXBigMainViewController_initViewText_scanTitleLabel_3", table),
                                     font: .systemFont(ofSize: 32), color: NSColor(calibratedWhite: 0.2, alpha: 1))
        scanView.addSubview(scanTitleLabel)

        cancelBtn = KXBorderButton(frame: NSRect(x: 520, y: 135, width: 60, height: 24))
        cancelBtn.title = KXL("KXBigMainViewController_initViewText_cancelBtn_4", table)
        cancelBtn.font = NSFontHelper.getLightSystemFont(12)
        cancelBtn.target = self
        cancelBtn.action = #selector(cancelScanAction(_:))
        scanView.addSubview(cancelBtn)

        scanPathLabel = BFMakeLabel(NSRect(x: 240, y: 96, width: 300, height: 17), "",
                                    font: NSFontHelper.getLightSystemFont(12), color: NSColor(hex: 0x7E7E7E),
                                    alignment: .center, lineBreak: .byTruncatingMiddle)
        scanView.addSubview(scanPathLabel)

        scanProgressView = KXProgressView(frame: NSRect(x: 240, y: 77, width: 300, height: 5))
        scanProgressView.autoresizingMask = [.maxXMargin, .minYMargin]
        scanView.addSubview(scanProgressView)

        // setupViews (Masonry): title centred under the picture, cancel button right of it.
        scanTitleLabel.translatesAutoresizingMaskIntoConstraints = false
        cancelBtn.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            scanTitleLabel.centerXAnchor.constraint(equalTo: scanView.centerXAnchor),
            scanTitleLabel.topAnchor.constraint(equalTo: picView.bottomAnchor, constant: 35),
            cancelBtn.centerYAnchor.constraint(equalTo: scanTitleLabel.centerYAnchor),
            cancelBtn.leftAnchor.constraint(equalTo: scanTitleLabel.rightAnchor, constant: 20),
            cancelBtn.widthAnchor.constraint(equalToConstant: 60),
            cancelBtn.heightAnchor.constraint(equalToConstant: 24),
        ])
    }

    private func buildNoResultView() {
        noResultView = makePage()
        let image = NSImageView(frame: NSRect(x: 300, y: 211, width: 180, height: 180))
        image.imageScaling = .scaleProportionallyDown
        image.image = NSImage(named: "big_file_icon")
        image.autoresizingMask = [.maxXMargin, .minYMargin]
        noResultView.addSubview(image)

        noResultTitleLabel = BFMakeLabel(NSRect(x: 18, y: 156, width: 744, height: 39), "",
                                         font: .systemFont(ofSize: 32), color: NSColor(calibratedWhite: 0.2, alpha: 1),
                                         alignment: .center)
        noResultView.addSubview(noResultTitleLabel)

        noResultDescLabel = BFMakeLabel(NSRect(x: 73, y: 131, width: 599, height: 18),
                                        KXL("KXBigMainViewController_initViewText_noResultDescLabel_5", table),
                                        font: NSFontHelper.getLightSystemFont(14), color: NSColor(hex: 0x7E7E7E),
                                        alignment: .center)
        noResultView.addSubview(noResultDescLabel)

        scanDoneBtn = makeRectangleButton(NSRect(x: 316, y: 58, width: 148, height: 48),
                                          title: KXL("KXBigMainViewController_initViewText_scanDoneBtn_6", table),
                                          action: #selector(doneAction(_:)))
        noResultView.addSubview(scanDoneBtn)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        setTitleColorForTextField(scanTitleLabel)
        view.addSubview(scanView)
        view.addSubview(noResultView)
        showStartView()

        let title = KXLocalized("大文件", "Large Files")
        KXToolUI.launch(in: startView, title: title, headline: KXLocalized("找出占空间的大文件", "Find large files"),
                        description: KXLocalized("按大小或类型筛选，预览后再选择要清理的文件。",
                                                 "Filter by size or type and preview files before removing them."),
                        button: mainViewBtn, picker: nil, scopes: [
                            ["folder", KXLocalized("用户文件夹", "Home folder"), NSHomeDirectory()],
                            ["doc", KXLocalized("文件大小", "File size"), KXLocalized("50 MB 以上", "50 MB and larger")],
                        ])
        KXToolUI.status(in: scanView, title: title)
        KXToolUI.status(in: noResultView, title: title)
    }

    func showStartView() {
        loopCount = 0
        scanProgressView.value = 0
        startView.isHidden = false
        scanView.isHidden = true
        noResultView.isHidden = true
    }

    private func showScanningView() {
        startView.isHidden = true
        scanView.isHidden = false
        noResultView.isHidden = true
    }

    private func showNoResultView() {
        startView.isHidden = true
        scanView.isHidden = true
        noResultView.isHidden = false
        noResultTitleLabel.stringValue = isStopScan
            ? KXL("KXBigMainViewController_showNoResultView__noResultTitleLabel_1", table)
            : KXL("KXBigMainViewController_showNoResultView__noResultTitleLabel_2", table)
        setTitleColorForTextField(noResultTitleLabel)
    }

    @objc private func updateProgressValue() {
        if loopCount > 50 || scanProgressView.value > 0.5 {
            scanProgressTimer?.invalidate()
            scanProgressTimer = nil
            return
        }
        if loopCount % 10 == 0 && loopCount != 0 {
            scanProgressTimer?.fireDate = Date(timeIntervalSinceNow: 5)
        }
        let value = Float(0.01 * Double(loopCount))
        if scanProgressView.value < value {
            scanProgressView.value = value
        }
        loopCount += 1
    }

    @objc private func updateScanPath() {
        guard let scanPath else { return }
        scanPathLabel.stringValue = scanPath
    }

    private func invalidateTimers() {
        scanPathTimer?.invalidate()
        scanPathTimer = nil
        scanProgressTimer?.invalidate()
        scanProgressTimer = nil
    }

    // MARK: user action

    @objc private func startScanAction(_ sender: Any?) {
        showScanningView()
        isStopScan = false
        scanEnd = false
        startScanTime = CFAbsoluteTimeGetCurrent()
        scanPath = NSHomeDirectory()

        BFLargeOldManager.sharedManager().removeAllResult()
        let scanner = BFLargeOldScanner()
        largeOldScanner = scanner
        scanner.start(self, path: NSHomeDirectory(), excludeArray: nil)

        invalidateTimers()
        scanProgressTimer = Timer.scheduledTimer(timeInterval: 0.2, target: self, selector: #selector(updateProgressValue),
                                                 userInfo: nil, repeats: true)
        scanPathTimer = Timer.scheduledTimer(timeInterval: 0.2, target: self, selector: #selector(updateScanPath),
                                             userInfo: nil, repeats: true)
    }

    /// The original spun the run loop until the scan thread ended; the end callback already
    /// hops to the main queue, so the page simply changes when it arrives.
    @objc private func cancelScanAction(_ sender: Any?) {
        isStopScan = true
        largeOldScanner?.stopScan()
    }

    @objc private func doneAction(_ sender: Any?) {
        showStartView()
    }

    // MARK: BFLargeOldScannerDelegate

    nonisolated func largeOldFileSearchEnd() {
        scanEnd = true
        let manager = BFLargeOldManager.sharedManager()
        let array = largeOldScanner?.result() ?? []
        for item in array {
            // Cloud drive files may not use local disk space: check the real usage with du.
            if item.filePath.contains("OneDrive") || item.filePath.contains("Dropbox") {
                if let result = KXShellExcuteHelper.executeLaunchPath("/usr/bin/du", arguments: ["-m", item.filePath]) {
                    let first = result.components(separatedBy: "\t").first ?? ""
                    if (Int(first.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0) < 50 {
                        continue
                    }
                }
            }
            manager.addLargeOldItem(item.filePath, fileSize: item.fileSize, accessTime: item.lastAccessTime)
        }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.invalidateTimers()
            if array.isEmpty {
                self.showNoResultView()
            } else {
                self.bfWindowController?.showResultView()
            }
        }
    }

    @discardableResult
    nonisolated func progressRate(_ value: Float, path: String?) -> Bool {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if value != 0 { self.scanProgressView.value = value }
            if let path { self.scanPath = path }
        }
        return isStopScan
    }

    // MARK: window event

    override func windowWillClose() {
        largeOldScanner?.stopScan()
        isStopScan = true
        invalidateTimers()
    }
}

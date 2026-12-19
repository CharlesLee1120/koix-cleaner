// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

private let SATable = "SpaceAnalyse"
/// Scan root (kSpaceStartPath).
let SASpaceStartPath = "/"

/// Port of KXSpaceBaseViewController.
class SASpaceBaseViewController: NSViewController {
    func windowWillClose() {}

    override func viewWillLayout() {
        super.viewWillLayout()
        view.wantsLayer = true
        view.layer?.backgroundColor = (isDarkMode() ? NSColor(hex: 0x242633) : NSColor.white).cgColor
    }

    func isDarkMode() -> Bool {
        NSApp.effectiveAppearance.kxIsDark
    }
}

@MainActor
protocol SASpaceMainViewControllerDelegate: AnyObject {
    func spaceMainViewControllerEnd(_ topItem: SAItem?)
}

/// Port of KXSpaceMainViewController (+ KXSpaceMainViewController.xib): start page and scanning page.
final class SASpaceMainViewController: SASpaceBaseViewController, SAFileScanManagerDelegate, NSOpenSavePanelDelegate {
    weak var delegete: SASpaceMainViewControllerDelegate?
    /// Called to switch the window to the result page (port of `[windowController showResultView]`).
    var showResultView: (() -> Void)?

    let scanView = NSView(frame: NSRect(x: 0, y: 0, width: 1056, height: 640))
    let startView = NSView(frame: NSRect(x: 0, y: 0, width: 1056, height: 640))

    private var mainViewTitle: NSTextField!
    private var mainViewDesc: NSTextField!
    private var mainViewStartButton: KXRectangleButton!
    private var scanViewTitle: NSTextField!
    private var scanViewDesc: NSTextField!
    private var scanViewImageView: NSImageView!
    private var scanViewProgressView: KXProgressView!
    private var scanViewCancelButton: KXBorderButton!

    private let scanManager = SAFileScanManager()
    private var timer: Timer?
    private var finishTimer: Timer?
    private var animateCount = 0
    private var timerNum = 0
    private var isRestart = false

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 1056, height: 640))
        view.autoresizingMask = [.maxXMargin, .minYMargin]
        buildStartView()
        buildScanView()
    }

    // MARK: xib

    private func buildStartView() {
        startView.autoresizingMask = [.maxXMargin, .minYMargin]
        view.addSubview(startView)

        mainViewTitle = NSTextField(labelWithString: "磁盘空间分析")
        mainViewTitle.frame = NSRect(x: 68, y: 510, width: 198, height: 45)
        mainViewTitle.font = .systemFont(ofSize: 32)
        mainViewTitle.textColor = .labelColor
        mainViewTitle.lineBreakMode = .byClipping
        startView.addSubview(mainViewTitle)

        mainViewDesc = NSTextField(labelWithString: "全面分析磁盘使用情况")
        mainViewDesc.frame = NSRect(x: 68, y: 486, width: 168, height: 22)
        mainViewDesc.font = .systemFont(ofSize: 16)
        mainViewDesc.textColor = NSColor(calibratedRed: 0.494, green: 0.494, blue: 0.494, alpha: 1)
        mainViewDesc.lineBreakMode = .byClipping
        startView.addSubview(mainViewDesc)

        mainViewStartButton = KXRectangleButton(frame: NSRect(x: 70, y: 374, width: 144, height: 48))
        mainViewStartButton.title = "开始扫描"
        mainViewStartButton.font = .systemFont(ofSize: 20)
        mainViewStartButton.focusRingType = .none
        mainViewStartButton.target = self
        mainViewStartButton.action = #selector(startScanBtn(_:))
        startView.addSubview(mainViewStartButton)
    }

    private func buildScanView() {
        scanView.autoresizingMask = [.maxXMargin, .minYMargin]

        scanViewImageView = NSImageView(frame: NSRect(x: 438, y: 320, width: 180, height: 180))
        scanViewImageView.imageScaling = .scaleProportionallyDown
        scanViewImageView.image = NSImage(named: "ani_scanning_00000")
        scanView.addSubview(scanViewImageView)

        scanViewTitle = NSTextField(labelWithString: "正在扫描Macintosh HD")
        scanViewTitle.frame = NSRect(x: 326, y: 164, width: 404, height: 45)
        scanViewTitle.font = .systemFont(ofSize: 32)
        scanViewTitle.alignment = .center
        scanViewTitle.lineBreakMode = .byClipping
        scanView.addSubview(scanViewTitle)

        scanViewCancelButton = KXBorderButton(frame: NSRect(x: 744, y: 175, width: 60, height: 24))
        scanViewCancelButton.title = "取消"
        scanViewCancelButton.target = self
        scanViewCancelButton.action = #selector(cancelScanBtn(_:))
        scanView.addSubview(scanViewCancelButton)

        scanViewDesc = NSTextField(labelWithString: "scanning")
        scanViewDesc.frame = NSRect(x: 296, y: 139, width: 464, height: 17)
        scanViewDesc.font = .systemFont(ofSize: 12)
        scanViewDesc.alignment = .center
        scanViewDesc.textColor = NSColor(calibratedRed: 0.494, green: 0.494, blue: 0.494, alpha: 1)
        scanViewDesc.lineBreakMode = .byCharWrapping
        scanViewDesc.cell?.truncatesLastVisibleLine = true
        scanView.addSubview(scanViewDesc)

        scanViewProgressView = KXProgressView(frame: NSRect(x: 378, y: 120, width: 300, height: 5))
        scanView.addSubview(scanViewProgressView)
    }

    // MARK: life cycle

    override func viewDidLoad() {
        super.viewDidLoad()
        setupViews()
        initView()
        mainViewTitle.isHidden = true
        mainViewDesc.isHidden = true
        let title = KXLocalized("空间分析", "Disk Analyzer")
        let disk = try? FileManager.default.attributesOfFileSystem(forPath: SASpaceStartPath)
        let capacity = (disk?[.systemSize] as? NSNumber)?.int64Value ?? 0
        let free = (disk?[.systemFreeSize] as? NSNumber)?.int64Value ?? 0
        KXToolUI.launch(in: startView, title: title,
                        headline: KXLocalized("看看磁盘空间用在哪儿", "Explore disk usage"),
                        description: KXLocalized("用色块对比文件大小，逐层查看文件夹的空间占用。",
                                                 "Compare file sizes on a map and explore folders in detail."),
                        button: mainViewStartButton, picker: nil, scopes: [
                            ["internaldrive", KXLocalized("磁盘容量", "Capacity"), KXSize(capacity)],
                            ["chart.pie", KXLocalized("可用空间", "Available"), KXSize(free)],
                        ])
        KXToolUI.status(in: scanView, title: title)
    }

    override func viewWillLayout() {
        super.viewWillLayout()
        setupViews()
    }

    private func setupViews() {
        scanViewTitle.textColor = SAThemeManager.cureentTheme() ? .white : NSColor(hex: 0x515151)
    }

    private func initView() {
        scanManager.delegate = self
        mainViewTitle.stringValue = KXL("Disk Analyzer", SATable)
        mainViewDesc.stringValue = KXL("Visually analyze file occupancy and explore storage conditions", SATable)
        mainViewStartButton.title = KXL("Start", SATable)
        scanViewTitle.stringValue = KXL("Scanning Macintosh HD", SATable)
        scanViewCancelButton.title = KXL("Cancel", SATable)
        view.addSubview(scanView)
        scanViewProgressView.value = 0
        showStartView()
    }

    func showStartView() {
        startView.isHidden = false
        scanView.isHidden = true
        stopScanTimer()
    }

    func restartScan() {
        isRestart = true
        scanManager.startWithRootPath(SASpaceStartPath)
        showScanView()
    }

    private func showScanView() {
        startView.isHidden = true
        scanView.isHidden = false
        stopScanTimer()
        let t = Timer(timeInterval: 1.0 / 25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.startLoadView() }
        }
        RunLoop.current.add(t, forMode: .common)
        timer = t
        t.fire()
    }

    private func stopScanTimer() {
        timer?.invalidate()
        timer = nil
        timerNum = 0
    }

    private func startLoadView() {
        timerNum += 1
        scanViewImageView.image = NSImage(named: String(format: "ani_scanning_000%02ld", timerNum % 30))
    }

    private func startFinishAni() {
        scanViewsIsHidden(true)
        finishTimer?.invalidate()
        let t = Timer(timeInterval: 1.0 / 25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshAnimateState() }
        }
        RunLoop.current.add(t, forMode: .common)
        finishTimer = t
        t.fire()
    }

    private func refreshAnimateState() {
        if animateCount > 49 {
            finishTimer?.invalidate()
            finishTimer = nil
            enterResultView()
            animateCount = 0
            return
        }
        scanViewImageView.image = NSImage(named: String(format: "ani_scan_finish_000%02d", animateCount))
        animateCount += 1
    }

    private func scanViewsIsHidden(_ result: Bool) {
        scanViewTitle.isHidden = result
        scanViewDesc.isHidden = result
        scanViewCancelButton.isHidden = result
        scanViewProgressView.isHidden = result
    }

    private func enterResultView() {
        let topItem = scanManager.topItem
        scanManager.topItem = nil
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.showResultView?()
            self.scanViewsIsHidden(false)
            self.scanViewImageView.image = NSImage(named: "ani_scanning_00000")
            self.delegete?.spaceMainViewControllerEnd(topItem)
        }
    }

    private func stopScanAlert(closeWindow: Bool) {
        guard let window = view.window else { return }
        let alert = NSAlert()
        alert.addButton(withTitle: KXL("Continue", SATable))
        alert.addButton(withTitle: KXL("Stop", SATable))
        alert.messageText = KXL("Stop the scanning？", SATable)
        alert.informativeText = KXL("It will discard all current progress.", SATable)
        alert.beginSheetModal(for: window) { [weak self] returnCode in
            guard let self, returnCode == .alertSecondButtonReturn else { return }
            self.scanManager.cancel()
            self.stopScanTimer()
            if closeWindow { self.view.window?.close() }
        }
    }

    /// Port of -SpaceMainWindowShouldClose.
    func spaceMainWindowShouldClose() {
        stopScanAlert(closeWindow: true)
    }

    // MARK: permission panel

    private func showOpenPanelGetPermission() {
        guard let window = view.window else { return }
        let userPath = "/"
        let openDlg = NSOpenPanel()
        openDlg.allowsMultipleSelection = true
        openDlg.canChooseDirectories = true
        openDlg.canChooseFiles = true
        openDlg.prompt = KXL("Grant access", SATable)
        openDlg.delegate = self
        openDlg.message = KXL("Please authorize access to Macintosh HD to continue", SATable)
        openDlg.directoryURL = URL(fileURLWithPath: userPath)
        openDlg.beginSheetModal(for: window) { result in
            guard result == .OK, let path = openDlg.urls.first?.path else { return }
            if path == userPath || path.hasSuffix(userPath) {
                _ = KXBookMark.defaultShareBookmark().saveBookmarkWithFilePath(userPath)
            }
        }
    }

    func panel(_ sender: Any, shouldEnable url: URL) -> Bool {
        url.path == "/" || url.path.hasSuffix("/")
    }

    func panel(_ sender: Any, validate url: URL) throws {
        if !(url.path == "/" || url.path.hasSuffix("/")) {
            throw CocoaError(.userCancelled)
        }
    }

    // MARK: actions

    @objc private func startScanBtn(_ sender: Any?) {
        let userPath = "/"
        let isUserGiveFullPathPermission = KXBookMark.defaultShareBookmark().accessingSecurityScopedResourceWithFilePath(userPath)
        let fullDiskAccess = KXFullDiskAccessManager.getFullDiskAuthorationStatus() == .authorized
        if !isUserGiveFullPathPermission && !fullDiskAccess {
            showOpenPanelGetPermission()
            return
        }
        scanManager.startWithRootPath(SASpaceStartPath)
        showScanView()
    }

    @objc private func cancelScanBtn(_ sender: Any?) {
        stopScanAlert(closeWindow: false)
    }

    // MARK: SAFileScanManagerDelegate

    nonisolated func progressRate(_ value: Float, progressStr path: String) {
        let valueNew = min(value, 1)
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.scanViewProgressView.value = valueNew
            self.scanViewDesc.stringValue = path
        }
    }

    nonisolated func end() {
        DispatchQueue.main.async { [weak self] in self?.stopScanTimer() }
        if scanManager.isCancel {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.showStartView()
                self.scanManager.topItem = nil
                self.scanManager.isCancel = false
            }
            return
        }
        // Sizes and sort order are computed here, on the scan queue.
        if let top = scanManager.topItem {
            top.sizeInBytes = top.calculateSizeInBytesRecursively()
            top.compareChild()
        }
        DispatchQueue.main.async { [weak self] in self?.startFinishAni() }
    }

    // MARK: over

    override func windowWillClose() {
        stopScanTimer()
        finishTimer?.invalidate()
        finishTimer = nil
        animateCount = 0
    }
}

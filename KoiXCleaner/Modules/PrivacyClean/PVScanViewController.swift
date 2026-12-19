// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of PrivacyScanViewController: progress page for both scanning and cleaning.
final class PVScanViewController: KXBaseViewController, PVScanDelegate {
    /// 保证扫描时间大于 Max_Process_Time
    private static let maxProcessTime: CFAbsoluteTime = 1.0

    private let scanType: PVScanType
    private var scanProgressView: KXProgressView!
    private let scanProgressImageView = NSImageView()
    private var scanProgressTextField: NSTextField!
    private var manager: PVPrivacyDataManager?
    private var process: Float = 0
    private var timer: Timer?
    private var startTime: CFAbsoluteTime = 0
    private var resultData: PVPrivacyData?

    init(_ type: PVScanType) {
        scanType = type
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 780, height: 482))
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        setProgressViews()
        setupTextViews()
        KXToolUI.status(in: view, title: KXLocalized("隐私清理", "Privacy"))
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        resetDataAndStopTimer()
    }

    // MARK: start

    /// 开始扫描
    func startToScan() {
        let manager = PVPrivacyDataManager()
        manager.delegate = self
        self.manager = manager
        let apps = PVPrivacyDataManager.installedAndRunningBrowserApps()
        startTimer()
        startToInnerScan(apps, needKill: false)
    }

    func startToInnerScan(_ apps: [PVBrowserApp], needKill killFlag: Bool) {
        manager?.killAppsAndToScan(apps, needKill: killFlag)
    }

    /// 开始清理
    func startToClean(with data: PVPrivacyData?, runningApps apps: [PVBrowserApp]?, needKill killFlag: Bool) {
        startTimer()
        let manager = PVPrivacyDataManager()
        manager.delegate = self
        self.manager = manager
        manager.killAppAndClean(with: data, runningApps: apps, needKill: killFlag)
    }

    func cancelScanPrivateData() {
        resetDataAndStopTimer()
        view.window?.close()
    }

    func resetDataAndStopTimer() {
        manager = nil
        process = 0
        resultData = nil
        cancelTimerIfNeeded()
    }

    private func startTimer() {
        cancelTimerIfNeeded()
        startTime = CFAbsoluteTimeGetCurrent()
        timer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in self?.showProcess() }
    }

    private func cancelTimerIfNeeded() {
        timer?.invalidate()
        timer = nil
    }

    private func showProcess() {
        scanProgressView.value = process
        guard CFAbsoluteTimeGetCurrent() - startTime >= Self.maxProcessTime else { return }
        if process >= 1.0, resultData != nil {
            cancelTimerIfNeeded()
            turnToNextController()
        }
    }

    // MARK: views

    private func setupTextViews() {
        let titleLabel = KXViewHelper.createNormalLabel(32, fontColor: KXAppThemeHelper.getTitleColor())
        switch scanType {
        case .get: titleLabel.stringValue = KXL("PrivacyScanViewController_setupTextViews_titleLabel_1", "Privacy")
        case .clean: titleLabel.stringValue = KXL("PrivacyScanViewController_setupTextViews_titleLabel_2", "Privacy")
        }
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(titleLabel)

        let progressLabel = KXViewHelper.createNormalLabel(12, fontColor: NSColor(hex: 0x94979B))
        progressLabel.font = NSFontHelper.getLightSystemFont(12)
        progressLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(progressLabel)
        scanProgressTextField = progressLabel

        NSLayoutConstraint.activate([
            titleLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            titleLabel.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -128),
            progressLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            progressLabel.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -96),
        ])
    }

    private func setProgressViews() {
        scanProgressImageView.image = NSImage(named: "KXStar")
        scanProgressImageView.imageScaling = .scaleProportionallyUpOrDown
        // 180×180, centered, bottom 200
        scanProgressImageView.frame = NSRect(x: (view.bounds.width - 180) / 2, y: 200, width: 180, height: 180)
        scanProgressImageView.autoresizingMask = [.minXMargin, .maxXMargin]
        view.addSubview(scanProgressImageView)

        // 300×5, centered, bottom 77 (KXProgressView lays out its layers at init, so size it now)
        let progress = KXProgressView(frame: NSRect(x: (view.bounds.width - 300) / 2, y: 77, width: 300, height: 5))
        progress.minValue = 0
        progress.maxValue = 1
        progress.value = 0
        progress.wantsLayer = true
        progress.autoresizingMask = [.minXMargin, .maxXMargin]
        view.addSubview(progress)
        scanProgressView = progress
    }

    // MARK: PVScanDelegate

    nonisolated func scanStart() {
        DispatchQueue.main.async { self.scanProgressView.value = 0 }
    }

    nonisolated func scanEnd(_ privacyData: PVPrivacyData?) {
        // The scanner is done with the result; from here on only the main thread uses it.
        nonisolated(unsafe) let result = privacyData
        DispatchQueue.main.async {
            self.process = 1.0
            self.resultData = result
        }
    }

    nonisolated func scanProcess(_ processValue: Double, text progressText: String?) {
        DispatchQueue.main.async {
            self.process = Float(processValue)
            if let progressText { self.scanProgressTextField.stringValue = progressText }
        }
    }

    private func turnToNextController() {
        process = 1.0
        scanProgressView.value = 1
        guard let windowController = view.window?.windowController as? PVWindowController else { return }
        switch scanType {
        case .get: windowController.showDataResultViewController(resultData)
        case .clean: windowController.showCleanResultViewController(resultData)
        }
    }
}

// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of ToolCongireDelegate: opens the windows the popover hosts in the monitor.
@MainActor
protocol MONToolConfigureDelegate: AnyObject {
    func showHardwareWindow()
}

/// Port of KXSystemFeatureViewController: the "系统功能" tab (CPU temperature, fan, disk usage,
/// network speed chart and the privacy protection cards). 340 x 330, non-flipped.
final class MONSystemFeatureViewController: NSViewController {
    weak var delegate: MONToolConfigureDelegate?

    private(set) var downSpeedPlotView: MONNetworkPlotView!
    private(set) var upSpeedPlotView: MONNetworkPlotView!
    private var upSpeedLabel: NSTextField!
    private var downSpeedLabel: NSTextField!
    private var upSpeedKbLabel: NSTextField!
    private var downSpeedKbLabel: NSTextField!
    private var fanSpeedText: NSTextField!
    private var cpuTemperatureText: NSTextField!
    private var diskUsageText: NSTextField!
    private var diskSizeLabel: NSTextField!
    private var divideView: NSView!
    private var guideView: MONPPOneClickGuideView?
    private var cameraComponentView: MONPPSmallComponentView!
    private var audioComponentView: MONPPSmallComponentView!
    private var screenComponentView: MONPPSmallComponentView!
    private var automaticComponentView: MONPPSmallComponentView!

    private var upObserver: UUID?
    private var downObserver: UUID?
    // Also read by the nonisolated deinit, after the last reference is gone.
    private nonisolated(unsafe) var monitorObservers: [NSObjectProtocol] = []

    var upSpeedHistory: MONValueHistory? {
        didSet {
            if let upObserver { oldValue?.removeObserver(upObserver); self.upObserver = nil }
            if windowVisible { observeHistories() }
        }
    }

    var downSpeedHistory: MONValueHistory? {
        didSet {
            if let downObserver { oldValue?.removeObserver(downObserver); self.downObserver = nil }
            if windowVisible { observeHistories() }
        }
    }

    var upSpeed: Float = 0 {
        didSet { setSpeed(upSpeed, value: upSpeedLabel, unit: upSpeedKbLabel) }
    }

    var downSpeed: Float = 0 {
        didSet { setSpeed(downSpeed, value: downSpeedLabel, unit: downSpeedKbLabel) }
    }

    private var _windowVisible = false
    var windowVisible: Bool {
        get { _windowVisible }
        set {
            if _windowVisible == newValue { return }
            if newValue { observeHistories() } else { stopObservingHistories() }
            _windowVisible = newValue
        }
    }

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 340, height: 330))
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupNetworkInfoView()
        setupNetworkTrendImageView()
        setupMiscView()
        setupOwlViews()
        initNetworkData()
        setSpeed(upSpeed, value: upSpeedLabel, unit: upSpeedKbLabel)
        setSpeed(downSpeed, value: downSpeedLabel, unit: downSpeedKbLabel)
    }

    override func viewWillAppear() {
        initDiskInfo()
        super.viewWillAppear()
        cameraComponentView.updateUI()
        audioComponentView.updateUI()
        screenComponentView.updateUI()
        automaticComponentView.updateUI()
        if MONOwlBridge.guideViewShowType == .none { guideView?.isHidden = true }
    }

    override func viewWillLayout() {
        super.viewWillLayout()
        KXAppThemeHelper.setDivideLineColorFor(divideView)
    }

    deinit {
        // AppKit releases the controller on the main thread; elsewhere the histories only hold
        // closures with a weak reference, so leaving them is harmless.
        if Thread.isMainThread { MainActor.assumeIsolated { stopObservingHistories() } }
        monitorObservers.forEach { NotificationCenter.default.removeObserver($0) }
    }

    // MARK: monitoring

    func startMonitor() {
        stopMonitor()
        let center = NotificationCenter.default
        monitorObservers = [
            center.addObserver(forName: STATNotification.network, object: nil, queue: nil) { [weak self] note in
                guard let info = note.object as? [String: Any] else { return }
                let up = (info["UpSpeed"] as? NSNumber)?.floatValue ?? 0
                let down = (info["DownSpeed"] as? NSNumber)?.floatValue ?? 0
                DispatchQueue.main.async {
                    self?.upSpeed = up
                    self?.downSpeed = down
                }
            },
            center.addObserver(forName: STATNotification.temperature, object: nil, queue: nil) { [weak self] note in
                self?.receivedTempCpuInfoChanged(note)
            },
            center.addObserver(forName: MONConst.updateDiskInfo, object: nil, queue: nil) { [weak self] note in
                self?.updateDiskInfo(with: note.object as? [String: Any])
            },
            center.addObserver(forName: STATNotification.fan, object: nil, queue: nil) { [weak self] note in
                self?.receivedFanCpuInfoChanged(note)
            },
        ]
    }

    func stopMonitor() {
        monitorObservers.forEach { NotificationCenter.default.removeObserver($0) }
        monitorObservers = []
    }

    // MARK: network

    private func initNetworkData() {
        let refresh: () -> Void = { [weak self] in
            guard let self else { return }
            let displayMax = max(self.upSpeedPlotView.maxValue, self.downSpeedPlotView.maxValue)
            self.downSpeedPlotView.displayMax = displayMax
            self.upSpeedPlotView.displayMax = displayMax
        }
        upSpeedPlotView.onMaxValueChanged = refresh
        downSpeedPlotView.onMaxValueChanged = refresh
        upSpeedPlotView.replaceData(withHistory: upSpeedHistory?.valueArray ?? [])
        downSpeedPlotView.replaceData(withHistory: downSpeedHistory?.valueArray ?? [])
    }

    /// Port of viewDidAppear (called when the bubble shows).
    private func observeHistories() {
        if downObserver == nil, let history = downSpeedHistory {
            downObserver = history.addObserver { [weak self] value in self?.downSpeedPlotView?.feed(MONPointType(max(0, value))) }
        }
        downSpeedPlotView?.replaceData(withHistory: downSpeedHistory?.valueArray ?? [])
        if upObserver == nil, let history = upSpeedHistory {
            upObserver = history.addObserver { [weak self] value in self?.upSpeedPlotView?.feed(MONPointType(max(0, value))) }
        }
        upSpeedPlotView?.replaceData(withHistory: upSpeedHistory?.valueArray ?? [])
    }

    private func stopObservingHistories() {
        if let downObserver { downSpeedHistory?.removeObserver(downObserver) }
        if let upObserver { upSpeedHistory?.removeObserver(upObserver) }
        downObserver = nil
        upObserver = nil
    }

    private func setSpeed(_ bytes: Float, value: NSTextField?, unit: NSTextField?) {
        let (number, unitText) = Self.netSpeedParts(bytes / 1024)
        DispatchQueue.main.async {
            value?.stringValue = String(format: "%0.1f", number)
            unit?.stringValue = unitText
        }
    }

    /// Port of stringArrayFromNetSpeedWithoutSpacing:.
    private static func netSpeedParts(_ value: Float) -> (Float, String) {
        value > 1000 ? (value / 1000, "MB/s") : (value, "KB/s")
    }

    // MARK: disk

    private func initDiskInfo() {
        DispatchQueue.global(qos: .default).async { [weak self] in
            let diskModel = HWDiskModel()
            diskModel.getHardWareInfo()
            for zone in diskModel.diskZoneArr where zone.isMainDisk {
                let used: UInt64 = zone.maxSize > zone.leftSize ? UInt64(zone.maxSize - zone.leftSize) : 0
                if zone.maxSize > 0 {
                    self?.updateDiskInfo(with: ["used": used, "total": UInt64(zone.maxSize)])
                    break
                }
            }
        }
    }

    // Called on the posting (background) thread; only the final UI update hops to main.
    nonisolated private func updateDiskInfo(with dict: [String: Any]?) {
        guard let dict else { return }
        let totalBytes = (dict["total"] as? NSNumber)?.uint64Value ?? (dict["total"] as? UInt64) ?? 0
        let usedBytes = (dict["used"] as? NSNumber)?.uint64Value ?? (dict["used"] as? UInt64) ?? 0
        guard totalBytes > 0 else { return }
        let leftBytes = totalBytes > usedBytes ? totalBytes - usedBytes : 0
        let useRate = Double(usedBytes) / Double(totalBytes)
        let available = MONL("可用"), total = MONL("共")
        let leftString = String.stringFromDiskSize(leftBytes)
        let totalString = String.stringFromDiskSize(totalBytes)
        let text = "\(available) \(leftString) / \(total) \(totalString)" as NSString
        let gray = NSColor(hex: 0x93979B)
        let attr = NSMutableAttributedString(string: text as String)
        let ranges = [
            text.range(of: String.unitStringFromSize(leftBytes, diskMode: true)),
            text.range(of: String.unitStringFromSize(totalBytes, diskMode: true), options: .backwards),
            text.range(of: "/"),
            text.range(of: available),
            text.range(of: total),
        ]
        for range in ranges where range.location != NSNotFound {
            attr.addAttribute(.foregroundColor, value: gray, range: range)
        }
        DispatchQueue.main.async {
            self.diskUsageText?.stringValue = "\(Int((useRate * 100).rounded()))%"
            self.diskSizeLabel?.attributedStringValue = attr
        }
    }

    // MARK: sensors

    nonisolated private func receivedTempCpuInfoChanged(_ note: Notification) {
        let temp = ((note.object as? [String: Any])?["CpuTemp"] as? NSNumber)?.doubleValue ?? 0
        DispatchQueue.main.async {
            self.cpuTemperatureText.textColor = temp < 70 ? KXAppThemeHelper.getTitleColor() : NSColor(hex: 0xE6704C)
            // Some chips return bogus values: show "--".
            self.cpuTemperatureText.stringValue = temp < 10 ? "--°C" : "\(Int(temp))°C"
        }
    }

    nonisolated private func receivedFanCpuInfoChanged(_ note: Notification) {
        var fanSpeed: Float = 0
        if let fans = (note.object as? [String: Any])?["fanArray"] as? [[String: Any]], !fans.isEmpty {
            for fan in fans {
                let speed = (fan["fanSpeed"] as? NSNumber)?.floatValue ?? 0
                fanSpeed = max(fanSpeed, speed)
            }
        }
        DispatchQueue.main.async {
            self.fanSpeedText.textColor = fanSpeed < 3000 ? KXAppThemeHelper.getTitleColor() : NSColor(hex: 0xE6704C)
            self.fanSpeedText.stringValue = "\(Int(fanSpeed)) R"
        }
    }

    // MARK: views

    private func setupNetworkInfoView() {
        let diskContainerView = NSView()
        view.monAdd(diskContainerView)
        let diskImageView = KXViewHelper.createNormalImageView()
        diskImageView.image = NSImage(named: "maindisk")
        diskContainerView.monAdd(diskImageView)
        diskSizeLabel = KXViewHelper.createNormalLabel(14, fontColor: KXAppThemeHelper.getTitleColor())
        diskContainerView.monAdd(diskSizeLabel)
        let diskButton = KXViewHelper.createNormalTextButton(12, title: MONL("硬件详情"), textColor: NSColor(hex: 0x1A83F7))
        diskButton.target = self
        diskButton.action = #selector(clickDiskCheckButton)
        diskContainerView.monAdd(diskButton)

        let infoContainerView = NSView()
        view.monAdd(infoContainerView)
        let iconImageView = KXViewHelper.createNormalImageView()
        iconImageView.image = NSImage(named: "koix_cleaner_network_info")
        infoContainerView.monAdd(iconImageView)
        let upSpeedImageView = KXViewHelper.createNormalImageView()
        upSpeedImageView.image = NSImage(named: "float_arrow_up")
        infoContainerView.monAdd(upSpeedImageView)
        let downSpeedImageView = KXViewHelper.createNormalImageView()
        downSpeedImageView.image = NSImage(named: "float_arrow_down")
        infoContainerView.monAdd(downSpeedImageView)

        upSpeedLabel = KXViewHelper.createNormalLabel(14, fontColor: KXAppThemeHelper.getTitleColor())
        infoContainerView.monAdd(upSpeedLabel)
        upSpeedKbLabel = KXViewHelper.createNormalLabel(14, fontColor: NSColor(hex: 0x94979B), fonttype: .light)
        upSpeedKbLabel.stringValue = "KB/s"
        infoContainerView.monAdd(upSpeedKbLabel)
        downSpeedLabel = KXViewHelper.createNormalLabel(14, fontColor: KXAppThemeHelper.getTitleColor())
        infoContainerView.monAdd(downSpeedLabel)
        downSpeedKbLabel = KXViewHelper.createNormalLabel(14, fontColor: NSColor(hex: 0x94979B), fonttype: .light)
        downSpeedKbLabel.stringValue = "KB/s"
        infoContainerView.monAdd(downSpeedKbLabel)

        MONActivate([
            diskContainerView.topAnchor.constraint(equalTo: view.topAnchor, constant: 105),
            diskContainerView.heightAnchor.constraint(equalToConstant: 32),
            diskContainerView.leftAnchor.constraint(equalTo: view.leftAnchor),
            diskContainerView.widthAnchor.constraint(equalTo: view.widthAnchor),
            diskImageView.widthAnchor.constraint(equalToConstant: 32),
            diskImageView.heightAnchor.constraint(equalToConstant: 32),
            diskImageView.centerYAnchor.constraint(equalTo: diskContainerView.centerYAnchor),
            diskImageView.leftAnchor.constraint(equalTo: diskContainerView.leftAnchor, constant: 13),
            diskSizeLabel.leftAnchor.constraint(equalTo: diskImageView.rightAnchor, constant: 3),
            diskSizeLabel.centerYAnchor.constraint(equalTo: diskContainerView.centerYAnchor),
            diskButton.centerYAnchor.constraint(equalTo: diskContainerView.centerYAnchor),
            diskButton.rightAnchor.constraint(equalTo: diskContainerView.rightAnchor, constant: -20),

            infoContainerView.topAnchor.constraint(equalTo: view.topAnchor, constant: 138),
            infoContainerView.heightAnchor.constraint(equalToConstant: 32),
            infoContainerView.leftAnchor.constraint(equalTo: view.leftAnchor),
            infoContainerView.widthAnchor.constraint(equalTo: view.widthAnchor),
            iconImageView.widthAnchor.constraint(equalToConstant: 16),
            iconImageView.heightAnchor.constraint(equalToConstant: 16),
            iconImageView.centerYAnchor.constraint(equalTo: infoContainerView.centerYAnchor),
            iconImageView.leftAnchor.constraint(equalTo: view.leftAnchor, constant: 21),
            upSpeedImageView.widthAnchor.constraint(equalToConstant: 11),
            upSpeedImageView.heightAnchor.constraint(equalToConstant: 11),
            upSpeedImageView.centerYAnchor.constraint(equalTo: iconImageView.centerYAnchor),
            upSpeedImageView.leftAnchor.constraint(equalTo: view.leftAnchor, constant: 47),
            upSpeedLabel.centerYAnchor.constraint(equalTo: upSpeedImageView.centerYAnchor, constant: -1),
            upSpeedLabel.leftAnchor.constraint(equalTo: upSpeedImageView.rightAnchor, constant: 5),
            upSpeedKbLabel.centerYAnchor.constraint(equalTo: upSpeedLabel.centerYAnchor),
            upSpeedKbLabel.leftAnchor.constraint(equalTo: upSpeedLabel.rightAnchor, constant: 3),
            downSpeedImageView.widthAnchor.constraint(equalToConstant: 11),
            downSpeedImageView.heightAnchor.constraint(equalToConstant: 11),
            downSpeedImageView.centerYAnchor.constraint(equalTo: iconImageView.centerYAnchor),
            downSpeedImageView.leftAnchor.constraint(equalTo: view.leftAnchor, constant: 133),
            downSpeedLabel.centerYAnchor.constraint(equalTo: downSpeedImageView.centerYAnchor, constant: -1),
            downSpeedLabel.leftAnchor.constraint(equalTo: downSpeedImageView.rightAnchor, constant: 5),
            downSpeedKbLabel.centerYAnchor.constraint(equalTo: downSpeedLabel.centerYAnchor),
            downSpeedKbLabel.leftAnchor.constraint(equalTo: downSpeedLabel.rightAnchor, constant: 3),
        ])
    }

    private func setupNetworkTrendImageView() {
        let clickableView = ClickableView()
        view.monAdd(clickableView)
        let plotHeight: CGFloat = 50
        upSpeedPlotView = MONNetworkPlotView(frame: NSRect(x: 0, y: 0, width: 300, height: plotHeight))
        downSpeedPlotView = MONNetworkPlotView(frame: NSRect(x: 0, y: 0, width: 300, height: plotHeight))
        downSpeedPlotView.upsideDown = true
        clickableView.monAdd(upSpeedPlotView)
        clickableView.monAdd(downSpeedPlotView)
        MONActivate([
            upSpeedPlotView.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -40),
            upSpeedPlotView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            upSpeedPlotView.heightAnchor.constraint(equalToConstant: plotHeight),
            upSpeedPlotView.topAnchor.constraint(equalTo: view.topAnchor, constant: 170),
            downSpeedPlotView.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -40),
            downSpeedPlotView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            downSpeedPlotView.heightAnchor.constraint(equalToConstant: plotHeight),
            downSpeedPlotView.topAnchor.constraint(equalTo: upSpeedPlotView.bottomAnchor),
            clickableView.widthAnchor.constraint(equalTo: view.widthAnchor),
            clickableView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            clickableView.topAnchor.constraint(equalTo: upSpeedPlotView.topAnchor),
            clickableView.bottomAnchor.constraint(equalTo: downSpeedPlotView.bottomAnchor),
        ])
    }

    private func column(value: NSTextField, caption: NSTextField, in container: NSView) {
        container.monAdd(value)
        container.monAdd(caption)
        MONActivate([
            value.topAnchor.constraint(equalTo: container.topAnchor, constant: 28),
            value.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            caption.topAnchor.constraint(equalTo: value.bottomAnchor, constant: 8),
            caption.centerXAnchor.constraint(equalTo: container.centerXAnchor),
        ])
    }

    private func setupMiscView() {
        let containerView = NSView()
        view.monAdd(containerView)
        MONActivate([
            containerView.leftAnchor.constraint(equalTo: view.leftAnchor),
            containerView.rightAnchor.constraint(equalTo: view.rightAnchor),
            containerView.heightAnchor.constraint(equalToConstant: 103),
            containerView.topAnchor.constraint(equalTo: view.topAnchor),
        ])

        let cpuColumn = NSView()
        cpuColumn.wantsLayer = true
        containerView.monAdd(cpuColumn)
        cpuTemperatureText = KXViewHelper.createNormalLabel(20, fontColor: KXAppThemeHelper.getTitleColor(), fonttype: .regular)
        cpuTemperatureText.stringValue = "30°C"
        let cpuText = KXViewHelper.createNormalLabel(13, fontColor: NSColor(hex: 0x94979B), fonttype: .light)
        cpuText.stringValue = MONL("CPU温度")
        column(value: cpuTemperatureText, caption: cpuText, in: cpuColumn)

        let fanColumn = NSView()
        fanColumn.wantsLayer = true
        containerView.monAdd(fanColumn)
        fanSpeedText = KXViewHelper.createNormalLabel(20, fontColor: KXAppThemeHelper.getTitleColor(), fonttype: .regular)
        fanSpeedText.stringValue = "30 R"
        let fanText = KXViewHelper.createNormalLabel(13, fontColor: NSColor(hex: 0x94979B), fonttype: .light)
        fanText.stringValue = MONL("风扇转速")
        column(value: fanSpeedText, caption: fanText, in: fanColumn)

        let diskColumn = NSView()
        containerView.monAdd(diskColumn)
        diskUsageText = KXViewHelper.createNormalLabel(20, fontColor: KXAppThemeHelper.getTitleColor())
        diskUsageText.font = NSFontHelper.getRegularSystemFont(20)
        let diskInfoLabel = KXViewHelper.createNormalLabel(13, fontColor: NSColor(hex: 0x94979B))
        diskInfoLabel.font = NSFontHelper.getLightSystemFont(12)
        diskInfoLabel.stringValue = MONL("磁盘占用")
        column(value: diskUsageText, caption: diskInfoLabel, in: diskColumn)

        divideView = NSView()
        view.monAdd(divideView)

        MONActivate([
            cpuColumn.leftAnchor.constraint(equalTo: containerView.leftAnchor, constant: 21),
            cpuColumn.widthAnchor.constraint(equalToConstant: 62),
            cpuColumn.heightAnchor.constraint(equalToConstant: 80),
            cpuColumn.topAnchor.constraint(equalTo: containerView.topAnchor),
            fanColumn.widthAnchor.constraint(equalToConstant: 82),
            fanColumn.heightAnchor.constraint(equalToConstant: 80),
            fanColumn.centerXAnchor.constraint(equalTo: containerView.centerXAnchor),
            fanColumn.topAnchor.constraint(equalTo: containerView.topAnchor),
            diskColumn.topAnchor.constraint(equalTo: containerView.topAnchor),
            diskColumn.heightAnchor.constraint(equalTo: containerView.heightAnchor),
            diskColumn.widthAnchor.constraint(equalToConstant: 65),
            diskColumn.rightAnchor.constraint(equalTo: containerView.rightAnchor, constant: -28),
            divideView.heightAnchor.constraint(equalToConstant: 1),
            divideView.bottomAnchor.constraint(equalTo: containerView.bottomAnchor),
            divideView.widthAnchor.constraint(equalTo: containerView.widthAnchor, constant: -20),
            divideView.centerXAnchor.constraint(equalTo: containerView.centerXAnchor),
        ])
    }

    private func setupOwlViews() {
        let owlContainerView = ClickableView()
        view.monAdd(owlContainerView)

        func make(_ kind: MONOwlBridge.Kind, _ title: String, _ on: String, _ off: String) -> MONPPSmallComponentView {
            let card = MONPPSmallComponentView(type: kind, title: MONL(title),
                                               enableImage: NSImage(named: on), disableImage: NSImage(named: off))
            card.onClickSwitchHandler = { [weak self] isOn in
                self?.dismissPopover()
                if kind == .automatic, isOn, MONOwlBridge.guideViewShowType == .special {
                    MONOwlBridge.oneClickGuideViewClicked = true
                }
                MONOwlBridge.showOwl(action: kind.rawValue, on: isOn)
            }
            card.onClickBackgroundHandler = { [weak self] in self?.clickOwlView() }
            owlContainerView.monAdd(card)
            return card
        }
        cameraComponentView = make(.video, "摄像头隐私保护", "koix_cleaner_camera_down", "koix_cleaner_camera_normal")
        audioComponentView = make(.audio, "系统音频隐私保护", "koix_cleaner_microphone", "koix_cleaner_microphone_gray")
        screenComponentView = make(.screen, "屏幕信息保护", "koix_cleaner_screen", "koix_cleaner_screen_gray")
        automaticComponentView = make(.automatic, "自动操作提示", "koix_cleaner_automatic", "koix_cleaner_automatic_gray")

        // "一键开启" banner.
        let guideType = MONOwlBridge.guideViewShowType
        if guideType != .none {
            let guide = MONPPOneClickGuideView()
            guideView = guide
            guide.oneClickBlock = { [weak self] in
                self?.dismissPopover()
                if guideType == .normal {
                    MONOwlBridge.showOwl(action: "oneClick", on: true)
                } else {
                    MONOwlBridge.showOwl(action: MONOwlBridge.Kind.automatic.rawValue, on: true)
                }
                MONOwlBridge.oneClickGuideViewClicked = true
            }
            view.monAdd(guide)
            MONActivate([
                guide.bottomAnchor.constraint(equalTo: owlContainerView.topAnchor, constant: -12),
                guide.leftAnchor.constraint(equalTo: view.leftAnchor, constant: 10),
                guide.rightAnchor.constraint(equalTo: view.rightAnchor, constant: -10),
                guide.heightAnchor.constraint(equalToConstant: KXLanguage.isChinese ? 32 : 44),
            ])
        }

        let size = NSSize(width: 150, height: 62)
        MONActivate([
            owlContainerView.heightAnchor.constraint(equalToConstant: 135),
            owlContainerView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            owlContainerView.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -26),
            owlContainerView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            cameraComponentView.topAnchor.constraint(equalTo: owlContainerView.topAnchor),
            cameraComponentView.leftAnchor.constraint(equalTo: owlContainerView.leftAnchor, constant: 1),
            audioComponentView.centerYAnchor.constraint(equalTo: cameraComponentView.centerYAnchor),
            audioComponentView.rightAnchor.constraint(equalTo: owlContainerView.rightAnchor, constant: -1),
            screenComponentView.topAnchor.constraint(equalTo: cameraComponentView.bottomAnchor, constant: 6),
            screenComponentView.leftAnchor.constraint(equalTo: owlContainerView.leftAnchor, constant: 1),
            automaticComponentView.centerYAnchor.constraint(equalTo: screenComponentView.centerYAnchor),
            automaticComponentView.rightAnchor.constraint(equalTo: owlContainerView.rightAnchor, constant: -1),
        ] + [cameraComponentView, audioComponentView, screenComponentView, automaticComponentView].flatMap {
            [$0.widthAnchor.constraint(equalToConstant: size.width), $0.heightAnchor.constraint(equalToConstant: size.height)]
        })
    }

    // MARK: actions

    private func dismissPopover() {
        NotificationCenter.default.post(name: MONConst.popoverDismiss, object: nil)
    }

    @objc private func clickDiskCheckButton() {
        delegate?.showHardwareWindow()
        dismissPopover()
    }

    /// The privacy protection window lives in the main app.
    private func clickOwlView() {
        dismissPopover()
        MONOwlBridge.showOwl()
    }
}

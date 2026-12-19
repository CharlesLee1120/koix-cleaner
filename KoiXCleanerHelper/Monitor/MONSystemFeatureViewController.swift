// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Opens the windows the popover hosts in the helper.
@MainActor
protocol MONToolConfigureDelegate: AnyObject {
    func showHardwareWindow()
}

/// The "系统功能" tab: CPU temperature / fan / disk tiles, disk and network rows,
/// the network speed chart and the smart alert cards. Non-flipped.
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
    private var alertCards: [MONSmartAlertCardView] = []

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
        setupSmartAlertViews()
        initNetworkData()
        setSpeed(upSpeed, value: upSpeedLabel, unit: upSpeedKbLabel)
        setSpeed(downSpeed, value: downSpeedLabel, unit: downSpeedKbLabel)
    }

    override func viewWillAppear() {
        initDiskInfo()
        super.viewWillAppear()
        alertCards.forEach { $0.updateUI() }
        // Notifications may have been allowed or blocked in System Settings since last time.
        MONSmartAlert.shared.refreshAuthorization()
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
            center.addObserver(forName: HelperConst.updateDiskInfo, object: nil, queue: nil) { [weak self] note in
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
        let gray = NSColor.secondaryLabelColor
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
            self.cpuTemperatureText.textColor = temp < 70 ? .labelColor : .systemOrange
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
            self.fanSpeedText.textColor = fanSpeed < 3000 ? .labelColor : .systemOrange
            self.fanSpeedText.stringValue = "\(Int(fanSpeed)) R"
        }
    }

    // MARK: views

    private static let margin: CGFloat = 16
    private static let tilesHeight: CGFloat = 68

    private func label(_ text: String, size: CGFloat = 12.5, color: NSColor = .labelColor,
                       weight: NSFont.Weight = .regular) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: size, weight: weight)
        label.textColor = color
        return label
    }

    /// A row of the info list: symbol on the left, content after it.
    private func infoRow(symbol: String, top: CGFloat) -> NSView {
        let row = NSView()
        view.monAdd(row)
        let icon = KXSymbolView(symbol, size: 13)
        row.monAdd(icon)
        MONActivate([
            row.topAnchor.constraint(equalTo: view.topAnchor, constant: top),
            row.heightAnchor.constraint(equalToConstant: 30),
            row.leftAnchor.constraint(equalTo: view.leftAnchor),
            row.rightAnchor.constraint(equalTo: view.rightAnchor),
            icon.centerXAnchor.constraint(equalTo: row.leftAnchor, constant: 26),
            icon.centerYAnchor.constraint(equalTo: row.centerYAnchor),
        ])
        return row
    }

    private func setupNetworkInfoView() {
        let rowsTop = Self.tilesHeight + 10
        let diskRow = infoRow(symbol: "internaldrive", top: rowsTop)
        diskSizeLabel = label("")
        diskRow.monAdd(diskSizeLabel)
        let diskButton = KXTextLinkButton(MONL("硬件详情"), target: self, action: #selector(clickDiskCheckButton))
        diskRow.monAdd(diskButton)

        let netRow = infoRow(symbol: "network", top: rowsTop + 30)
        let upSpeedImageView = KXSymbolView("arrow.up", size: 10, weight: .bold, color: .systemBlue)
        let downSpeedImageView = KXSymbolView("arrow.down", size: 10, weight: .bold, color: .systemGreen)
        upSpeedLabel = label("0.0")
        upSpeedLabel.font = .monospacedDigitSystemFont(ofSize: 12.5, weight: .medium)
        upSpeedKbLabel = label("KB/s", size: 11, color: .secondaryLabelColor)
        downSpeedLabel = label("0.0")
        downSpeedLabel.font = .monospacedDigitSystemFont(ofSize: 12.5, weight: .medium)
        downSpeedKbLabel = label("KB/s", size: 11, color: .secondaryLabelColor)
        for sub in [upSpeedImageView, upSpeedLabel!, upSpeedKbLabel!, downSpeedImageView, downSpeedLabel!, downSpeedKbLabel!] {
            netRow.monAdd(sub)
        }

        MONActivate([
            diskSizeLabel.leftAnchor.constraint(equalTo: diskRow.leftAnchor, constant: 44),
            diskSizeLabel.centerYAnchor.constraint(equalTo: diskRow.centerYAnchor),
            diskButton.centerYAnchor.constraint(equalTo: diskRow.centerYAnchor),
            diskButton.rightAnchor.constraint(equalTo: diskRow.rightAnchor, constant: -Self.margin),

            upSpeedImageView.leftAnchor.constraint(equalTo: netRow.leftAnchor, constant: 44),
            upSpeedImageView.centerYAnchor.constraint(equalTo: netRow.centerYAnchor),
            upSpeedLabel.leftAnchor.constraint(equalTo: upSpeedImageView.rightAnchor, constant: 4),
            upSpeedLabel.centerYAnchor.constraint(equalTo: netRow.centerYAnchor),
            upSpeedKbLabel.leftAnchor.constraint(equalTo: upSpeedLabel.rightAnchor, constant: 3),
            upSpeedKbLabel.firstBaselineAnchor.constraint(equalTo: upSpeedLabel.firstBaselineAnchor),
            downSpeedImageView.leftAnchor.constraint(equalTo: netRow.leftAnchor, constant: 140),
            downSpeedImageView.centerYAnchor.constraint(equalTo: netRow.centerYAnchor),
            downSpeedLabel.leftAnchor.constraint(equalTo: downSpeedImageView.rightAnchor, constant: 4),
            downSpeedLabel.centerYAnchor.constraint(equalTo: netRow.centerYAnchor),
            downSpeedKbLabel.leftAnchor.constraint(equalTo: downSpeedLabel.rightAnchor, constant: 3),
            downSpeedKbLabel.firstBaselineAnchor.constraint(equalTo: downSpeedLabel.firstBaselineAnchor),
        ])
    }

    private func setupNetworkTrendImageView() {
        let card = ClickableView()
        view.monAdd(card)
        let background = KXFillView(.kxFill, radius: 10)
        card.monAdd(background)
        let plotHeight: CGFloat = 34
        upSpeedPlotView = MONNetworkPlotView(frame: NSRect(x: 0, y: 0, width: 300, height: plotHeight))
        downSpeedPlotView = MONNetworkPlotView(frame: NSRect(x: 0, y: 0, width: 300, height: plotHeight))
        downSpeedPlotView.upsideDown = true
        card.monAdd(upSpeedPlotView)
        card.monAdd(downSpeedPlotView)
        MONActivate([
            card.topAnchor.constraint(equalTo: view.topAnchor, constant: Self.tilesHeight + 76),
            card.leftAnchor.constraint(equalTo: view.leftAnchor, constant: Self.margin),
            card.rightAnchor.constraint(equalTo: view.rightAnchor, constant: -Self.margin),
            background.leftAnchor.constraint(equalTo: card.leftAnchor),
            background.rightAnchor.constraint(equalTo: card.rightAnchor),
            background.topAnchor.constraint(equalTo: card.topAnchor),
            background.bottomAnchor.constraint(equalTo: card.bottomAnchor),
            upSpeedPlotView.topAnchor.constraint(equalTo: card.topAnchor, constant: 6),
            upSpeedPlotView.leftAnchor.constraint(equalTo: card.leftAnchor, constant: 8),
            upSpeedPlotView.rightAnchor.constraint(equalTo: card.rightAnchor, constant: -8),
            upSpeedPlotView.heightAnchor.constraint(equalToConstant: plotHeight),
            downSpeedPlotView.topAnchor.constraint(equalTo: upSpeedPlotView.bottomAnchor),
            downSpeedPlotView.leftAnchor.constraint(equalTo: upSpeedPlotView.leftAnchor),
            downSpeedPlotView.rightAnchor.constraint(equalTo: upSpeedPlotView.rightAnchor),
            downSpeedPlotView.heightAnchor.constraint(equalToConstant: plotHeight),
            downSpeedPlotView.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -6),
        ])
    }

    /// Stat tile: symbol and caption on top, a big number below.
    private func statTile(symbol: String, caption: String, value: NSTextField) -> NSView {
        let tile = KXFillView(.kxFill, radius: 10)
        let icon = KXSymbolView(symbol, size: 11)
        let captionLabel = label(caption, size: 11, color: .secondaryLabelColor)
        captionLabel.lineBreakMode = .byTruncatingTail
        value.font = .kxRounded(19)
        value.textColor = .labelColor
        for sub in [icon, captionLabel, value] { tile.monAdd(sub) }
        MONActivate([
            icon.leftAnchor.constraint(equalTo: tile.leftAnchor, constant: 10),
            icon.centerYAnchor.constraint(equalTo: captionLabel.centerYAnchor),
            captionLabel.leftAnchor.constraint(equalTo: icon.rightAnchor, constant: 4),
            captionLabel.rightAnchor.constraint(lessThanOrEqualTo: tile.rightAnchor, constant: -6),
            captionLabel.topAnchor.constraint(equalTo: tile.topAnchor, constant: 10),
            value.leftAnchor.constraint(equalTo: tile.leftAnchor, constant: 10),
            value.bottomAnchor.constraint(equalTo: tile.bottomAnchor, constant: -9),
        ])
        return tile
    }

    private func setupMiscView() {
        cpuTemperatureText = label("--°C")
        fanSpeedText = label("-- R")
        diskUsageText = label("--%")
        let tiles = [
            statTile(symbol: "thermometer.medium", caption: MONL("CPU温度"), value: cpuTemperatureText),
            statTile(symbol: "fan", caption: MONL("风扇转速"), value: fanSpeedText),
            statTile(symbol: "internaldrive", caption: MONL("磁盘占用"), value: diskUsageText),
        ]
        let row = NSStackView(views: tiles)
        row.distribution = .fillEqually
        row.spacing = 8
        view.monAdd(row)
        MONActivate([
            row.topAnchor.constraint(equalTo: view.topAnchor),
            row.leftAnchor.constraint(equalTo: view.leftAnchor, constant: Self.margin),
            row.rightAnchor.constraint(equalTo: view.rightAnchor, constant: -Self.margin),
            row.heightAnchor.constraint(equalToConstant: Self.tilesHeight),
        ])
    }

    private func setupSmartAlertViews() {
        let container = NSView()
        view.monAdd(container)
        alertCards = MONSmartAlert.Kind.allCases.map { MONSmartAlertCardView(kind: $0) }
        alertCards.forEach { container.monAdd($0) }

        let caption = label(MONL("智能提醒"), size: 11, color: .tertiaryLabelColor, weight: .medium)
        view.monAdd(caption)

        // 2 × 2 grid, filled row by row.
        let gap: CGFloat = 8
        let cardHeight: CGFloat = 58
        var constraints = [
            container.heightAnchor.constraint(equalToConstant: cardHeight * 2 + gap),
            container.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -14),
            container.leftAnchor.constraint(equalTo: view.leftAnchor, constant: Self.margin),
            container.rightAnchor.constraint(equalTo: view.rightAnchor, constant: -Self.margin),
            caption.leftAnchor.constraint(equalTo: view.leftAnchor, constant: Self.margin),
            caption.bottomAnchor.constraint(equalTo: container.topAnchor, constant: -8),
        ]
        for (index, card) in alertCards.enumerated() {
            let left = index % 2 == 0
            constraints += [
                card.heightAnchor.constraint(equalToConstant: cardHeight),
                card.widthAnchor.constraint(equalTo: container.widthAnchor, multiplier: 0.5, constant: -gap / 2),
                index < 2 ? card.topAnchor.constraint(equalTo: container.topAnchor)
                          : card.bottomAnchor.constraint(equalTo: container.bottomAnchor),
                left ? card.leftAnchor.constraint(equalTo: container.leftAnchor)
                     : card.rightAnchor.constraint(equalTo: container.rightAnchor),
            ]
        }
        MONActivate(constraints)
    }

    // MARK: actions

    private func dismissPopover() {
        NotificationCenter.default.post(name: HelperConst.popoverDismiss, object: nil)
    }

    @objc private func clickDiskCheckButton() {
        delegate?.showHardwareWindow()
        dismissPopover()
    }
}

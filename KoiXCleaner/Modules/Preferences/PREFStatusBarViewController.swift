// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// One selectable menu bar item: icon, name and a checkbox; clicking anywhere toggles it.
final class PREFStatTile: NSView {
    let checkbox: NSButton
    var isAvailable = true {
        didSet { checkbox.isEnabled = isAvailable }
    }

    init(image: NSImage?, title: String, tag: Int, target: AnyObject, action: Selector) {
        checkbox = NSButton(checkboxWithTitle: "", target: target, action: action)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        checkbox.tag = tag
        checkbox.controlSize = .small
        checkbox.translatesAutoresizingMaskIntoConstraints = false

        let icon = NSImageView()
        icon.image = image
        icon.imageScaling = .scaleProportionallyDown
        icon.translatesAutoresizingMaskIntoConstraints = false
        let label = PREFTextLabel(title, size: 12, color: .secondaryLabelColor)
        label.alignment = .center
        label.lineBreakMode = .byTruncatingTail

        for sub in [icon, label, checkbox] { addSubview(sub) }
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 76),
            icon.centerXAnchor.constraint(equalTo: centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: topAnchor, constant: 31),
            icon.heightAnchor.constraint(lessThanOrEqualToConstant: 22),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 50),
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 4),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -4),
            checkbox.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            checkbox.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func mouseDown(with event: NSEvent) {
        guard isAvailable else { return }
        checkbox.performClick(nil)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let selected = checkbox.state == .on
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.75, dy: 0.75), xRadius: 8, yRadius: 8)
        (selected ? NSColor.controlAccentColor.withAlphaComponent(0.1) : NSColor.labelColor.withAlphaComponent(0.04)).setFill()
        path.fill()
        (selected ? NSColor.controlAccentColor.withAlphaComponent(0.7) : NSColor.separatorColor).setStroke()
        path.lineWidth = selected ? 1.5 : 1
        path.stroke()
    }
}

final class PREFStatusBarViewController: PREFPageViewController {
    /// Distributed notification the monitor listens to.
    static let statusChangedNotification = "StatusChangedNotification"

    private var myStatusType = 0
    private weak var tfMonitorWarningTips: NSTextField?
    private var statusControls: [Int: NSButton] = [:]
    private var tiles: [PREFStatTile] = []
    private var useStatusBarSwitch: PREFSwitch!
    private var statusBarVisibilitySwitch: PREFSwitch!
    private var bootMonitorSwitch: PREFSwitch!
    /// Dimmed while the status bar is disabled.
    private var dependentViews: [NSView] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        initView()
        finishPage()
    }

    // swiftlint:disable:next function_body_length
    private func initView() {
        myStatusType = KXSharedDefaults.integer(KXPrefKey.showMonitorCfg)

        // 打开主界面时显示状态栏
        let visibilitySwitch = PREFSwitch()
        statusBarVisibilitySwitch = visibilitySwitch
        visibilitySwitch.updateSwitchState(myStatusType & KXStatusType.global != 0)
        visibilitySwitch.onValueChanged = { [weak self] button in
            DispatchQueue.main.async {
                guard let self else { return }
                button.isEnable = false
                if button.isOn {
                    if !self.useStatusBarSwitch.isOn {
                        self.useStatusBarSwitch.updateSwitchState(true)
                        self.myStatusType |= KXStatusType.use
                    }
                    self.myStatusType |= KXStatusType.global
                    self.saveStatusType()
                    if self.useStatusBarSwitch.isOn { KXMonitorLauncher.launch() }
                } else {
                    self.myStatusType &= ~KXStatusType.global
                    self.saveStatusType()
                    if !self.bootMonitorSwitch.isOn && self.useStatusBarSwitch.isOn {
                        self.useStatusBarSwitch.isOn = false
                        self.myStatusType &= ~KXStatusType.use
                        self.saveStatusType()
                    }
                }
                self.onMonitorConfigStatesHasChanged()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { button.isEnable = true }
            }
        }

        // 开机时显示状态栏
        let bootSwitch = PREFSwitch()
        bootMonitorSwitch = bootSwitch
        bootSwitch.updateSwitchState(myStatusType & KXStatusType.bootShow != 0)
        bootSwitch.onValueChanged = { [weak self] button in
            DispatchQueue.main.async {
                guard let self else { return }
                button.isEnable = false
                if button.isOn {
                    if !self.useStatusBarSwitch.isOn {
                        self.useStatusBarSwitch.updateSwitchState(true)
                        self.myStatusType |= KXStatusType.use
                    }
                    self.myStatusType |= KXStatusType.bootShow
                    self.saveStatusType()
                    if self.useStatusBarSwitch.isOn { KXMonitorLauncher.launch() }
                } else {
                    self.myStatusType &= ~KXStatusType.bootShow
                    self.saveStatusType()
                    if !self.statusBarVisibilitySwitch.isOn && self.useStatusBarSwitch.isOn {
                        self.useStatusBarSwitch.isOn = false
                        self.myStatusType &= ~KXStatusType.use
                        self.saveStatusType()
                    }
                }
                self.onMonitorConfigStatesHasChanged()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { button.isEnable = true }
            }
        }

        // 启用状态栏 总开关
        let useSwitch = PREFSwitch()
        useStatusBarSwitch = useSwitch
        useSwitch.updateSwitchState(myStatusType & KXStatusType.use != 0)
        useSwitch.onValueChanged = { [weak self] button in
            DispatchQueue.main.async {
                guard let self else { return }
                button.isEnable = false
                if button.isOn {
                    self.myStatusType |= KXStatusType.use | KXStatusType.global | KXStatusType.bootShow
                    self.statusBarVisibilitySwitch.updateSwitchState(true)
                    self.bootMonitorSwitch.updateSwitchState(true)
                    self.saveStatusType()
                    KXMonitorLauncher.launch()
                } else {
                    self.myStatusType &= ~(KXStatusType.use | KXStatusType.global | KXStatusType.bootShow)
                    self.statusBarVisibilitySwitch.updateSwitchState(false)
                    self.bootMonitorSwitch.updateSwitchState(false)
                    self.saveStatusType()
                    KXMonitorLauncher.quit()
                }
                self.onMonitorConfigStatesHasChanged()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { button.isEnable = true }
            }
        }

        let useRow = PREFRow(title: KXL("启用状态栏", "Main"),
                             detail: KXText("在菜单栏实时显示系统状态，并提供快捷清理入口。",
                                            "Show live system stats in the menu bar, with quick access to cleanup."),
                             accessory: useSwitch)
        let visibilityRow = PREFRow(title: KXL("打开主界面时显示状态栏", "Main"), accessory: visibilitySwitch)
        let bootRow = PREFRow(title: KXL("开机时显示状态栏", "Main"), accessory: bootSwitch)
        page.addSection(KXText("状态栏", "Menu Bar"), group: PREFGroup(rows: [useRow, visibilityRow, bootRow]))

        // 状态栏展示信息设置
        let warning = PREFTextLabel(KXText("请至少选择一项", "Select at least one item"), size: 11, color: .systemOrange)
        tfMonitorWarningTips = warning
        warning.isHidden = true

        let preview = NSImageView()
        preview.image = NSImage(named: KXLanguage.isChinese ? "navigation_bar_pattern_ch" : "navigation_bar_pattern_en")
        preview.imageScaling = .scaleProportionallyDown
        preview.translatesAutoresizingMaskIntoConstraints = false
        let previewRow = NSView()
        previewRow.translatesAutoresizingMaskIntoConstraints = false
        previewRow.addSubview(preview)
        NSLayoutConstraint.activate([
            preview.topAnchor.constraint(equalTo: previewRow.topAnchor),
            preview.bottomAnchor.constraint(equalTo: previewRow.bottomAnchor),
            preview.centerXAnchor.constraint(equalTo: previewRow.centerXAnchor),
            preview.widthAnchor.constraint(lessThanOrEqualTo: previewRow.widthAnchor),
        ])

        let items: [(String, String, Int)] = [
            ("logo", KXText("Logo", "App Logo"), KXStatusType.logo),
            ("stat_mem", KXText("内存占用", "Memory"), KXStatusType.mem),
            ("stat_disk", KXText("磁盘占用", "Disk"), KXStatusType.disk),
            ("stat_net", KXText("网速", "Network"), KXStatusType.net),
            ("stat_cpu_usage", KXText("CPU 占用", "CPU"), KXStatusType.cpu),
            ("stat_gpu_usage", KXText("GPU 占用", "GPU"), KXStatusType.gpu),
            ("stat_cpu_temperature", KXText("CPU 温度", "CPU Temp"), KXStatusType.temperature),
            ("stat_cpu_fan", KXText("风扇转速", "Fan Speed"), KXStatusType.fan),
        ]
        tiles = items.map { image, title, type in
            let tile = PREFStatTile(image: NSImage(named: image), title: title, tag: type,
                                    target: self, action: #selector(doCheckChanged(_:)))
            statusControls[type] = tile.checkbox
            return tile
        }
        let columns = 4
        let gridRows: [NSView] = stride(from: 0, to: tiles.count, by: columns).map { start in
            let line = NSStackView(views: Array(tiles[start..<min(start + columns, tiles.count)]))
            line.distribution = .fillEqually
            line.spacing = 10
            line.translatesAutoresizingMaskIntoConstraints = false
            return line
        }
        let grid = NSStackView(views: gridRows)
        grid.orientation = .vertical
        grid.spacing = 10
        for line in gridRows { line.widthAnchor.constraint(equalTo: grid.widthAnchor).isActive = true }

        let itemsContent = NSStackView(views: [previewRow, grid])
        itemsContent.orientation = .vertical
        itemsContent.spacing = 16
        itemsContent.edgeInsets = NSEdgeInsets(top: 16, left: 0, bottom: 0, right: 0)
        for view in [previewRow, grid] { view.widthAnchor.constraint(equalTo: itemsContent.widthAnchor).isActive = true }
        let itemsCard = PREFGroup(rows: [itemsContent])
        page.addSection(KXText("状态栏显示内容", "Show in Menu Bar"), group: itemsCard, headerAccessory: warning)

        dependentViews = [visibilityRow, bootRow, itemsCard]
        updateCheckboxStatus(sendNotification: false)
        updateMaskViewVisibility()
    }

    // MARK: - State

    private func saveStatusType() {
        KXSharedDefaults.set(myStatusType, KXPrefKey.showMonitorCfg)
    }

    private func onMonitorConfigStatesHasChanged() {
        updateMaskViewVisibility()
        KXMonitorLauncher.syncLoginItem(enabled: myStatusType & KXStatusType.bootShow != 0)
        sendCurrentStatusTypeToMonitor()
    }

    private func sendCurrentStatusTypeToMonitor() {
        let info: [String: Any] = ["type": myStatusType]
        KXSharedDefaults.post(KXConstants.Notification.monitorReloadPreferences, userInfo: info)
        KXSharedDefaults.post(Self.statusChangedNotification, userInfo: info)
    }

    /// The options below the main switch only apply while the status bar is enabled.
    private func updateMaskViewVisibility() {
        let enabled = myStatusType & KXStatusType.use != 0
        statusBarVisibilitySwitch.isAvailable = enabled
        bootMonitorSwitch.isAvailable = enabled
        for tile in tiles { tile.isAvailable = enabled }
        for view in dependentViews { view.alphaValue = enabled ? 1 : 0.45 }
    }

    @objc private func doCheckChanged(_ sender: NSButton) {
        let tag = sender.tag
        if sender.state == .on {
            myStatusType |= tag
            tfMonitorWarningTips?.isHidden = true
        } else if sender.state == .off {
            myStatusType &= ~tag
            // 容错处理，至少选择一项
            if myStatusType & ~KXStatusType.bootShow & ~KXStatusType.use & ~KXStatusType.global == 0 {
                tfMonitorWarningTips?.isHidden = false
                myStatusType |= tag
                sender.state = .on
                return
            }
        }
        saveStatusType()
        updateCheckboxStatus(sendNotification: true)
    }

    private func updateCheckboxStatus(sendNotification: Bool) {
        for (type, button) in statusControls {
            button.state = myStatusType & type != 0 ? .on : .off
        }
        for tile in tiles { tile.needsDisplay = true }
        if sendNotification { sendCurrentStatusTypeToMonitor() }
    }
}

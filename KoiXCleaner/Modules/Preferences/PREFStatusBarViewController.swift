// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of KXPreferenceMaskView: covers the options while the status bar is disabled.
final class PREFMaskView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        updateBackgroundColor()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateBackgroundColor()
    }

    private func updateBackgroundColor() {
        layer?.backgroundColor = (KXAppThemeHelper.isDarkMode() ? NSColor(hex: 0x242633) : NSColor.white).cgColor
    }

    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {}
    override func rightMouseDown(with event: NSEvent) {}
    override func rightMouseUp(with event: NSEvent) {}
}

/// Port of KXPreferenceStatusBarViewController ("状态栏" tab).
final class PREFStatusBarViewController: KXBaseViewController {
    /// Original distributed notification the monitor listened to.
    static let statusChangedNotification = "StatusChangedNotification"

    private var myStatusType = 0
    private weak var tfMonitorWarningTips: NSTextField?
    private var statusControls: [Int: NSButton] = [:]
    private var iconContainerViews: [NSView] = []
    private var useStatusBarSwitch: COSwitch!
    private var statusBarVisibilitySwitch: COSwitch!
    private var bootMonitorSwitch: COSwitch!
    private var maskView: PREFMaskView!

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 530, height: 325))
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        initView()
    }

    override func viewWillLayout() {
        super.viewWillLayout()
        let color = (isDarkMode ? NSColor(hex: 0x353743) : NSColor(hex: 0xF2F4F8)).cgColor
        for container in iconContainerViews {
            container.wantsLayer = true
            container.layer?.backgroundColor = color
        }
    }

    // swiftlint:disable:next function_body_length
    private func initView() {
        myStatusType = KXSharedDefaults.integer(KXPrefKey.showMonitorCfg)
        let cView: NSView = view

        // 打开主界面时显示状态栏
        let showText = PREFLabel(KXL("打开主界面时显示状态栏", "Main"), .systemFont(ofSize: 14), KXAppThemeHelper.getTitleColor())
        let visibilitySwitch = COSwitch()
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
        let bootText = PREFLabel(KXL("开机时显示状态栏", "Main"), .systemFont(ofSize: 14), KXAppThemeHelper.getTitleColor())
        let bootSwitch = COSwitch()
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
        let useText = PREFLabel(KXL("启用状态栏", "Main"), .boldSystemFont(ofSize: 14), KXAppThemeHelper.getTitleColor())
        let useSwitch = COSwitch()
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

        // 状态栏图标显示
        let monitorTitle = PREFLabel(KXL("状态栏展示信息设置", "Main"), .systemFont(ofSize: 14), KXAppThemeHelper.getTitleColor())
        let monitorImageView = NSImageView()
        monitorImageView.image = NSImage(named: KXLanguage.isChinese ? "navigation_bar_pattern_ch" : "navigation_bar_pattern_en")
        let warning = PREFLabel(KXL("请至少选择一项", "Main"), .systemFont(ofSize: 12), NSColor(hex: 0x94979B))
        tfMonitorWarningTips = warning
        warning.isHidden = true

        let logoTitle = KXLanguage.isChinese ? "Logo" : "App\n logo"
        let optLogo = optionView("logo", logoTitle, KXStatusType.logo)
        let optMem = optionView("stat_mem", KXL("内存占用", "Main"), KXStatusType.mem)
        let optDisk = optionView("stat_disk", KXL("磁盘占用", "Main"), KXStatusType.disk)
        let optCpuTem = optionView("stat_cpu_temperature", KXL("CPU温度", "Main"), KXStatusType.temperature)
        let optCpuFan = optionView("stat_cpu_fan", KXL("风扇转速", "Main"), KXStatusType.fan)
        let optNet = optionView("stat_net", KXL("网速", "Main"), KXStatusType.net)
        let optCpuUsed = optionView("stat_cpu_usage", KXL("CPU占用", "Main"), KXStatusType.cpu)
        let optGpuUsed = optionView("stat_gpu_usage", KXL("GPU占用", "Main"), KXStatusType.gpu)

        let mask = PREFMaskView(frame: .zero)
        maskView = mask

        for sub in [showText, visibilitySwitch, bootText, bootSwitch, useText, useSwitch, monitorTitle, monitorImageView,
                    warning, optLogo, optMem, optDisk, optCpuTem, optCpuFan, optNet, optCpuUsed, optGpuUsed, mask] {
            cView.addSubview(sub)
        }

        func pinSwitch(_ control: NSView, _ label: NSView) {
            control.prefPin { [
                $0.centerYAnchor.constraint(equalTo: label.centerYAnchor),
                $0.rightAnchor.constraint(equalTo: cView.rightAnchor, constant: -30),
                $0.widthAnchor.constraint(equalToConstant: 40),
                $0.heightAnchor.constraint(equalToConstant: 19),
            ] }
        }

        useText.prefPin { [
            $0.topAnchor.constraint(equalTo: cView.topAnchor, constant: 20),
            $0.leadingAnchor.constraint(equalTo: cView.leadingAnchor, constant: 29),
        ] }
        pinSwitch(useSwitch, useText)
        showText.prefPin { [
            $0.topAnchor.constraint(equalTo: useText.bottomAnchor, constant: 20),
            $0.leadingAnchor.constraint(equalTo: cView.leadingAnchor, constant: 40),
        ] }
        pinSwitch(visibilitySwitch, showText)
        bootText.prefPin { [
            $0.topAnchor.constraint(equalTo: showText.bottomAnchor, constant: 20),
            $0.leadingAnchor.constraint(equalTo: cView.leadingAnchor, constant: 40),
        ] }
        pinSwitch(bootSwitch, bootText)
        monitorTitle.prefPin { [
            $0.topAnchor.constraint(equalTo: bootText.bottomAnchor, constant: 20),
            $0.leadingAnchor.constraint(equalTo: cView.leadingAnchor, constant: 40),
        ] }
        warning.prefPin { [
            $0.leftAnchor.constraint(equalTo: monitorTitle.rightAnchor),
            $0.centerYAnchor.constraint(equalTo: monitorTitle.centerYAnchor),
        ] }
        monitorImageView.prefPin { [
            $0.topAnchor.constraint(equalTo: monitorTitle.bottomAnchor, constant: 14),
            $0.leadingAnchor.constraint(equalTo: cView.leadingAnchor, constant: 30),
        ] }

        let itemHeight: CGFloat = KXLanguage.isChinese ? 70 : 90
        func pinOption(_ option: NSView, left: NSLayoutXAxisAnchor, offset: CGFloat, top: NSLayoutYAxisAnchor, topOffset: CGFloat) {
            option.prefPin { [
                $0.leftAnchor.constraint(equalTo: left, constant: offset),
                $0.topAnchor.constraint(equalTo: top, constant: topOffset),
                $0.widthAnchor.constraint(equalToConstant: 70),
                $0.heightAnchor.constraint(equalToConstant: itemHeight),
            ] }
        }
        pinOption(optLogo, left: cView.leftAnchor, offset: 30, top: monitorImageView.bottomAnchor, topOffset: 10)
        pinOption(optMem, left: optLogo.rightAnchor, offset: 10, top: optLogo.topAnchor, topOffset: 0)
        pinOption(optDisk, left: optMem.rightAnchor, offset: 10, top: optLogo.topAnchor, topOffset: 0)
        pinOption(optCpuTem, left: optDisk.rightAnchor, offset: 10, top: optLogo.topAnchor, topOffset: 0)
        pinOption(optCpuFan, left: optCpuTem.rightAnchor, offset: 10, top: optLogo.topAnchor, topOffset: 0)
        pinOption(optNet, left: optCpuFan.rightAnchor, offset: 10, top: optLogo.topAnchor, topOffset: 0)
        pinOption(optCpuUsed, left: optLogo.leftAnchor, offset: 0, top: optLogo.bottomAnchor, topOffset: 10)
        pinOption(optGpuUsed, left: optMem.leftAnchor, offset: 0, top: optLogo.bottomAnchor, topOffset: 10)

        mask.prefPin { [
            $0.topAnchor.constraint(equalTo: useText.bottomAnchor, constant: 10),
            $0.leftAnchor.constraint(equalTo: cView.leftAnchor),
            $0.rightAnchor.constraint(equalTo: cView.rightAnchor),
            $0.bottomAnchor.constraint(equalTo: cView.bottomAnchor),
        ] }

        updateCheckboxStatus(sendNotification: false)
        updateMaskViewVisibility()
    }

    private func optionView(_ imageName: String, _ title: String, _ type: Int) -> NSView {
        let container = NSView()
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor(hex: 0xF2F4F8).cgColor
        iconContainerViews.append(container)

        let logo = NSImageView()
        logo.image = NSImage(named: imageName)

        let tips = NSTextField.labelWithStringCompat(title)
        tips.textColor = KXAppThemeHelper.getTitleColor()
        tips.alignment = .center
        tips.maximumNumberOfLines = 2

        let checked = KXCheckboxButton()
        checked.setButtonType(.switch)
        checked.allowsMixedState = false
        checked.isBordered = false
        checked.tag = type
        checked.title = ""
        checked.target = self
        checked.action = #selector(doCheckChanged(_:))

        container.addSubview(logo)
        container.addSubview(tips)
        container.addSubview(checked)
        logo.prefPin { [
            $0.topAnchor.constraint(equalTo: container.topAnchor, constant: 20),
            $0.centerXAnchor.constraint(equalTo: container.centerXAnchor),
        ] }
        tips.prefPin { [
            $0.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            $0.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -6),
        ] }
        // macOS 11+ branch of the original.
        checked.prefPin { [
            $0.topAnchor.constraint(equalTo: container.topAnchor),
            $0.rightAnchor.constraint(equalTo: container.rightAnchor),
        ] }
        statusControls[type] = checked
        return container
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

    private func updateMaskViewVisibility() {
        maskView.isHidden = myStatusType & KXStatusType.use != 0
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
        if sendNotification { sendCurrentStatusTypeToMonitor() }
    }
}

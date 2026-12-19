// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of PreferenceViewController ("通用" tab): language, theme, leftovers watch,
/// trash size reminder and the close-main-panel (dock) behaviour.
final class PREFGeneralViewController: KXBaseViewController {
    /// Original LemonDaemonConst keys / values.
    static let trashSizeWatchStatusKey = "trash_size_watch_status"
    static let trashSizeWatchThresholdKey = "trash_size_watch_threshold"
    static let trashSizeWatchDisable = -1
    static let trashSizeWatchWhenDeleteFile = 1
    static let trashSizeWatchWhenOverSize = 2
    static let themeChangedNotification = "theme_changed_notify"
    static let lightMode = 1
    static let darkMode = 2
    static let followSystem = 0

    private weak var languageLineView: NSView?
    private weak var themeLineView: NSView?
    private weak var uninstallLineView: NSView?
    private weak var trashSizeCheckLineView: NSView?
    private weak var lightThemeRadioBtn: NSButton?
    private weak var darkThemeRadioBtn: NSButton?
    private weak var followSystemThemeRadioBtn: NSButton?
    private weak var autoUninstallSwitch: COSwitch?
    private weak var overSizeRadioBtn: NSButton?
    private weak var deleteFileRadioBtn: NSButton?
    private weak var popUpButton: NSPopUpButton?
    private weak var trashSizeCheckSwitch: COSwitch?
    private var radioControls: [Int: NSButton] = [:]

    private static var radioDown: NSImage? { NSImage(named: "radio_down") }
    private static var radioNormal: NSImage? { NSImage(named: "radio_normal") }

    override func loadView() {
        let rect = KXLanguage.isChinese ? NSRect(x: 0, y: 0, width: 530, height: 100)
                                        : NSRect(x: 0, y: 0, width: 530, height: 556)
        view = NSView(frame: rect)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupViews()
        NotificationCenter.default.addObserver(self, selector: #selector(updateUninstallSwitchState),
                                               name: NSWindow.didBecomeMainNotification, object: nil)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func viewWillLayout() {
        super.viewWillLayout()
        for line in [languageLineView, themeLineView, uninstallLineView, trashSizeCheckLineView] {
            if let line { LMAppThemeHelper.setDivideLineColorFor(line) }
        }
    }

    // MARK: - Factories

    private func titleLabel(_ key: String) -> NSTextField {
        PREFLabel(KXL(key, "Main"), .systemFont(ofSize: 14), LMAppThemeHelper.getTitleColor())
    }

    private func itemLabel(_ key: String) -> NSTextField {
        PREFLabel(KXL(key, "Main"), .systemFont(ofSize: 12), LMAppThemeHelper.getTitleColor())
    }

    private func lightLabel(_ key: String, _ color: NSColor = LMAppThemeHelper.getTitleColor()) -> NSTextField {
        PREFLabel(KXL(key, "Main"), NSFontHelper.getLightSystemFont(12), color)
    }

    private func radioButton(_ action: Selector) -> NSButton {
        let radio = NSButton(frame: NSRect(x: 0, y: 0, width: 14, height: 14))
        radio.wantsLayer = true
        radio.isBordered = false
        radio.layer?.backgroundColor = NSColor.clear.cgColor
        radio.setButtonType(.radio)
        radio.allowsMixedState = false
        radio.title = ""
        radio.target = self
        radio.action = action
        radio.translatesAutoresizingMaskIntoConstraints = false
        return radio
    }

    private func setRadio(_ button: NSButton?, on: Bool) {
        button?.state = on ? .on : .off
        button?.image = on ? Self.radioDown : Self.radioNormal
    }

    // MARK: - Layout

    private func setupViews() {
        let cView: NSView = view

        // 自动卸载残留
        let autoTitle = titleLabel("自动检测卸载残留")
        let autoDesc = lightLabel("需要保持状态栏开启才能正常使用。开启后，当拖动应用到废纸篓卸载时，将提示强力\n清理残留文件。",
                                  NSColor(hex: 0x94979B))
        autoDesc.maximumNumberOfLines = 2

        let autoSwitch = COSwitch()
        autoUninstallSwitch = autoSwitch
        autoSwitch.isOn = KXSharedDefaults.bool(KXPrefKey.enableTrashWatch) && checkFullDiskAuthorizationStatus()
        autoSwitch.onValueChanged = { [weak self] button in
            guard let self else { return }
            self.checkPermissionAndOpenWindow(with: button)
            self.saveTrashCheckStatus(button.isOn)
        }

        let uninstallLine = NSView()
        uninstallLineView = uninstallLine
        cView.addSubview(uninstallLine)

        // 废纸篓清理提醒
        let trashTitle = titleLabel("废纸篓清理提醒")
        cView.addSubview(trashTitle)
        let trashSwitch = COSwitch()
        trashSizeCheckSwitch = trashSwitch
        cView.addSubview(trashSwitch)
        updateUninstallSwitchState()
        trashSwitch.onValueChanged = { [weak self] button in
            guard let self else { return }
            self.checkPermissionAndOpenWindow(with: button)
            self.saveTrashSizeCheckStatus(button.isOn)
        }

        let deleteFileRadio = radioButton(#selector(trashSizeCheckWhenDeleteFile))
        deleteFileRadioBtn = deleteFileRadio
        let deleteFileDesc = itemLabel("删除文件到废纸篓时提醒")
        let overSizeRadio = radioButton(#selector(trashSizeCheckWhenOverSize))
        overSizeRadioBtn = overSizeRadio
        let overSizeDesc = itemLabel("垃圾大小超过")

        let popUp = NSPopUpButton()
        popUpButton = popUp
        popUp.alignment = .center
        popUp.addItems(withTitles: ["500 MB", "1 GB", "2 GB"])
        popUp.selectItem(at: 1)
        popUp.target = self
        popUp.action = #selector(popUpBtnAction(_:))

        let overSizeDescEnd = itemLabel("时提醒")
        if KXLanguage.isChinese { cView.addSubview(overSizeDescEnd) }
        cView.addSubview(popUp)
        cView.addSubview(deleteFileRadio)
        cView.addSubview(deleteFileDesc)
        cView.addSubview(overSizeRadio)
        cView.addSubview(overSizeDesc)

        initPopUpButton()
        updateTrashSizeCheckRadioBtn()

        let trashLine = NSView()
        trashSizeCheckLineView = trashLine
        cView.addSubview(trashLine)

        // 关闭主面板
        let dockTitle = titleLabel("关闭主面板")
        let dockMin = radioButton(#selector(dockMinValueChange(_:)))
        let dockMinDesc = lightLabel("最小化到程序坞（Dock栏），不退出程序")
        let dockExit = radioButton(#selector(dockExitValueChange(_:)))
        let dockExitDesc = lightLabel("直接退出程序")
        let tipLabel = lightLabel("10.14系统后dock栏会默认保留近期使用的3款应用程序，", NSColor(hex: 0x999999))
        tipLabel.maximumNumberOfLines = 2
        let systemSettingBtn = lightLabel("更改设置", NSColor(hex: 0x057CFF))
        systemSettingBtn.addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(gotoSystemSettingPage)))

        radioControls[1] = dockMin
        radioControls[0] = dockExit
        let dockOn = KXSharedDefaults.bool(KXPrefKey.dockOnOffState)
        setRadio(dockMin, on: dockOn)
        setRadio(dockExit, on: !dockOn)

        // 语言设置
        let languageLine = NSView()
        languageLineView = languageLine
        let languageCh = radioButton(#selector(languageChangeToCh(_:)))
        let languageChDesc = lightLabel("简体中文")
        let languageEn = radioButton(#selector(languageChangeToEn(_:)))
        let languageEnDesc = lightLabel("English")
        radioControls[3] = languageCh
        radioControls[2] = languageEn
        setRadio(languageCh, on: KXLanguage.isChinese)
        setRadio(languageEn, on: !KXLanguage.isChinese)
        let languageTitle = titleLabel("语言设置")

        // 主题设置
        let themeTitle = titleLabel("主题设置")
        let themeDesc = lightLabel("仅支持macOS 10.14系统及以上", NSColor(hex: 0x94979B))
        let lightRadio = radioButton(#selector(changeThemeToLight(_:)))
        lightThemeRadioBtn = lightRadio
        let darkRadio = radioButton(#selector(changeThemeToDark(_:)))
        darkThemeRadioBtn = darkRadio
        let followRadio = radioButton(#selector(changeThemeToFollowSystem(_:)))
        followSystemThemeRadioBtn = followRadio
        updateThemeRadioBtn()
        let lightDesc = lightLabel("浅色主题")
        let darkDesc = lightLabel("深色主题")
        let followDesc = lightLabel("跟随系统")
        let themeLine = NSView()
        themeLineView = themeLine

        for sub in [autoTitle, autoDesc, autoSwitch, dockTitle, dockMin, dockExit, dockMinDesc, dockExitDesc, tipLabel,
                    systemSettingBtn, languageLine, languageTitle, languageCh, languageChDesc, languageEn, languageEnDesc,
                    themeTitle, themeDesc, lightRadio, darkRadio, followRadio, darkDesc, lightDesc, followDesc, themeLine] {
            cView.addSubview(sub)
        }

        // 语言设置
        languageTitle.prefPin { [
            $0.leftAnchor.constraint(equalTo: cView.leftAnchor, constant: 28),
            $0.topAnchor.constraint(equalTo: cView.topAnchor, constant: 20),
        ] }
        pinRadio(languageCh, left: languageTitle.rightAnchor, offset: 34, centerY: languageTitle.centerYAnchor)
        pinDesc(languageChDesc, after: languageCh, offset: 8)
        pinRadio(languageEn, left: languageChDesc.rightAnchor, offset: 28, centerY: languageCh.centerYAnchor)
        pinDesc(languageEnDesc, after: languageEn, offset: 8)
        languageLine.prefPin { [
            $0.topAnchor.constraint(equalTo: languageTitle.bottomAnchor, constant: 20),
            $0.centerXAnchor.constraint(equalTo: cView.centerXAnchor),
            $0.widthAnchor.constraint(equalTo: cView.widthAnchor),
            $0.heightAnchor.constraint(equalToConstant: 1),
        ] }

        // 主题设置 (macOS 13+: description hidden, radios enabled)
        themeTitle.prefPin { [
            $0.topAnchor.constraint(equalTo: languageLine.bottomAnchor, constant: 20),
            $0.leftAnchor.constraint(equalTo: cView.leftAnchor, constant: 28),
        ] }
        themeDesc.isHidden = true
        lightRadio.prefPin { [
            $0.leadingAnchor.constraint(equalTo: cView.leadingAnchor, constant: 29),
            $0.topAnchor.constraint(equalTo: themeTitle.bottomAnchor, constant: 11),
            $0.widthAnchor.constraint(equalToConstant: 14),
            $0.heightAnchor.constraint(equalToConstant: 14),
        ] }
        pinDesc(lightDesc, after: lightRadio, offset: 8)
        pinRadio(darkRadio, left: lightDesc.rightAnchor, offset: 28, centerY: lightDesc.centerYAnchor)
        pinDesc(darkDesc, after: darkRadio, offset: 8)
        pinRadio(followRadio, left: darkDesc.rightAnchor, offset: 28, centerY: darkDesc.centerYAnchor)
        pinDesc(followDesc, after: followRadio, offset: 8)
        themeLine.prefPin { [
            $0.topAnchor.constraint(equalTo: lightDesc.bottomAnchor, constant: 20),
            $0.leftAnchor.constraint(equalTo: cView.leftAnchor),
            $0.widthAnchor.constraint(equalTo: cView.widthAnchor),
            $0.heightAnchor.constraint(equalToConstant: 1),
        ] }

        // 自动检测卸载残留
        autoTitle.prefPin { [
            $0.leftAnchor.constraint(equalTo: cView.leftAnchor, constant: 28),
            $0.topAnchor.constraint(equalTo: themeLine.bottomAnchor, constant: 20),
        ] }
        pinSwitch(autoSwitch, centerY: autoTitle.centerYAnchor)
        autoDesc.prefPin { [
            $0.topAnchor.constraint(equalTo: autoTitle.bottomAnchor, constant: 9),
            $0.leadingAnchor.constraint(equalTo: cView.leadingAnchor, constant: 29),
            $0.rightAnchor.constraint(equalTo: cView.rightAnchor, constant: -20),
        ] }
        uninstallLine.prefPin { [
            $0.topAnchor.constraint(equalTo: autoDesc.bottomAnchor, constant: 20),
            $0.leftAnchor.constraint(equalTo: cView.leftAnchor),
            $0.rightAnchor.constraint(equalTo: cView.rightAnchor),
            $0.heightAnchor.constraint(equalToConstant: 1),
        ] }

        // 废纸篓检测
        trashTitle.prefPin { [
            $0.topAnchor.constraint(equalTo: uninstallLine.bottomAnchor, constant: 20),
            $0.leadingAnchor.constraint(equalTo: cView.leadingAnchor, constant: 29),
        ] }
        pinSwitch(trashSwitch, centerY: trashTitle.centerYAnchor)
        deleteFileRadio.prefPin { [
            $0.leftAnchor.constraint(equalTo: trashTitle.leftAnchor),
            $0.topAnchor.constraint(equalTo: trashTitle.bottomAnchor, constant: 11),
        ] }
        pinDesc(deleteFileDesc, after: deleteFileRadio, offset: 5)
        overSizeRadio.prefPin { [
            $0.topAnchor.constraint(equalTo: deleteFileRadio.bottomAnchor, constant: 11),
            $0.leftAnchor.constraint(equalTo: deleteFileRadio.leftAnchor),
        ] }
        pinDesc(overSizeDesc, after: overSizeRadio, offset: 5)
        popUp.prefPin { [
            $0.leftAnchor.constraint(equalTo: overSizeDesc.rightAnchor, constant: 5),
            $0.centerYAnchor.constraint(equalTo: overSizeDesc.centerYAnchor),
            $0.heightAnchor.constraint(equalToConstant: 19),
            $0.widthAnchor.constraint(equalToConstant: 75),
        ] }
        if KXLanguage.isChinese {
            overSizeDescEnd.prefPin { [
                $0.leftAnchor.constraint(equalTo: popUp.rightAnchor, constant: 5),
                $0.centerYAnchor.constraint(equalTo: popUp.centerYAnchor),
            ] }
        }
        trashLine.prefPin { [
            $0.topAnchor.constraint(equalTo: overSizeRadio.bottomAnchor, constant: 20),
            $0.leftAnchor.constraint(equalTo: cView.leftAnchor),
            $0.rightAnchor.constraint(equalTo: cView.rightAnchor),
            $0.heightAnchor.constraint(equalToConstant: 1),
        ] }

        // 关闭主面板
        dockTitle.prefPin { [
            $0.topAnchor.constraint(equalTo: trashLine.bottomAnchor, constant: 20),
            $0.leadingAnchor.constraint(equalTo: cView.leadingAnchor, constant: 29),
        ] }
        dockMin.prefPin { [
            $0.leadingAnchor.constraint(equalTo: cView.leadingAnchor, constant: 29),
            $0.topAnchor.constraint(equalTo: dockTitle.bottomAnchor, constant: 11),
            $0.widthAnchor.constraint(equalToConstant: 14),
            $0.heightAnchor.constraint(equalToConstant: 14),
        ] }
        pinDesc(dockMinDesc, after: dockMin, offset: 8)
        pinRadio(dockExit, left: dockMinDesc.rightAnchor, offset: 28, centerY: dockMin.centerYAnchor)
        pinDesc(dockExitDesc, after: dockExit, offset: 8)
        tipLabel.prefPin { [
            $0.topAnchor.constraint(equalTo: dockMin.bottomAnchor, constant: 10),
            $0.leftAnchor.constraint(equalTo: dockMin.leftAnchor),
        ] }
        if KXLanguage.isChinese {
            systemSettingBtn.prefPin { [
                $0.bottomAnchor.constraint(equalTo: tipLabel.bottomAnchor),
                $0.leftAnchor.constraint(equalTo: tipLabel.rightAnchor, constant: -5),
            ] }
        } else {
            systemSettingBtn.prefPin { [
                $0.bottomAnchor.constraint(equalTo: tipLabel.bottomAnchor),
                $0.rightAnchor.constraint(equalTo: cView.rightAnchor, constant: -340),
            ] }
        }
    }

    private func pinRadio(_ radio: NSView, left: NSLayoutXAxisAnchor, offset: CGFloat, centerY: NSLayoutYAxisAnchor) {
        radio.prefPin { [
            $0.leftAnchor.constraint(equalTo: left, constant: offset),
            $0.centerYAnchor.constraint(equalTo: centerY),
            $0.widthAnchor.constraint(equalToConstant: 14),
            $0.heightAnchor.constraint(equalToConstant: 14),
        ] }
    }

    private func pinDesc(_ label: NSView, after anchorView: NSView, offset: CGFloat) {
        label.prefPin { [
            $0.leftAnchor.constraint(equalTo: anchorView.rightAnchor, constant: offset),
            $0.centerYAnchor.constraint(equalTo: anchorView.centerYAnchor),
        ] }
    }

    private func pinSwitch(_ control: NSView, centerY: NSLayoutYAxisAnchor) {
        control.prefPin { [
            $0.centerYAnchor.constraint(equalTo: centerY),
            $0.rightAnchor.constraint(equalTo: view.rightAnchor, constant: -30),
            $0.widthAnchor.constraint(equalToConstant: 40),
            $0.heightAnchor.constraint(equalToConstant: 19),
        ] }
    }

    // MARK: - Trash watch

    @objc private func updateUninstallSwitchState() {
        let authorized = checkFullDiskAuthorizationStatus()
        autoUninstallSwitch?.updateSwitchState(authorized && KXSharedDefaults.bool(KXPrefKey.enableTrashWatch))
        trashSizeCheckSwitch?.updateSwitchState(authorized && KXSharedDefaults.bool(KXPrefKey.enableTrashSizeWatch))
    }

    private func checkFullDiskAuthorizationStatus() -> Bool {
        QMFullDiskAccessManager.getFullDiskAuthorationStatus() == .authorized
    }

    private var isMonitorRunning: Bool { KXMonitorLauncher.isRunning }

    private func saveStatus(for button: COSwitch) {
        if button === autoUninstallSwitch {
            saveTrashCheckStatus(true)
        } else if button === trashSizeCheckSwitch {
            saveTrashSizeCheckStatus(true)
        }
    }

    private func checkPermissionAndOpenWindow(with button: COSwitch) {
        let authorized = checkFullDiskAuthorizationStatus()
        guard button.isOn else { return }
        // 如果没有授权，状态栏在，“前往授权”
        if !authorized && isMonitorRunning {
            showFullDiskAccessRequest(title: KXL("macOS 10.15系统，需授权 KoiX Cleaner 废纸篓访问权限才可开启。点击“前往授权”。", "Main"),
                                      okTitle: KXText("前往授权", "Authorize"),
                                      onClose: { button.isOn = false },
                                      onOK: { [weak self] in
                                          self?.saveStatus(for: button)
                                          self?.openFullDiskPermissionGuideWindow()
                                      }, onCancel: nil)
            return
        }
        // 如果没有授权，状态栏不在, "开启并授权"
        if !authorized && !isMonitorRunning {
            showFullDiskAccessRequest(title: KXL("macOS 10.15系统，需要打开状态栏并且授权 KoiX Cleaner 废纸篓访问权限才可开启。要开启并授权吗？", "Main"),
                                      okTitle: KXL("开启并授权", "Main"),
                                      onClose: { button.isOn = false },
                                      onOK: { [weak self] in
                                          self?.saveStatus(for: button)
                                          KXMonitorLauncher.launch()
                                          self?.openFullDiskPermissionGuideWindow()
                                      }, onCancel: nil)
            return
        }
        // 如果已经授权，状态栏不在，“打开状态栏”
        if authorized && !isMonitorRunning {
            showFullDiskAccessRequest(title: KXL("需要打开状态栏才可开启。要打开吗？", "Main"),
                                      okTitle: KXL("打开状态栏", "Main"),
                                      onClose: nil,
                                      onOK: { [weak self] in
                                          KXMonitorLauncher.launch()
                                          button.updateSwitchState(true)
                                          self?.saveStatus(for: button)
                                      }, onCancel: { button.isOn = false })
        }
    }

    /// Port of FullDiskAccessPermissionViewController's request sheet (OK / Cancel, closing = cancel).
    private func showFullDiskAccessRequest(title: String, okTitle: String, onClose: (() -> Void)?,
                                           onOK: @escaping () -> Void, onCancel: (() -> Void)?) {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = title
        alert.addButton(withTitle: okTitle)
        alert.addButton(withTitle: KXL("取消", "Main"))
        let handler: (NSApplication.ModalResponse) -> Void = { response in
            if response == .alertFirstButtonReturn {
                onOK()
            } else {
                onCancel?()
                onClose?()
            }
        }
        if let window = view.window {
            alert.beginSheetModal(for: window, completionHandler: handler)
        } else {
            handler(alert.runModal())
        }
    }

    /// Port of openFullDiskPermissinGuideWindow (LMPermissionGuideWndController).
    private func openFullDiskPermissionGuideWindow() {
        QMFullDiskAccessManager.openFullDiskAuthPrefreence()
        if !isMonitorRunning { KXMonitorLauncher.launch() }
        KXSharedDefaults.set(true, KXPrefKey.enableTrashWatch)
    }

    private func saveTrashCheckStatus(_ status: Bool) {
        KXSharedDefaults.set(status, KXPrefKey.enableTrashWatch)
        KXSharedDefaults.post(KXConstants.Notification.monitorReloadPreferences)
    }

    private func saveTrashSizeCheckStatus(_ status: Bool) {
        KXSharedDefaults.set(status, KXPrefKey.enableTrashSizeWatch)
        KXSharedDefaults.post(KXConstants.Notification.monitorReloadPreferences)
        if !status {
            resetTrashSizeCheckRadioBtn()
            return
        }
        updateTrashSizeCheckRadioBtn()
    }

    @objc private func trashSizeCheckWhenDeleteFile() {
        KXSharedDefaults.set(Self.trashSizeWatchWhenDeleteFile, Self.trashSizeWatchStatusKey)
        updateTrashSizeCheckRadioBtn()
    }

    @objc private func trashSizeCheckWhenOverSize() {
        KXSharedDefaults.set(Self.trashSizeWatchWhenOverSize, Self.trashSizeWatchStatusKey)
        updateTrashSizeCheckRadioBtn()
    }

    private func updateTrashSizeCheckRadioBtn() {
        resetTrashSizeCheckRadioBtn()
        guard trashSizeCheckSwitch?.isOn == true else { return }
        switch KXSharedDefaults.integer(Self.trashSizeWatchStatusKey) {
        case Self.trashSizeWatchWhenDeleteFile:
            deleteFileRadioBtn?.isEnabled = true
            overSizeRadioBtn?.isEnabled = true
            popUpButton?.isEnabled = false
            setRadio(deleteFileRadioBtn, on: true)
        case 0, Self.trashSizeWatchWhenOverSize:
            deleteFileRadioBtn?.isEnabled = true
            overSizeRadioBtn?.isEnabled = true
            popUpButton?.isEnabled = true
            setRadio(overSizeRadioBtn, on: true)
        default:
            break
        }
    }

    private func resetTrashSizeCheckRadioBtn() {
        setRadio(deleteFileRadioBtn, on: false)
        setRadio(overSizeRadioBtn, on: false)
        deleteFileRadioBtn?.isEnabled = false
        overSizeRadioBtn?.isEnabled = false
        popUpButton?.isEnabled = false
    }

    private func initPopUpButton() {
        switch KXSharedDefaults.integer(Self.trashSizeWatchThresholdKey) {
        case 500: popUpButton?.selectItem(at: 0)
        case 0, 1024: popUpButton?.selectItem(at: 1)
        case 2048: popUpButton?.selectItem(at: 2)
        default: break
        }
    }

    @objc private func popUpBtnAction(_ sender: NSPopUpButton) {
        let size: Int
        switch sender.indexOfSelectedItem {
        case 0: size = 500
        case 2: size = 2048
        default: size = 1024
        }
        KXSharedDefaults.set(size, Self.trashSizeWatchThresholdKey)
    }

    // MARK: - Theme

    private func updateThemeRadioBtn() {
        setRadio(darkThemeRadioBtn, on: false)
        setRadio(lightThemeRadioBtn, on: false)
        setRadio(followSystemThemeRadioBtn, on: false)
        switch KXSharedDefaults.integer(KXPrefKey.themeMode) {
        case Self.lightMode: setRadio(lightThemeRadioBtn, on: true)
        case Self.darkMode: setRadio(darkThemeRadioBtn, on: true)
        case Self.followSystem: setRadio(followSystemThemeRadioBtn, on: true)
        default: break
        }
    }

    @objc private func changeThemeToLight(_ sender: Any?) {
        NSApp.appearance = NSAppearance(named: .aqua)
        saveTheme(Self.lightMode)
    }

    @objc private func changeThemeToDark(_ sender: Any?) {
        NSApp.appearance = NSAppearance(named: .darkAqua)
        saveTheme(Self.darkMode)
    }

    @objc private func changeThemeToFollowSystem(_ sender: Any?) {
        NSApp.appearance = nil
        saveTheme(Self.followSystem)
    }

    private func saveTheme(_ mode: Int) {
        KXSharedDefaults.set(mode, KXPrefKey.themeMode)
        updateThemeRadioBtn()
        KXSharedDefaults.post(KXPrefKey.themeMode)
        KXSharedDefaults.post(Self.themeChangedNotification)
    }

    // MARK: - Dock

    @objc private func gotoSystemSettingPage() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Library/PreferencePanes/Dock.prefPane"))
    }

    @objc private func dockMinValueChange(_ sender: NSButton) {
        guard sender.state == .on else { return }
        KXSharedDefaults.set(true, KXPrefKey.dockOnOffState)
        setRadio(radioControls[0], on: false)
        setRadio(radioControls[1], on: true)
    }

    @objc private func dockExitValueChange(_ sender: NSButton) {
        guard sender.state == .on else { return }
        KXSharedDefaults.set(false, KXPrefKey.dockOnOffState)
        setRadio(radioControls[0], on: true)
        setRadio(radioControls[1], on: false)
    }

    // MARK: - Language

    @objc private func languageChangeToCh(_ sender: NSButton) {
        restoreLanguageRadios()
        if KXLanguage.isChinese { return }
        changeAppLanguage("zh-Hans")
    }

    @objc private func languageChangeToEn(_ sender: NSButton) {
        restoreLanguageRadios()
        if !KXLanguage.isChinese { return }
        changeAppLanguage("en")
    }

    /// The radio images only change after the relaunch, like the original.
    private func restoreLanguageRadios() {
        setRadio(radioControls[3], on: KXLanguage.isChinese)
        setRadio(radioControls[2], on: !KXLanguage.isChinese)
    }

    private func changeAppLanguage(_ language: String) {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = KXL("KoiX Cleaner 将会自动重启，重启后语言切换生效。", "Main")
        alert.informativeText = KXL("无需重启系统，仅重启 KoiX Cleaner 应用。", "Main")
        alert.addButton(withTitle: KXL("好的", "Main"))
        alert.addButton(withTitle: KXL("取消", "Main"))
        let handler: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .alertFirstButtonReturn else { return }
            KXLanguage.userLanguage = language
            KXSharedDefaults.post("user_language_change")
            KXSharedDefaults.post(KXConstants.Notification.languageChanged)
            NotificationCenter.default.post(name: Notification.Name("need_relaunch_app"), object: nil)
            Self.relaunchApp()
        }
        if let window = view.window {
            alert.beginSheetModal(for: window, completionHandler: handler)
        } else {
            handler(alert.runModal())
        }
    }

    /// Starts a detached `sleep 1; open -n <app>` and quits, so the new language takes effect.
    static func relaunchApp() {
        UserDefaults.standard.synchronize()
        let path = Bundle.main.bundlePath.replacingOccurrences(of: "'", with: "'\\''")
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 1; /usr/bin/open -n '\(path)'"]
        do {
            try task.run()
        } catch {
            NSLog("relaunch failed: \(error)")
            return
        }
        NSApp.terminate(nil)
    }
}

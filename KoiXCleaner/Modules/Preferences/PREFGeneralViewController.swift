// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Language, theme, leftovers watch,
/// trash size reminder and the close-main-panel (dock) behaviour.
final class PREFGeneralViewController: PREFPageViewController {
    /// Helper preference keys and values.
    static let trashSizeWatchStatusKey = "trash_size_watch_status"
    static let trashSizeWatchThresholdKey = "trash_size_watch_threshold"
    static let trashSizeWatchDisable = -1
    static let trashSizeWatchWhenDeleteFile = 1
    static let trashSizeWatchWhenOverSize = 2
    static let themeChangedNotification = "theme_changed_notify"
    static let lightMode = 1
    static let darkMode = 2
    static let followSystem = 0


    private weak var languagePopUp: NSPopUpButton?
    private var themeOptions: [(mode: Int, view: PREFThemeOption)] = []
    private weak var autoUninstallSwitch: PREFSwitch?
    private weak var overSizeRadioBtn: NSButton?
    private weak var deleteFileRadioBtn: NSButton?
    private weak var popUpButton: NSPopUpButton?
    private weak var overSizeSuffix: NSTextField?
    private weak var trashSizeCheckSwitch: PREFSwitch?
    private weak var dockMinRadio: NSButton?
    private weak var dockExitRadio: NSButton?

    override func viewDidLoad() {
        super.viewDidLoad()
        setupViews()
        finishPage()
        NotificationCenter.default.addObserver(self, selector: #selector(updateUninstallSwitchState),
                                               name: NSWindow.didBecomeMainNotification, object: nil)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func setRadio(_ button: NSButton?, on: Bool) {
        button?.state = on ? .on : .off
    }

    // MARK: - Layout

    private func setupViews() {
        page.addSection(KXText("外观与语言", "Appearance & Language"), group: PREFGroup(rows: [themeRow(), languageRow()]))
        page.addSection(KXText("废纸篓", "Trash"), group: PREFGroup(rows: [uninstallRow(), trashReminderRow()]))
        page.addSection(KXText("主窗口", "Main Window"), group: PREFGroup(rows: [dockRow()]), footer: dockFooter())
        page.addSection(KXText("软件更新", "Software Update"), group: PREFGroup(rows: [autoUpdateRow()]))
        updateUninstallSwitchState()
        initPopUpButton()
        updateTrashSizeCheckRadioBtn()
    }

    private func languageRow() -> NSView {
        let popUp = NSPopUpButton(frame: .zero, pullsDown: false)
        // Each language is listed under its own name.
        popUp.addItems(withTitles: Self.languages.map(\.title))
        popUp.selectItem(at: Self.languageIndex)
        popUp.target = self
        popUp.action = #selector(languagePopUpChanged(_:))
        languagePopUp = popUp
        return PREFRow(title: KXText("语言", "Language"),
                       detail: KXText("切换后将重新启动 KoiX Cleaner。", "KoiX Cleaner restarts to apply the change."),
                       accessory: popUp)
    }

    private func themeRow() -> NSView {
        let choices: [(Int, PREFThemeOption.Style, String)] = [
            (Self.lightMode, .light, KXText("浅色", "Light")),
            (Self.followSystem, .auto, KXText("跟随系统", "Match System")),
            (Self.darkMode, .dark, KXText("深色", "Dark")),
        ]
        themeOptions = choices.map { mode, style, title in
            let option = PREFThemeOption(style: style, title: title)
            option.onSelect = { [weak self] in self?.applyTheme(mode) }
            return (mode, option)
        }
        let picker = NSStackView(views: themeOptions.map(\.view))
        picker.spacing = 16
        updateThemeRadioBtn()
        return PREFRow(title: KXText("主题", "Theme"),
                       detail: KXText("选择 KoiX Cleaner 的配色。", "Choose how KoiX Cleaner looks."),
                       body: picker)
    }

    private func uninstallRow() -> NSView {
        let autoSwitch = PREFSwitch()
        autoUninstallSwitch = autoSwitch
        autoSwitch.updateSwitchState(KXSharedDefaults.bool(KXPrefKey.enableTrashWatch) && checkFullDiskAuthorizationStatus())
        autoSwitch.onValueChanged = { [weak self] button in
            guard let self else { return }
            self.checkPermissionAndOpenWindow(with: button)
            self.saveTrashCheckStatus(button.isOn)
        }
        return PREFRow(title: KXL("自动检测卸载残留", "Main"),
                       detail: KXText("把应用拖到废纸篓卸载时，提示清理它留下的残留文件。需要开启状态栏。",
                                      "When you drag an app to the Trash, offer to remove its leftover files. Requires the menu bar icon."),
                       accessory: autoSwitch)
    }

    private func trashReminderRow() -> NSView {
        let trashSwitch = PREFSwitch()
        trashSizeCheckSwitch = trashSwitch
        trashSwitch.onValueChanged = { [weak self] button in
            guard let self else { return }
            self.checkPermissionAndOpenWindow(with: button)
            self.saveTrashSizeCheckStatus(button.isOn)
        }

        let deleteFileRadio = PREFRadio(KXText("删除文件到废纸篓时提醒", "When files are moved to the Trash"),
                                        target: self, action: #selector(trashSizeCheckWhenDeleteFile))
        deleteFileRadioBtn = deleteFileRadio
        let overSizeRadio = PREFRadio(KXText("废纸篓超过", "When the Trash exceeds"),
                                      target: self, action: #selector(trashSizeCheckWhenOverSize))
        overSizeRadioBtn = overSizeRadio

        let popUp = NSPopUpButton(frame: .zero, pullsDown: false)
        popUp.controlSize = .small
        popUp.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        popUp.addItems(withTitles: ["500 MB", "1 GB", "2 GB"])
        popUp.selectItem(at: 1)
        popUp.target = self
        popUp.action = #selector(popUpBtnAction(_:))
        popUpButton = popUp

        let overSizeLine = NSStackView(views: [overSizeRadio, popUp])
        overSizeLine.spacing = 6
        overSizeLine.alignment = .centerY
        if KXLanguage.isChinese {
            let suffix = PREFTextLabel(KXZh("时提醒"))
            overSizeSuffix = suffix
            overSizeLine.addArrangedSubview(suffix)
        }

        let options = NSStackView(views: [deleteFileRadio, overSizeLine])
        options.orientation = .vertical
        options.alignment = .leading
        options.spacing = 8
        return PREFRow(title: KXL("废纸篓清理提醒", "Main"), accessory: trashSwitch, body: options)
    }

    private func dockRow() -> NSView {
        let dockMin = PREFRadio(KXText("最小化到程序坞，不退出程序", "Keep KoiX Cleaner running in the Dock"),
                                target: self, action: #selector(dockMinValueChange(_:)))
        let dockExit = PREFRadio(KXText("直接退出程序", "Quit KoiX Cleaner"),
                                 target: self, action: #selector(dockExitValueChange(_:)))
        dockMinRadio = dockMin
        dockExitRadio = dockExit
        let dockOn = KXSharedDefaults.bool(KXPrefKey.dockOnOffState)
        setRadio(dockMin, on: dockOn)
        setRadio(dockExit, on: !dockOn)

        let options = NSStackView(views: [dockMin, dockExit])
        options.orientation = .vertical
        options.alignment = .leading
        options.spacing = 8
        return PREFRow(title: KXText("关闭主窗口时", "When closing the main window"), body: options)
    }

    private func dockFooter() -> NSView {
        let tip = PREFTextLabel(KXText("程序坞默认会显示最近使用的应用。", "The Dock shows recently used apps by default."),
                                size: 11, color: .secondaryLabelColor)
        let link = PREFLinkButton(KXText("程序坞设置…", "Dock Settings…"), target: self, action: #selector(gotoSystemSettingPage))
        let line = NSStackView(views: [tip, link])
        line.spacing = 4
        line.alignment = .firstBaseline
        return line
    }

    // MARK: - Trash watch

    @objc private func updateUninstallSwitchState() {
        let authorized = checkFullDiskAuthorizationStatus()
        autoUninstallSwitch?.updateSwitchState(authorized && KXSharedDefaults.bool(KXPrefKey.enableTrashWatch))
        trashSizeCheckSwitch?.updateSwitchState(authorized && KXSharedDefaults.bool(KXPrefKey.enableTrashSizeWatch))
    }

    private func checkFullDiskAuthorizationStatus() -> Bool {
        KXFullDiskAccessManager.getFullDiskAuthorationStatus() == .authorized
    }

    private func autoUpdateRow() -> NSView {
        let autoSwitch = PREFSwitch()
        autoSwitch.updateSwitchState(KXSharedDefaults.bool(KXPrefKey.updateAutoCheck, default: true))
        autoSwitch.onValueChanged = { KXSharedDefaults.set($0.isOn, KXPrefKey.updateAutoCheck) }
        return PREFRow(title: KXText("自动检查更新", "Check for updates automatically"),
                       detail: KXText("每天向 GitHub 查询一次最新版本，发现新版本时提示。不会自动下载或安装。",
                                      "Asks GitHub for the latest version once a day and tells you when there is one. "
                                          + "Nothing is downloaded or installed on its own."),
                       accessory: autoSwitch)
    }

    private var isHelperRunning: Bool { KXHelperLauncher.isRunning }

    private func saveStatus(for button: PREFSwitch) {
        if button === autoUninstallSwitch {
            saveTrashCheckStatus(true)
        } else if button === trashSizeCheckSwitch {
            saveTrashSizeCheckStatus(true)
        }
    }

    private func checkPermissionAndOpenWindow(with button: PREFSwitch) {
        let authorized = checkFullDiskAuthorizationStatus()
        guard button.isOn else { return }
        // 如果没有授权，状态栏在，“前往授权”
        if !authorized && isHelperRunning {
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
        if !authorized && !isHelperRunning {
            showFullDiskAccessRequest(title: KXL("macOS 10.15系统，需要打开状态栏并且授权 KoiX Cleaner 废纸篓访问权限才可开启。要开启并授权吗？", "Main"),
                                      okTitle: KXL("开启并授权", "Main"),
                                      onClose: { button.isOn = false },
                                      onOK: { [weak self] in
                                          self?.saveStatus(for: button)
                                          KXHelperLauncher.launch()
                                          self?.openFullDiskPermissionGuideWindow()
                                      }, onCancel: nil)
            return
        }
        // 如果已经授权，状态栏不在，“打开状态栏”
        if authorized && !isHelperRunning {
            showFullDiskAccessRequest(title: KXL("需要打开状态栏才可开启。要打开吗？", "Main"),
                                      okTitle: KXL("打开状态栏", "Main"),
                                      onClose: nil,
                                      onOK: { [weak self] in
                                          KXHelperLauncher.launch()
                                          button.updateSwitchState(true)
                                          self?.saveStatus(for: button)
                                      }, onCancel: { button.isOn = false })
        }
    }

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

    private func openFullDiskPermissionGuideWindow() {
        KXFullDiskAccessManager.openFullDiskAuthPrefreence()
        if !isHelperRunning { KXHelperLauncher.launch() }
        KXSharedDefaults.set(true, KXPrefKey.enableTrashWatch)
    }

    private func saveTrashCheckStatus(_ status: Bool) {
        KXSharedDefaults.set(status, KXPrefKey.enableTrashWatch)
        KXSharedDefaults.post(KXConstants.Notification.helperReloadPreferences)
    }

    private func saveTrashSizeCheckStatus(_ status: Bool) {
        KXSharedDefaults.set(status, KXPrefKey.enableTrashSizeWatch)
        KXSharedDefaults.post(KXConstants.Notification.helperReloadPreferences)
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
            setPopUpEnabled(false)
            setRadio(deleteFileRadioBtn, on: true)
        case 0, Self.trashSizeWatchWhenOverSize:
            deleteFileRadioBtn?.isEnabled = true
            overSizeRadioBtn?.isEnabled = true
            setPopUpEnabled(true)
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
        setPopUpEnabled(false)
    }

    private func setPopUpEnabled(_ enabled: Bool) {
        popUpButton?.isEnabled = enabled
        overSizeSuffix?.textColor = enabled ? .labelColor : .disabledControlTextColor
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
        let mode = KXSharedDefaults.integer(KXPrefKey.themeMode)
        for option in themeOptions { option.view.isSelected = option.mode == mode }
    }

    private func applyTheme(_ mode: Int) {
        switch mode {
        case Self.lightMode: NSApp.appearance = NSAppearance(named: .aqua)
        case Self.darkMode: NSApp.appearance = NSAppearance(named: .darkAqua)
        default: NSApp.appearance = nil
        }
        saveTheme(mode)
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
        setRadio(dockExitRadio, on: false)
        setRadio(dockMinRadio, on: true)
    }

    @objc private func dockExitValueChange(_ sender: NSButton) {
        guard sender.state == .on else { return }
        KXSharedDefaults.set(false, KXPrefKey.dockOnOffState)
        setRadio(dockExitRadio, on: true)
        setRadio(dockMinRadio, on: false)
    }

    // MARK: - Language

    /// Languages offered in the pop-up, in menu order.
    private static let languages: [(code: String, title: String)] = [
        (KXLanguage.simplifiedChinese, "简体中文"),
        (KXLanguage.traditionalChinese, "繁體中文"),
        (KXLanguage.english, "English"),
    ]

    private static var languageIndex: Int {
        languages.firstIndex { $0.code == KXLanguage.current } ?? languages.count - 1
    }

    @objc private func languagePopUpChanged(_ sender: NSPopUpButton) {
        let index = sender.indexOfSelectedItem
        // The selection only changes after the relaunch.
        restoreLanguageSelection()
        guard Self.languages.indices.contains(index), index != Self.languageIndex else { return }
        changeAppLanguage(Self.languages[index].code)
    }

    private func restoreLanguageSelection() {
        languagePopUp?.selectItem(at: Self.languageIndex)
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

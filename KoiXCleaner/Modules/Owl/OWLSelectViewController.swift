// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of OwlSelectCellView (one app row with a checkbox).
private final class OWLSelectCellView: NSView {
    let selectCheckBox = KXCheckboxButton(frame: .zero)
    let iconImageView = NSImageView()
    let labelProcess: NSTextField
    let labelAppType: NSTextField
    var selectedBlock: ((Bool) -> Void)?

    override init(frame frameRect: NSRect) {
        labelProcess = OWLUI.label("", font: NSFontHelper.getLightSystemFont(12), color: KXAppThemeHelper.getColor(.titleBlack))
        labelAppType = OWLUI.label("", font: NSFontHelper.getLightSystemFont(12), color: KXAppThemeHelper.getColor(.titleBlack))
        super.init(frame: frameRect)
        selectCheckBox.imageScaling = .scaleProportionallyDown
        selectCheckBox.title = ""
        selectCheckBox.setButtonType(.switch)
        selectCheckBox.allowsMixedState = false
        selectCheckBox.target = self
        selectCheckBox.action = #selector(selectCheckBoxClicked(_:))
        selectCheckBox.translatesAutoresizingMaskIntoConstraints = false
        addSubview(selectCheckBox)
        iconImageView.imageScaling = .scaleProportionallyUpOrDown
        iconImageView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(iconImageView)
        labelProcess.maximumNumberOfLines = 1
        labelProcess.lineBreakMode = .byTruncatingTail
        addSubview(labelProcess)
        labelAppType.maximumNumberOfLines = 1
        addSubview(labelAppType)
        NSLayoutConstraint.activate([
            selectCheckBox.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 24),
            selectCheckBox.centerYAnchor.constraint(equalTo: centerYAnchor),
            selectCheckBox.widthAnchor.constraint(equalToConstant: 14),
            selectCheckBox.heightAnchor.constraint(equalToConstant: 14),
            iconImageView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconImageView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 50),
            iconImageView.widthAnchor.constraint(equalToConstant: 20),
            iconImageView.heightAnchor.constraint(equalToConstant: 20),
            labelProcess.centerYAnchor.constraint(equalTo: centerYAnchor),
            labelProcess.leadingAnchor.constraint(equalTo: iconImageView.trailingAnchor, constant: 12),
            labelProcess.widthAnchor.constraint(equalToConstant: 230),
            labelAppType.centerYAnchor.constraint(equalTo: centerYAnchor),
            labelAppType.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 550),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    @objc private func selectCheckBoxClicked(_ sender: KXCheckboxButton) {
        selectedBlock?(sender.state != .off)
    }
}

/// Port of OwlSelectViewController: pick installed apps to add to the allow list.
final class OWLSelectViewController: KXBaseViewController, NSTableViewDelegate, NSTableViewDataSource {
    /// Called when the window closes itself (cancel / add).
    var onDismiss: (() -> Void)?

    private let frame: NSRect
    private let tableView = NSTableView()
    private let tfSelected = NSTextField(labelWithString: "")
    private let bLineview = NSView()
    private let scroller = MMScroller()
    private let listPlaceHolderView = OWLListPlaceHolderView(title: OWLL("暂无可添加应用"))
    private var scrollView: NSScrollView!
    private var appArray: [OWLSelectAppItem] = []
    private var wlModelArray: [OWLSelectAppItem] = []

    init(frame: NSRect) {
        self.frame = frame
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func loadView() {
        let contentView = NSView(frame: NSRect(x: 0, y: 0, width: frame.width, height: frame.height))
        contentView.wantsLayer = true
        contentView.layer?.backgroundColor = NSColor.white.cgColor

        let scrollRect = NSRect(x: 0, y: 52, width: frame.width, height: frame.height - 80 - 52)
        listPlaceHolderView.frame = scrollRect
        contentView.addSubview(listPlaceHolderView)

        let scrollView = NSScrollView(frame: scrollRect)
        self.scrollView = scrollView
        tableView.delegate = self
        tableView.dataSource = self
        tableView.selectionHighlightStyle = .regular
        tableView.autoresizesSubviews = true
        tableView.headerView = nil
        tableView.intercellSpacing = .zero
        tableView.style = .fullWidth
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.autoresizesSubviews = true
        scrollView.autoresizingMask = [.width, .height]
        scrollView.documentView = tableView
        scroller.wantsLayer = true
        scroller.layer?.backgroundColor = KXAppThemeHelper.getMainBgColor().cgColor
        scrollView.verticalScroller = scroller
        tableView.backgroundColor = KXAppThemeHelper.getMainBgColor()
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("owlSelectCellView"))
        column.width = scrollRect.width
        tableView.addTableColumn(column)
        tableView.frame = NSRect(x: 0, y: 0, width: scrollRect.width, height: scrollRect.height)
        contentView.addSubview(scrollView)
        view = contentView

        let tfTitle = OWLUI.label(OWLL("应用列表"), font: NSFontHelper.getMediumSystemFont(16),
                                  color: KXAppThemeHelper.getTitleColor(), alignment: .center)
        contentView.addSubview(tfTitle)

        bLineview.wantsLayer = true
        bLineview.layer?.backgroundColor = NSColor(white: 0.90, alpha: 1).cgColor
        bLineview.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(bLineview)

        let headerFont = NSFontHelper.getMediumSystemFont(12)
        let headerColor = KXAppThemeHelper.getSecondTextColor()
        let labelProcess = OWLUI.label(OWLL("软件进程"), font: headerFont, color: headerColor)
        let labelAppType = OWLUI.label(OWLL("应用类型"), font: headerFont, color: headerColor)
        contentView.addSubview(labelProcess)
        contentView.addSubview(labelAppType)

        tfSelected.font = .systemFont(ofSize: 13)
        tfSelected.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(tfSelected)

        let cancelBtn = KXBorderButton(frame: .zero)
        cancelBtn.title = OWLL("取消")
        cancelBtn.target = self
        cancelBtn.action = #selector(cancelBtnClicked(_:))
        cancelBtn.font = NSFontHelper.getRegularSystemFont(12)
        cancelBtn.translatesAutoresizingMaskIntoConstraints = false
        let addBtn = KXViewHelper.createSmallGreenButton(12, title: OWLL("添加应用"))
        addBtn.wantsLayer = true
        addBtn.layer?.cornerRadius = 2
        addBtn.target = self
        addBtn.action = #selector(addAppBtnClicked(_:))
        addBtn.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(cancelBtn)
        contentView.addSubview(addBtn)

        let english = !KXLanguage.isChinese
        NSLayoutConstraint.activate([
            tfTitle.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 9),
            tfTitle.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            labelProcess.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 52),
            labelProcess.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 52 + 5),
            labelAppType.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 52),
            labelAppType.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 550 + 5),
            bLineview.topAnchor.constraint(equalTo: contentView.topAnchor, constant: OWLUI.windowTitleHeight),
            bLineview.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            bLineview.heightAnchor.constraint(equalToConstant: 1),
            bLineview.widthAnchor.constraint(equalTo: contentView.widthAnchor),
            tfSelected.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -15),
            tfSelected.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 24),

            addBtn.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -16),
            addBtn.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            addBtn.heightAnchor.constraint(equalToConstant: 24),
            addBtn.widthAnchor.constraint(equalToConstant: 68),
            cancelBtn.centerYAnchor.constraint(equalTo: addBtn.centerYAnchor),
            cancelBtn.trailingAnchor.constraint(equalTo: addBtn.leadingAnchor, constant: -8),
            cancelBtn.widthAnchor.constraint(equalToConstant: english ? 52 : 44),
            cancelBtn.heightAnchor.constraint(equalToConstant: 24),
        ])
        loadData()
    }

    override func viewWillLayout() {
        super.viewWillLayout()
        KXAppThemeHelper.setDivideLineColorFor(bLineview)
        KXAppThemeHelper.setLayerBackgroundWithMainBgColorFor(scroller)
    }

    private func loadData() {
        appArray = OWLManager.shared.getAllAppInfo().map { OWLSelectAppItem(copying: $0) }
        reloadData()
    }

    func reloadData() {
        let wlDic = OWLManager.shared.wlDic
        wlModelArray = appArray.filter { item in
            guard let identifier = item.identifier else { return false }
            return wlDic[identifier] == nil
        }
        updateSelectLabel()
        scrollView?.isHidden = wlModelArray.isEmpty
        listPlaceHolderView.isHidden = !wlModelArray.isEmpty
        tableView.reloadData()
    }

    private func dismiss() {
        let handler = onDismiss
        onDismiss = nil
        view.window?.close()
        handler?()
    }

    @objc private func cancelBtnClicked(_ sender: Any?) {
        dismiss()
    }

    @objc private func addAppBtnClicked(_ sender: Any?) {
        var added = false
        for item in wlModelArray where item.isSelected {
            item.enableAllWatchSwitch()
            OWLManager.shared.addWhite(appItem: item)
            added = true
        }
        if added, #unavailable(macOS 15.0) {
            OWLUI.showScreenPrivacyProtectionAlert()
        }
        dismiss()
    }

    private func updateSelectLabel() {
        let selectCount = wlModelArray.filter(\.isSelected).count
        let text = String(format: OWLL("已勾选 %d 款"), selectCount)
        tfSelected.attributedStringValue = NSAttributedString(string: text, attributes: [
            .font: NSFontHelper.getLightSystemFont(12),
            .foregroundColor: NSColor(hex: 0x7E7E7E),
        ])
    }

    // MARK: NSTableViewDataSource / Delegate

    func numberOfRows(in tableView: NSTableView) -> Int { wlModelArray.count }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat { 40 }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        OWLTableRowView(frame: .zero)
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let identifier = NSUserInterfaceItemIdentifier("owlSelectCellView")
        let view = tableView.makeView(withIdentifier: identifier, owner: self) as? OWLSelectCellView ?? {
            let view = OWLSelectCellView(frame: NSRect(x: 0, y: 0, width: tableColumn?.width ?? frame.width, height: 32))
            view.identifier = identifier
            return view
        }()
        let item = wlModelArray[row]
        view.selectCheckBox.state = item.isSelected ? .on : .off
        view.selectedBlock = { [weak self] selected in
            item.isSelected = selected
            self?.updateSelectLabel()
        }

        let fm = FileManager.default
        if let iconPath = item.iconPath, !iconPath.isEmpty, fm.fileExists(atPath: iconPath) {
            if let image = NSImage(contentsOfFile: iconPath) {
                image.size = NSSize(width: 64, height: 64)
                view.iconImageView.image = image
            }
        } else if let appPath = item.appPath {
            view.iconImageView.image = NSWorkspace.shared.icon(forFile: appPath)
        } else if item.iconPath == "console" {
            view.iconImageView.image = NSImage(named: "defaultTeminate")
        } else {
            view.iconImageView.image = OWLUI.defaultAppIcon
        }
        if #available(macOS 15.0, *), let image = OWLAppImage(item, identifier: OWLKey.appleIBookIdentifier) {
            view.iconImageView.image = image
        }
        view.labelProcess.stringValue = item.name ?? ""
        view.labelAppType.stringValue = item.sysApp ? OWLL("系统应用") : OWLL("第三方应用")
        return view
    }
}

/// Port of OwlNotificationPermissionViewController: how to enable KoiXMonitor notifications.
final class OWLNotificationPermissionViewController: NSViewController {
    private let frame: NSRect

    init(frame: NSRect) {
        self.frame = frame
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func loadView() {
        view = NSView(frame: frame)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let warnImageView = NSImageView()
        warnImageView.image = NSImage(named: "owl_warn_icon")
        warnImageView.imageScaling = .scaleProportionallyUpOrDown
        warnImageView.translatesAutoresizingMaskIntoConstraints = false

        let titleTF = KXViewHelper.createNormalLabel(14, fontColor: KXAppThemeHelper.getTitleColor())
        titleTF.stringValue = OWLL("请开启通知提醒权限")
        titleTF.translatesAutoresizingMaskIntoConstraints = false

        let descTF = OWLUI.label(OWLL("若存在摄像头、麦克风或扬声器等隐私设备被调用情况，将发送通知告知隐私保护的情况"),
                                 font: NSFontHelper.getLightSystemFont(14), color: KXAppThemeHelper.getTitleColor())
        let stepTF = OWLUI.label(OWLL("步骤：\n【系统设置】——【通知】——【应用程序通知】——开启【KoiXMonitor】"),
                                 font: NSFontHelper.getLightSystemFont(14), color: NSColor(hex: 0x94979B))
        for label in [titleTF, descTF, stepTF] {
            label.cell?.wraps = true
            label.lineBreakMode = .byWordWrapping
            label.preferredMaxLayoutWidth = frame.width - 96
        }

        let stepImageView = NSImageView()
        stepImageView.image = NSImage(named: "owl_notification_step")
        stepImageView.imageScaling = .scaleProportionallyUpOrDown
        stepImageView.translatesAutoresizingMaskIntoConstraints = false

        let cancelBtn = KXBorderButton(frame: .zero)
        cancelBtn.title = OWLL("取消")
        cancelBtn.target = self
        cancelBtn.action = #selector(cancelBtnClicked(_:))
        cancelBtn.font = NSFontHelper.getRegularSystemFont(12)
        cancelBtn.translatesAutoresizingMaskIntoConstraints = false

        let goSettingBtn = KXViewHelper.createSmallGreenButton(12, title: OWLL("前往设置"))
        goSettingBtn.wantsLayer = true
        goSettingBtn.layer?.cornerRadius = 2
        goSettingBtn.target = self
        goSettingBtn.action = #selector(goSettingBtnClicked(_:))
        goSettingBtn.translatesAutoresizingMaskIntoConstraints = false

        [warnImageView, titleTF, descTF, stepTF, stepImageView, cancelBtn, goSettingBtn].forEach(view.addSubview)
        let english = !KXLanguage.isChinese
        NSLayoutConstraint.activate([
            warnImageView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            warnImageView.topAnchor.constraint(equalTo: view.topAnchor, constant: 44),
            warnImageView.widthAnchor.constraint(equalToConstant: 40),
            warnImageView.heightAnchor.constraint(equalToConstant: 40),

            titleTF.leadingAnchor.constraint(equalTo: warnImageView.trailingAnchor, constant: 16),
            titleTF.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            titleTF.topAnchor.constraint(equalTo: view.topAnchor, constant: 44),

            descTF.leadingAnchor.constraint(equalTo: titleTF.leadingAnchor),
            descTF.topAnchor.constraint(equalTo: titleTF.bottomAnchor, constant: 8),
            descTF.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),

            stepTF.leadingAnchor.constraint(equalTo: descTF.leadingAnchor),
            stepTF.topAnchor.constraint(equalTo: descTF.bottomAnchor, constant: 8),
            stepTF.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),

            stepImageView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 76),
            stepImageView.topAnchor.constraint(equalTo: stepTF.bottomAnchor, constant: 8),
            stepImageView.widthAnchor.constraint(equalToConstant: 480),
            stepImageView.heightAnchor.constraint(equalToConstant: 280),

            goSettingBtn.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -36),
            goSettingBtn.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -16),
            goSettingBtn.widthAnchor.constraint(equalToConstant: english ? 100 : 68),
            goSettingBtn.heightAnchor.constraint(equalToConstant: 24),

            cancelBtn.trailingAnchor.constraint(equalTo: goSettingBtn.leadingAnchor, constant: -8),
            cancelBtn.bottomAnchor.constraint(equalTo: goSettingBtn.bottomAnchor),
            cancelBtn.widthAnchor.constraint(equalToConstant: 48),
            cancelBtn.heightAnchor.constraint(equalToConstant: 24),
        ])
    }

    @objc private func cancelBtnClicked(_ sender: Any?) {
        view.window?.close()
    }

    @objc private func goSettingBtnClicked(_ sender: Any?) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.notifications") {
            NSWorkspace.shared.open(url)
        }
    }
}

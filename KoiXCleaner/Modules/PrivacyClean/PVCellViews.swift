// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

// Ports of BaseHoverTableCellView, PrivacyAppTableCellView, PrivacyCategoryTableCellView,
// PrivacyItemTableCellView, BrowserAppTableCellView and ResultTableRowView.
// Masonry constraints become NSLayoutConstraint anchors.

extension NSView {
    /// Adds `view` with Auto Layout enabled (Masonry's mas_makeConstraints did the same).
    fileprivate func pvAdd(_ view: NSView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(view)
    }
}

private func PVActivate(_ constraints: [NSLayoutConstraint]) {
    NSLayoutConstraint.activate(constraints)
}

private let PVSubitemColorName = "pv_outlineview_subitem_text_color"

/// Port of BaseHoverTableCellView: hover highlights the row; optional "grant access" button.
class PVBaseHoverTableCellView: NSTableCellView {
    weak var delegate: PVResultViewController?
    private var trackingArea: NSTrackingArea?
    private var noPrivacyBtn: NSButton?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if trackingArea == nil {
            trackingArea = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeAlways, .mouseEnteredAndExited], owner: self, userInfo: nil)
        }
        if let trackingArea, !trackingAreas.contains(trackingArea) { addTrackingArea(trackingArea) }
    }

    override func mouseEntered(with event: NSEvent) { updateRowViewSelectState(true) }
    override func mouseExited(with event: NSEvent) { updateRowViewSelectState(false) }

    private func updateRowViewSelectState(_ selected: Bool) {
        (superview as? NSTableRowView)?.isSelected = selected
    }

    // fix row 处于 select 状态时, textfield 字体变细的问题.
    override var backgroundStyle: NSView.BackgroundStyle {
        get { super.backgroundStyle }
        set { super.backgroundStyle = .normal }
    }

    func removeFullDiskAccessViews() {
        noPrivacyBtn?.removeFromSuperview()
        noPrivacyBtn = nil
    }

    // 关于 full disk access 权限设置.
    func addFullDiskAccessSettingBtn() {
        guard noPrivacyBtn == nil else { return }
        let button = KXViewHelper.createNormalTextButton(12, title: noFullDiskAccessAuthorityWording(), textColor: NSColor(hex: 0xFF9600))
        button.alignment = .left
        button.target = self
        button.action = #selector(clickNoFullDiskPrivacyBtn)
        pvAdd(button)
        noPrivacyBtn = button
        PVActivate([
            button.centerYAnchor.constraint(equalTo: centerYAnchor),
            button.rightAnchor.constraint(equalTo: rightAnchor, constant: -60),
            button.heightAnchor.constraint(equalTo: heightAnchor),
        ])
    }

    @objc private func clickNoFullDiskPrivacyBtn() {
        delegate?.openFullDiskAccessSettingGuidePage()
    }

    func noFullDiskAccessAuthorityWording() -> String {
        KXL("GETAllItemsAccessAuthority", "Privacy")
    }
}

@MainActor private func PVMakeCheckbox(mixed: Bool) -> NSButton {
    let checkButton = KXCheckboxButton()
    checkButton.imageScaling = .scaleProportionallyDown
    checkButton.title = ""
    checkButton.setButtonType(.switch)
    // YES: 三种状态 -1, 1, 0; -1 代表 mix 的状态, 显示的 - 而非 对号或者空白.
    checkButton.allowsMixedState = mixed
    return checkButton
}

/// Port of PrivacyAppTableCellView.
final class PVPrivacyAppTableCellView: PVBaseHoverTableCellView {
    let appImageView = KXViewHelper.createNormalImageView()
    let checkButton = PVMakeCheckbox(mixed: true)
    let appNameLabel = KXViewHelper.createNormalLabel(14, fontColor: KXAppThemeHelper.getTitleColor())
    let accountLabel = KXViewHelper.createNormalLabel(12, fontColor: KXAppThemeHelper.getTitleColor())
    let countLabel = KXViewHelper.createNormalLabel(12, fontColor: NSColor(hex: 0x94979B))
    /// 是否有完全磁盘访问权限
    var hasFullDiskAccessAuthority = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupSubViews()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func setupSubViews() {
        pvAdd(appImageView)
        pvAdd(checkButton)
        KXAppThemeHelper.setTitleColorForTextField(appNameLabel)
        pvAdd(appNameLabel)
        KXAppThemeHelper.setTitleColorForTextField(accountLabel)
        pvAdd(accountLabel)
        countLabel.font = NSFontHelper.getLightSystemFont(12)
        KXAppThemeHelper.setTextColorName(PVSubitemColorName, defaultColor: NSColor(hex: 0x94979B), for: countLabel)
        pvAdd(countLabel)

        PVActivate([
            checkButton.widthAnchor.constraint(equalToConstant: 14),
            checkButton.heightAnchor.constraint(equalToConstant: 14),
            checkButton.leftAnchor.constraint(equalTo: leftAnchor),
            checkButton.centerYAnchor.constraint(equalTo: centerYAnchor),

            appImageView.widthAnchor.constraint(equalToConstant: 32),
            appImageView.heightAnchor.constraint(equalToConstant: 32),
            appImageView.centerYAnchor.constraint(equalTo: centerYAnchor),
            appImageView.leftAnchor.constraint(equalTo: checkButton.rightAnchor, constant: 10),

            appNameLabel.leftAnchor.constraint(equalTo: appImageView.rightAnchor, constant: 14),
            appNameLabel.centerYAnchor.constraint(equalTo: centerYAnchor),

            accountLabel.leftAnchor.constraint(equalTo: appNameLabel.rightAnchor, constant: 6),
            accountLabel.centerYAnchor.constraint(equalTo: centerYAnchor),

            countLabel.leftAnchor.constraint(equalTo: accountLabel.rightAnchor, constant: 14),
            countLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    func updateView(by appData: PVPrivacyAppData) {
        checkButton.state = appData.state
        appImageView.image = PVPrivacyDataManager.browserIcon(byType: appData.appType)
        appNameLabel.stringValue = appData.appName
        // 对于多账户的问题, appName 视觉上进行区分.
        accountLabel.stringValue = appData.showAccount ?? ""

        let normal: [NSAttributedString.Key: Any] = [.foregroundColor: NSColor(hex: 0x94979B), .font: NSFontHelper.getLightSystemFont(12)]
        let colored: [NSAttributedString.Key: Any] = [.foregroundColor: NSColor(hex: 0xFFAA09), .font: NSFontHelper.getLightSystemFont(12)]
        let text: NSMutableAttributedString
        if appData.selectedSubItemNum <= 0 {
            text = NSMutableAttributedString(string: KXLF("PrivacyAppTableCellView_updateViewBy_NSString_1", "Privacy", appData.totalSubNum), attributes: normal)
        } else {
            let prefix = KXLF("PrivacyAppTableCellView_updateViewBy_NSString_2", "Privacy", appData.totalSubNum)
            let number = String(appData.selectedSubItemNum)
            let total = KXLF("PrivacyAppTableCellView_updateViewBy_NSString_3", "Privacy", prefix, number)
            text = NSMutableAttributedString(string: total, attributes: normal)
            text.addAttributes(colored, range: NSRange(location: (prefix as NSString).length, length: (number as NSString).length))
        }
        countLabel.attributedStringValue = text

        if appData.totalSubNum == 0 {
            countLabel.attributedStringValue = NSAttributedString(string: KXL("PrivacyAppTableCellView_updateViewBy_1553135349_4", "Privacy"), attributes: normal)
        }

        // safari 浏览器在没有完全磁盘访问权限时无法扫描数据, 需要引导用户给予权限.
        if appData.appType == .safari && !hasFullDiskAccessAuthority {
            addFullDiskAccessSettingBtn()
        } else {
            removeFullDiskAccessViews()
        }
    }
}

/// Port of PrivacyCategoryTableCellView.
final class PVPrivacyCategoryTableCellView: PVBaseHoverTableCellView {
    let checkButton = PVMakeCheckbox(mixed: true)
    let categoryImageView = NSImageView()
    let categoryLabel = KXViewHelper.createNormalLabel(14, fontColor: KXAppThemeHelper.getTitleColor())
    let descLabel = KXViewHelper.createNormalLabel(12, fontColor: NSColor(hex: 0x94979B))
    let selectedNumLabel = KXViewHelper.createNormalLabel(14, fontColor: KXAppThemeHelper.getTitleColor())
    /// 是否属于 safari 项, 用于权限判断.
    var belongSafari = false
    var hasFullDiskAccessAuthority = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupSubViews()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func setupSubViews() {
        pvAdd(checkButton)
        categoryImageView.imageScaling = .scaleProportionallyUpOrDown
        pvAdd(categoryImageView)
        pvAdd(categoryLabel)
        descLabel.font = NSFontHelper.getLightSystemFont(12)
        pvAdd(descLabel)
        pvAdd(selectedNumLabel)

        PVActivate([
            checkButton.widthAnchor.constraint(equalToConstant: 14),
            checkButton.heightAnchor.constraint(equalToConstant: 14),
            checkButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            checkButton.leftAnchor.constraint(equalTo: leftAnchor, constant: 32),

            categoryImageView.widthAnchor.constraint(equalToConstant: 32),
            categoryImageView.heightAnchor.constraint(equalToConstant: 32),
            categoryImageView.leftAnchor.constraint(equalTo: checkButton.rightAnchor, constant: 10),
            categoryImageView.centerYAnchor.constraint(equalTo: centerYAnchor),

            categoryLabel.leftAnchor.constraint(equalTo: categoryImageView.rightAnchor, constant: 14),
            categoryLabel.topAnchor.constraint(equalTo: topAnchor, constant: 10),

            descLabel.leftAnchor.constraint(equalTo: categoryLabel.leftAnchor),
            descLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),

            selectedNumLabel.centerYAnchor.constraint(equalTo: categoryLabel.centerYAnchor),
            selectedNumLabel.rightAnchor.constraint(equalTo: rightAnchor, constant: -66),
        ])
    }

    func updateView(byItem categoryData: PVPrivacyCategoryData) {
        checkButton.state = categoryData.state
        descLabel.stringValue = categoryData.tips
        categoryLabel.stringValue = categoryData.categoryName

        let titleColor = NSColor(named: "title_color") ?? NSColor(hex: 0x94979B)
        let normal: [NSAttributedString.Key: Any] = [.foregroundColor: titleColor, .font: NSFontHelper.getLightSystemFont(12)]
        let colored: [NSAttributedString.Key: Any] = [.foregroundColor: NSColor(hex: 0xFFAA09), .font: NSFontHelper.getLightSystemFont(12)]
        let text: NSMutableAttributedString
        if categoryData.selectedSubItemNum <= 0 {
            text = NSMutableAttributedString(string: KXLF("PrivacyCategoryTableCellView_updateViewByItem_NSString_1", "Privacy", categoryData.totalSubNum), attributes: normal)
        } else {
            let prefix = KXL("PrivacyCategoryTableCellView_updateViewByItem_NSString_2", "Privacy")
            let number = String(categoryData.selectedSubItemNum)
            let total = KXLF("PrivacyCategoryTableCellView_updateViewByItem_NSString_3", "Privacy", prefix, number)
            text = NSMutableAttributedString(string: total, attributes: normal)
            text.addAttributes(colored, range: NSRange(location: (prefix as NSString).length, length: (number as NSString).length))
        }
        selectedNumLabel.attributedStringValue = text
        KXAppThemeHelper.setTitleColorForTextField(selectedNumLabel)
        categoryImageView.image = categoryData.categoryType.image

        // safari cookie 不需要 fullDiskAccess 权限就可以获取
        if belongSafari && categoryData.categoryType != .cookie && !hasFullDiskAccessAuthority {
            addFullDiskAccessSettingBtn()
            selectedNumLabel.isHidden = true
        } else {
            removeFullDiskAccessViews()
            selectedNumLabel.isHidden = false
        }
    }

    override func noFullDiskAccessAuthorityWording() -> String {
        KXL("GETAccessAuthority", "Privacy")
    }
}

/// Port of PrivacyItemTableCellView.
final class PVPrivacyItemTableCellView: PVBaseHoverTableCellView {
    let checkButton = PVMakeCheckbox(mixed: false)
    let itemLabel = KXViewHelper.createNormalLabel(12, fontColor: NSColor(hex: 0x94979B))
    let itemNumLabel = KXViewHelper.createNormalLabel(14, fontColor: NSColor(hex: 0x94979B))

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupSubViews()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func setupSubViews() {
        pvAdd(checkButton)
        KXAppThemeHelper.setTextColorName(PVSubitemColorName, defaultColor: NSColor(hex: 0x94979B), for: itemLabel)
        itemLabel.font = NSFontHelper.getLightSystemFont(12)
        itemLabel.lineBreakMode = .byTruncatingTail
        itemLabel.maximumNumberOfLines = 1
        pvAdd(itemLabel)
        itemNumLabel.font = NSFontHelper.getLightSystemFont(12)
        KXAppThemeHelper.setTextColorName(PVSubitemColorName, defaultColor: NSColor(hex: 0x94979B), for: itemNumLabel)
        pvAdd(itemNumLabel)

        PVActivate([
            checkButton.widthAnchor.constraint(equalToConstant: 14),
            checkButton.heightAnchor.constraint(equalToConstant: 14),
            checkButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            checkButton.leftAnchor.constraint(equalTo: leftAnchor, constant: 56),

            itemLabel.leftAnchor.constraint(equalTo: checkButton.rightAnchor, constant: 10),
            itemLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            itemLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 400),

            itemNumLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            itemNumLabel.rightAnchor.constraint(equalTo: rightAnchor, constant: -66),
        ])
    }

    func updateView(by itemData: PVPrivacyItemData) {
        checkButton.state = itemData.state
        itemLabel.stringValue = itemData.itemName ?? ""
        itemNumLabel.stringValue = KXLF("PrivacyItemTableCellView_updateViewBy_NSString_1", "Privacy", itemData.totalSubNum)
    }
}

/// Port of BrowserAppTableCellView (rows of the "quit running browsers" sheet).
final class PVBrowserAppTableCellView: PVBaseHoverTableCellView {
    let appImageView = NSImageView()
    let appNameLabel = KXViewHelper.createNormalLabel(16, fontColor: NSColor(hex: 0x7E7E7E))
    weak var controller: PVRunningAppPopViewController?
    private var app: PVBrowserApp?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        appImageView.imageScaling = .scaleProportionallyUpOrDown
        pvAdd(appImageView)
        KXAppThemeHelper.setTextColorName("second_text_color", defaultColor: NSColor(hex: 0x7E7E7E), for: appNameLabel)
        pvAdd(appNameLabel)
        PVActivate([
            appImageView.widthAnchor.constraint(equalToConstant: 30),
            appImageView.heightAnchor.constraint(equalToConstant: 30),
            appImageView.centerYAnchor.constraint(equalTo: centerYAnchor),
            appImageView.leftAnchor.constraint(equalTo: leftAnchor),
            appNameLabel.centerYAnchor.constraint(equalTo: appImageView.centerYAnchor),
            appNameLabel.leftAnchor.constraint(equalTo: appImageView.rightAnchor, constant: 10),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func updateViews(by browserApp: PVBrowserApp) {
        app = browserApp
        appImageView.image = PVPrivacyDataManager.browserIcon(byType: browserApp.appType)
        appNameLabel.stringValue = browserApp.appName
    }
}

/// Port of ResultTableRowView: custom background / selection and the triangle disclosure
/// button pinned to the right edge.
final class PVResultTableRowView: NSTableRowView {
    private let selectedColor = KXAppThemeHelper.getTableViewRowSelectedColor()

    override func addSubview(_ view: NSView) {
        super.addSubview(view)
        guard let button = view as? NSButton else { return }
        button.image = NSImage(named: "triangleButton")
        button.alternateImage = NSImage(named: "triangleButtonSelected")
        button.translatesAutoresizingMaskIntoConstraints = false
        PVActivate([
            button.rightAnchor.constraint(equalTo: rightAnchor, constant: -40),
            button.centerYAnchor.constraint(equalTo: centerYAnchor),
            button.heightAnchor.constraint(equalToConstant: 64),
            button.widthAnchor.constraint(equalToConstant: 13),
        ])
    }

    /// outlineView reloadItem 会重新添加 cellView, 这时需要将 expand button 置于最前面, 否则会被遮挡无法响应事件.
    func moveExpandButtonToFront() {
        sortSubviews({ first, _, _ in first is NSButton ? .orderedDescending : .orderedAscending }, context: nil)
    }

    override func drawBackground(in dirtyRect: NSRect) {
        KXAppThemeHelper.getMainBgColor().set()
        NSBezierPath(rect: bounds).fill()
    }

    override func drawSelection(in dirtyRect: NSRect) {
        selectedColor.set()
        NSBezierPath(rect: bounds).fill()
    }
}

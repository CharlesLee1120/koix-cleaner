// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of Owl2WlAppItem: allow-list row model with its expanded state.
final class OWLWlAppItem: OWLAppItem, @unchecked Sendable {
    var isExpand = false
}

/// Port of Owl2SelectAppItem: app-list row model with its checkbox state.
final class OWLSelectAppItem: OWLAppItem, @unchecked Sendable {
    var isSelected = false
}

/// Port of `-[NSDictionary owl_toWlAppItemsFromContainExpandWlList:]`.
private func owlWlAppItems(_ dic: [String: OWLAppItem], keepingExpandFrom list: [OWLWlAppItem]) -> [OWLWlAppItem] {
    var expanded: Set<String> = []
    for item in list where item.isExpand { if let id = item.identifier { expanded.insert(id) } }
    return dic.map { bundleID, app in
        let item = OWLWlAppItem(copying: app)
        item.isExpand = expanded.contains(bundleID)
        return item
    }
}

/// Port of KXHoverStackView: a stack view reporting hover changes.
final class OWLHoverStackView: NSStackView {
    var hoverDidChange: ((OWLHoverStackView) -> Void)?
    private(set) var isHovered = false
    private var trackingArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeAlways, .mouseEnteredAndExited], owner: self)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        hoverDidChange?(self)
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        hoverDidChange?(self)
    }
}

/// Port of OwlListPlaceHolderView: empty-list image and caption.
final class OWLListPlaceHolderView: NSView {
    init(title: String) {
        super.init(frame: .zero)
        wantsLayer = true
        let imageView = NSImageView()
        imageView.image = NSImage(named: "koix_cleaner_privacy_blank_placeholder")
        imageView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(imageView)
        let titleField = OWLUI.label(title, font: NSFontHelper.getLightSystemFont(12), color: NSColor(hex: 0x989A9E), alignment: .center)
        addSubview(titleField)
        NSLayoutConstraint.activate([
            imageView.centerXAnchor.constraint(equalTo: centerXAnchor),
            imageView.widthAnchor.constraint(equalToConstant: 180),
            imageView.heightAnchor.constraint(equalToConstant: 180),
            imageView.centerYAnchor.constraint(equalTo: centerYAnchor, constant: -20),
            titleField.centerXAnchor.constraint(equalTo: centerXAnchor),
            titleField.topAnchor.constraint(equalTo: imageView.bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}

/// Port of OwlWLTableRowView: grey band behind the expanded part of a row.
final class OWLWLTableRowView: OWLTableRowView {
    private let expandBgView = NSView(frame: .zero)

    var isExpand = false {
        didSet { expandBgView.isHidden = !isExpand }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        expandBgView.wantsLayer = true
        expandBgView.isHidden = true
        updateColor()
        addSubview(expandBgView)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layout() {
        super.layout()
        // Non-flipped: the expanded part is the lower band, under the 54pt fold part.
        expandBgView.frame = NSRect(x: 0, y: isFlipped ? OWLUI.wlCellFoldHeight : 0,
                                    width: frame.width, height: OWLUI.wlCellExpandHeight)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColor()
    }

    private func updateColor() {
        let dark = KXAppThemeHelper.isDarkMode()
        expandBgView.layer?.backgroundColor = NSColor(hex: dark ? 0x9A9A9A : 0xF3F3F3, alpha: dark ? 0.2 : 1).cgColor
    }
}

/// Port of OwlWhitelistCell (folded row) — also the base of the expanded row.
class OWLWhitelistCell: NSTableCellView {
    let appIcon = NSImageView()
    let tfAppName = OWLUI.label("", font: NSFontHelper.getRegularSystemFont(12), color: KXAppThemeHelper.getTitleColor())
    let tfKind = OWLUI.label("", font: NSFontHelper.getLightSystemFont(12), color: KXAppThemeHelper.getTitleColor())
    let tfGrantedPermission = OWLUI.label("", font: NSFontHelper.getLightSystemFont(12), color: KXAppThemeHelper.getTitleColor())
    let tfItem = OWLUI.label("", font: NSFontHelper.getLightSystemFont(12), color: KXAppThemeHelper.getTitleColor())
    private(set) lazy var grantedPermissionStackView: OWLHoverStackView = makeGrantedStack()
    private lazy var bubbleView = KXBubbleView.bubbleWithStyle(.text, arrowDirection: .topLeft)
    let foldOrExpandButton = KXTitleButton(frame: .zero)
    let removeBtn = KXTitleButton(frame: NSRect(x: 0, y: 0, width: 36, height: 20))

    var foldOrExpandAction: (() -> Void)?
    var removeAction: (() -> Void)?

    /// The view holding the folded-row controls (self for the folded cell).
    var foldHost: NSView { self }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configureControls()
        setupSubviews()
        setupSubviewsLayout()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func configureControls() {
        appIcon.translatesAutoresizingMaskIntoConstraints = false
        tfAppName.lineBreakMode = .byTruncatingTail
        tfGrantedPermission.lineBreakMode = .byTruncatingTail
        tfGrantedPermission.maximumNumberOfLines = 1
        tfItem.maximumNumberOfLines = 1

        let linkAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: .light),
            .foregroundColor: NSColor(hex: 0x1A83F7),
        ]
        foldOrExpandButton.bezelStyle = .push
        foldOrExpandButton.isBordered = false
        foldOrExpandButton.attributedTitle = NSAttributedString(string: OWLL("允许权限管理"), attributes: linkAttributes)
        foldOrExpandButton.target = self
        foldOrExpandButton.action = #selector(clickFoldOrExpandButton(_:))
        foldOrExpandButton.image = imageFoldOrExpandButton()
        foldOrExpandButton.imagePosition = .imageRight
        foldOrExpandButton.imageScaling = .scaleNone
        foldOrExpandButton.translatesAutoresizingMaskIntoConstraints = false

        removeBtn.bezelStyle = .push
        removeBtn.isBordered = false
        removeBtn.attributedTitle = NSAttributedString(string: OWLL("移除"), attributes: linkAttributes)
        removeBtn.target = self
        removeBtn.action = #selector(clickRemoveOwlItem(_:))
        removeBtn.translatesAutoresizingMaskIntoConstraints = false
    }

    private func makeGrantedStack() -> OWLHoverStackView {
        let stack = OWLHoverStackView(views: [tfGrantedPermission, tfItem])
        stack.alignment = .leading
        stack.spacing = 0
        stack.orientation = .horizontal
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.hoverDidChange = { [weak self] view in
            guard let self, let content = self.window?.contentView else { return }
            if view.isHovered {
                var point = self.grantedPermissionStackView.convert(NSPoint(x: 0, y: -4), to: nil)
                point = NSPoint(x: point.x, y: content.frame.height - point.y)
                self.bubbleView.showInView(content, atPosition: point)
            } else {
                self.bubbleView.removeFromSuperview()
            }
        }
        return stack
    }

    func setupSubviews() {
        for view in [appIcon, tfAppName, tfKind, grantedPermissionStackView, foldOrExpandButton, removeBtn] as [NSView] {
            foldHost.addSubview(view)
        }
    }

    func setupSubviewsLayout() {
        let host = foldHost
        let margin = OWLUI.leftRightMarginForTableCell
        tfItem.setContentCompressionResistancePriority(.required, for: .horizontal)
        let removeRight = removeBtn.trailingAnchor.constraint(equalTo: host.trailingAnchor, constant: -(30 - margin))
        removeRight.priority = .defaultLow
        NSLayoutConstraint.activate([
            appIcon.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: OWLUI.elementLeft - margin),
            appIcon.centerYAnchor.constraint(equalTo: host.centerYAnchor),
            appIcon.widthAnchor.constraint(equalToConstant: 20),
            appIcon.heightAnchor.constraint(equalToConstant: 20),

            tfAppName.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: 52 - margin),
            tfAppName.centerYAnchor.constraint(equalTo: host.centerYAnchor),
            tfAppName.widthAnchor.constraint(lessThanOrEqualToConstant: 116 - OWLUI.horizontalTextSpacing),

            tfKind.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: 168 - margin),
            tfKind.centerYAnchor.constraint(equalTo: host.centerYAnchor),

            grantedPermissionStackView.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: 278 - margin),
            grantedPermissionStackView.centerYAnchor.constraint(equalTo: host.centerYAnchor),
            grantedPermissionStackView.widthAnchor.constraint(lessThanOrEqualToConstant: 250 - OWLUI.horizontalTextSpacing),

            foldOrExpandButton.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: 526 - margin),
            foldOrExpandButton.centerYAnchor.constraint(equalTo: host.centerYAnchor),

            removeRight,
            removeBtn.leadingAnchor.constraint(greaterThanOrEqualTo: foldOrExpandButton.trailingAnchor, constant: 4),
            removeBtn.centerYAnchor.constraint(equalTo: host.centerYAnchor),
        ])
    }

    func updateAppItem(_ appItem: OWLAppItem) {
        let fm = FileManager.default
        if let iconPath = appItem.iconPath, !iconPath.isEmpty, fm.fileExists(atPath: iconPath) {
            if let image = NSImage(contentsOfFile: iconPath) {
                image.size = NSSize(width: 20, height: 20)
                appIcon.image = image
            }
        } else if let appPath = appItem.appPath {
            appIcon.image = NSWorkspace.shared.icon(forFile: appPath)
        } else if appItem.iconPath == "console" {
            appIcon.image = NSImage(named: "defaultTeminate")
        } else {
            appIcon.image = OWLUI.defaultAppIcon
        }
        if #available(macOS 15.0, *), let image = OWLAppImage(appItem, identifier: OWLKey.appleIBookIdentifier) {
            appIcon.image = image
        }
        tfAppName.stringValue = appItem.name ?? ""
        tfKind.stringValue = appItem.sysApp ? OWLL("系统应用") : OWLL("第三方应用")
        updateGrantedPermissionText(appItem)
    }

    private func updateGrantedPermissionText(_ appItem: OWLAppItem) {
        var parts: [String] = []
        let separator = KXLanguage.isChinese ? "、" : "/"
        let granted: [(Bool, String)] = [
            (appItem.isWatchCamera, "摄像头"),
            (appItem.isWatchAudio, "麦克风"),
            (appItem.isWatchSpeaker, "录制音频"),
            (appItem.isWatchScreen, "截屏&录屏"),
            (appItem.isWatchAutomatic, "自动操作"),
        ]
        var count = 0
        for (on, key) in granted where on {
            if !parts.isEmpty { parts.append(separator) }
            parts.append(OWLL(key))
            count += 1
        }
        let text = parts.joined()
        tfGrantedPermission.stringValue = text
        bubbleView.setBubbleTitle(text)
        tfItem.stringValue = "(\(count)\(OWLL("项")))"
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        get { .normal }
        set { super.backgroundStyle = .normal }
    }

    func imageFoldOrExpandButton() -> NSImage? { nil }

    @objc private func clickRemoveOwlItem(_ sender: Any?) { removeAction?() }

    @objc private func clickFoldOrExpandButton(_ sender: Any?) { foldOrExpandAction?() }
}

/// Port of OwlWhitelistFoldCell.
final class OWLWhitelistFoldCell: OWLWhitelistCell {
    override func imageFoldOrExpandButton() -> NSImage? { NSImage(named: "owl_fold_arrow") }
}

/// Port of OwlWhitelistExpandCell: the folded row plus the per-permission checkboxes.
final class OWLWhitelistExpandCell: OWLWhitelistCell {
    private static let checkBoxAndLabelSpacing: CGFloat = 4
    private static let betweenBoxesSpacing: CGFloat = 20
    private static let checkBoxHW: CGFloat = 14

    private let foldContainer = NSView(frame: .zero)
    private let expandContainer = NSView(frame: .zero)
    private let tfPermissionType = OWLUI.label(OWLL("权限类型："), font: NSFontHelper.getLightSystemFont(12), color: KXAppThemeHelper.getTitleColor())
    private lazy var cameraCheck = makeCheck(#selector(checkCamera(_:)), mixed: false)
    private lazy var audioCheck = makeCheck(#selector(checkAudio(_:)), mixed: true)
    private lazy var speakerCheck = makeCheck(#selector(checkSpeaker(_:)), mixed: true)
    private lazy var screenCheck = makeCheck(#selector(checkScreen(_:)), mixed: true)
    private lazy var automaticCheck = makeCheck(#selector(checkAutomatic(_:)), mixed: true)
    private let checkLabelCamera = OWLUI.label(OWLL("摄像头"), font: NSFontHelper.getLightSystemFont(12), color: KXAppThemeHelper.getTitleColor())
    private let checkLabelAudio = OWLUI.label(OWLL("麦克风"), font: NSFontHelper.getLightSystemFont(12), color: KXAppThemeHelper.getTitleColor())
    private let checkLabelSpeaker = OWLUI.label(OWLL("录制音频"), font: NSFontHelper.getLightSystemFont(12), color: KXAppThemeHelper.getTitleColor())
    private let checkLabelScreen = OWLUI.label(OWLL("截屏&录屏"), font: NSFontHelper.getLightSystemFont(12), color: KXAppThemeHelper.getTitleColor())
    private let checkLabelAutomatic = OWLUI.label(OWLL("自动操作"), font: NSFontHelper.getLightSystemFont(12), color: KXAppThemeHelper.getTitleColor())

    var cameraCheckAction: ((KXCheckboxButton) -> Void)?
    var audioCheckAction: ((KXCheckboxButton) -> Void)?
    var speakerCheckAction: ((KXCheckboxButton) -> Void)?
    var screenCheckAction: ((KXCheckboxButton) -> Void)?
    var automaticCheckAction: ((KXCheckboxButton) -> Void)?

    override var foldHost: NSView { foldContainer }

    private func makeCheck(_ action: Selector, mixed: Bool) -> KXCheckboxButton {
        let check = KXCheckboxButton(frame: .zero)
        check.imageScaling = .scaleProportionallyDown
        check.title = ""
        check.setButtonType(.switch)
        check.allowsMixedState = mixed
        check.target = self
        check.action = action
        check.translatesAutoresizingMaskIntoConstraints = false
        return check
    }

    override func setupSubviews() {
        foldContainer.translatesAutoresizingMaskIntoConstraints = false
        expandContainer.translatesAutoresizingMaskIntoConstraints = false
        addSubview(foldContainer)
        addSubview(expandContainer)
        super.setupSubviews()
        expandContainer.addSubview(tfPermissionType)
        for (check, label) in pairs {
            expandContainer.addSubview(check)
            expandContainer.addSubview(label)
        }
    }

    private var pairs: [(KXCheckboxButton, NSTextField)] {
        [(cameraCheck, checkLabelCamera), (audioCheck, checkLabelAudio), (speakerCheck, checkLabelSpeaker),
         (screenCheck, checkLabelScreen), (automaticCheck, checkLabelAutomatic)]
    }

    override func setupSubviewsLayout() {
        var constraints: [NSLayoutConstraint] = [
            foldContainer.leadingAnchor.constraint(equalTo: leadingAnchor),
            foldContainer.topAnchor.constraint(equalTo: topAnchor),
            foldContainer.trailingAnchor.constraint(equalTo: trailingAnchor),
            foldContainer.heightAnchor.constraint(equalToConstant: OWLUI.wlCellFoldHeight),
            expandContainer.leadingAnchor.constraint(equalTo: leadingAnchor),
            expandContainer.bottomAnchor.constraint(equalTo: bottomAnchor),
            expandContainer.trailingAnchor.constraint(equalTo: trailingAnchor),
            expandContainer.heightAnchor.constraint(equalToConstant: OWLUI.wlCellExpandHeight),
            tfPermissionType.leadingAnchor.constraint(equalTo: expandContainer.leadingAnchor,
                                                      constant: OWLUI.elementLeft - OWLUI.leftRightMarginForTableCell),
            tfPermissionType.centerYAnchor.constraint(equalTo: expandContainer.centerYAnchor),
        ]
        var previous: NSView = tfPermissionType
        for (check, label) in pairs {
            constraints += [
                check.leadingAnchor.constraint(equalTo: previous.trailingAnchor, constant: Self.betweenBoxesSpacing),
                check.centerYAnchor.constraint(equalTo: expandContainer.centerYAnchor),
                check.widthAnchor.constraint(equalToConstant: Self.checkBoxHW),
                check.heightAnchor.constraint(equalToConstant: Self.checkBoxHW),
                label.leadingAnchor.constraint(equalTo: check.trailingAnchor, constant: Self.checkBoxAndLabelSpacing),
                label.centerYAnchor.constraint(equalTo: expandContainer.centerYAnchor),
            ]
            previous = label
        }
        NSLayoutConstraint.activate(constraints)
        super.setupSubviewsLayout()
    }

    override func updateAppItem(_ appItem: OWLAppItem) {
        super.updateAppItem(appItem)
        cameraCheck.state = appItem.isWatchCamera ? .on : .off
        audioCheck.state = appItem.isWatchAudio ? .on : .off
        speakerCheck.state = appItem.isWatchSpeaker ? .on : .off
        screenCheck.state = appItem.isWatchScreen ? .on : .off
        automaticCheck.state = appItem.isWatchAutomatic ? .on : .off
        pairs.forEach { updateCheckLabel($0.1, state: $0.0.state != .off) }
    }

    override func imageFoldOrExpandButton() -> NSImage? { NSImage(named: "owl_expand_arrow") }

    private func wantRemove() -> Bool {
        guard let removeAction else { return false }
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = OWLL("都取消信任会把app移出白名单。需要移除吗？")
        alert.informativeText = ""
        alert.addButton(withTitle: OWLL("移除"))
        alert.addButton(withTitle: OWLL("保留"))
        if alert.runModal() == .alertFirstButtonReturn {
            removeAction()
            return true
        }
        return false
    }

    /// All boxes cleared: ask whether to remove the app; returns true if all were cleared.
    private func allCheckBoxesClosed(wantRemove handler: (Bool) -> Void) -> Bool {
        if pairs.contains(where: { $0.0.state != .off }) { return false }
        handler(wantRemove())
        return true
    }

    private func handleCheck(_ check: KXCheckboxButton, label: NSTextField, action: ((KXCheckboxButton) -> Void)?) {
        if let action {
            let allClosed = allCheckBoxesClosed { remove in
                if !remove { check.state = check.state == .off ? .on : .off }
            }
            if !allClosed { action(check) }
        }
        updateCheckLabel(label, state: check.state != .off)
    }

    @objc private func checkCamera(_ sender: Any?) { handleCheck(cameraCheck, label: checkLabelCamera, action: cameraCheckAction) }
    @objc private func checkAudio(_ sender: Any?) { handleCheck(audioCheck, label: checkLabelAudio, action: audioCheckAction) }
    @objc private func checkSpeaker(_ sender: Any?) { handleCheck(speakerCheck, label: checkLabelSpeaker, action: speakerCheckAction) }
    @objc private func checkScreen(_ sender: Any?) { handleCheck(screenCheck, label: checkLabelScreen, action: screenCheckAction) }
    @objc private func checkAutomatic(_ sender: Any?) { handleCheck(automaticCheck, label: checkLabelAutomatic, action: automaticCheckAction) }

    private func updateCheckLabel(_ label: NSTextField, state: Bool) {
        label.textColor = state ? KXAppThemeHelper.getTitleColor() : NSColor(hex: 0x94979B)
    }
}

/// Port of OwlWhiteListViewController: the allow list (706 x 372).
final class OWLWhiteListViewController: KXBaseViewController, NSTableViewDelegate, NSTableViewDataSource {
    // Also read by the nonisolated deinit.
    nonisolated(unsafe) var selectWindowController: OWLChildWindowController?

    private let frame: NSRect
    private lazy var titleContainer = NSView(frame: NSRect(x: 0, y: frame.height - OWLUI.titleViewHeight,
                                                           width: frame.width, height: OWLUI.titleViewHeight))
    private lazy var topContainer = NSView(frame: NSRect(x: OWLUI.leftRightMarginForTableCell,
                                                         y: frame.height - OWLUI.topViewHeight - 8 - OWLUI.titleViewHeight,
                                                         width: frame.width - OWLUI.leftRightMarginForTableCell * 2,
                                                         height: OWLUI.topViewHeight))
    private lazy var centerContainer = NSView(frame: NSRect(x: 0, y: OWLUI.bottomViewHeight, width: frame.width,
                                                            height: frame.height - OWLUI.bottomViewHeight - OWLUI.topViewHeight - 8 - OWLUI.titleViewHeight))
    private lazy var bottomContainer = NSView(frame: NSRect(x: 0, y: 0, width: frame.width, height: OWLUI.bottomViewHeight))
    private let bLineview = NSView()
    private let listPlaceHolderView = OWLListPlaceHolderView(title: OWLL("暂无白名单应用"))
    private let scroller = MMScroller()
    private lazy var scrollView = NSScrollView(frame: centerContainer.bounds)
    private let tableView = NSTableView()
    private var wlList: [OWLWlAppItem] = []

    init(frame: NSRect) {
        self.frame = frame
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    deinit {
        NotificationCenter.default.removeObserver(self)
        let controller = selectWindowController
        if Thread.isMainThread {
            MainActor.assumeIsolated { controller?.close() }
        } else {
            DispatchQueue.main.async { controller?.close() }
        }
    }

    override func loadView() {
        let contentView = NSView(frame: frame)
        contentView.wantsLayer = true
        contentView.layer?.backgroundColor = NSColor.white.cgColor
        view = contentView
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupSubviews()
        reloadData()
        NotificationCenter.default.addObserver(self, selector: #selector(whiteListChange(_:)), name: .owlWhiteListChange, object: nil)
    }

    override func viewWillLayout() {
        super.viewWillLayout()
        KXAppThemeHelper.setLayerBackgroundWithMainBgColorFor(view)
        KXAppThemeHelper.setDivideLineColorFor(bLineview)
        KXAppThemeHelper.setLayerBackgroundWithMainBgColorFor(scroller)
    }

    private func setupSubviews() {
        titleContainer.autoresizingMask = [.width, .minYMargin]
        topContainer.autoresizingMask = [.width, .minYMargin]
        centerContainer.autoresizingMask = [.width, .height]
        bottomContainer.autoresizingMask = [.width, .maxYMargin]
        [titleContainer, topContainer, centerContainer, bottomContainer].forEach(view.addSubview)

        let tfTitle = OWLUI.label(OWLL("白名单"), font: NSFontHelper.getMediumSystemFont(16),
                                  color: KXAppThemeHelper.getTitleColor(), alignment: .center)
        titleContainer.addSubview(tfTitle)

        let headerFont = NSFontHelper.getMediumSystemFont(12)
        let headerColor = KXAppThemeHelper.getSecondTextColor()
        let margin = OWLUI.leftRightMarginForTableCell
        let labelSpecApp = OWLUI.label(OWLL("软件进程"), font: headerFont, color: headerColor)
        let labelSpecType = OWLUI.label(OWLL("应用类型"), font: headerFont, color: headerColor)
        let labelSpecOp = OWLUI.label(OWLL("已允许权限类型"), font: headerFont, color: headerColor)
        let labelSpecOperation = OWLUI.label(OWLL("操作"), font: headerFont, color: headerColor)
        [labelSpecApp, labelSpecType, labelSpecOp, labelSpecOperation].forEach(topContainer.addSubview)

        bLineview.wantsLayer = true
        bLineview.layer?.backgroundColor = NSColor(white: 0.96, alpha: 1).cgColor
        bLineview.translatesAutoresizingMaskIntoConstraints = false
        topContainer.addSubview(bLineview)

        listPlaceHolderView.translatesAutoresizingMaskIntoConstraints = false
        centerContainer.addSubview(listPlaceHolderView)

        tableView.frame = scrollView.frame
        tableView.delegate = self
        tableView.dataSource = self
        tableView.autoresizesSubviews = true
        tableView.intercellSpacing = .zero
        tableView.backgroundColor = KXAppThemeHelper.getMainBgColor()
        tableView.headerView = nil
        tableView.style = .fullWidth
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(""))
        column.width = frame.width
        tableView.addTableColumn(column)

        scroller.wantsLayer = true
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.autoresizesSubviews = true
        scrollView.autoresizingMask = [.width, .height]
        scrollView.backgroundColor = KXAppThemeHelper.getMainBgColor()
        scrollView.verticalScroller = scroller
        scrollView.documentView = tableView
        centerContainer.addSubview(scrollView)

        let addBtn = KXViewHelper.createSmallGreenButton(12, title: OWLL("添加应用"))
        addBtn.wantsLayer = true
        addBtn.layer?.cornerRadius = 2
        addBtn.target = self
        addBtn.action = #selector(clickBtn(_:))
        addBtn.translatesAutoresizingMaskIntoConstraints = false
        bottomContainer.addSubview(addBtn)

        let english = !KXLanguage.isChinese
        NSLayoutConstraint.activate([
            tfTitle.centerXAnchor.constraint(equalTo: titleContainer.centerXAnchor),
            tfTitle.centerYAnchor.constraint(equalTo: titleContainer.centerYAnchor),

            labelSpecApp.leadingAnchor.constraint(equalTo: topContainer.leadingAnchor, constant: OWLUI.elementLeft - margin),
            labelSpecApp.centerYAnchor.constraint(equalTo: topContainer.centerYAnchor),
            labelSpecApp.widthAnchor.constraint(lessThanOrEqualToConstant: 142 - OWLUI.horizontalTextSpacing),
            labelSpecType.leadingAnchor.constraint(equalTo: topContainer.leadingAnchor, constant: 166 - margin),
            labelSpecType.centerYAnchor.constraint(equalTo: topContainer.centerYAnchor),
            labelSpecOp.leadingAnchor.constraint(equalTo: topContainer.leadingAnchor, constant: 278 - margin),
            labelSpecOp.centerYAnchor.constraint(equalTo: topContainer.centerYAnchor),
            labelSpecOp.widthAnchor.constraint(lessThanOrEqualToConstant: 250 - OWLUI.horizontalTextSpacing),
            labelSpecOperation.leadingAnchor.constraint(equalTo: topContainer.leadingAnchor, constant: 528 - margin),
            labelSpecOperation.centerYAnchor.constraint(equalTo: topContainer.centerYAnchor),

            bLineview.leadingAnchor.constraint(equalTo: topContainer.leadingAnchor, constant: -margin),
            bLineview.trailingAnchor.constraint(equalTo: topContainer.trailingAnchor, constant: margin),
            bLineview.heightAnchor.constraint(equalToConstant: 1),
            bLineview.bottomAnchor.constraint(equalTo: topContainer.bottomAnchor),

            listPlaceHolderView.leadingAnchor.constraint(equalTo: centerContainer.leadingAnchor),
            listPlaceHolderView.trailingAnchor.constraint(equalTo: centerContainer.trailingAnchor),
            listPlaceHolderView.topAnchor.constraint(equalTo: centerContainer.topAnchor),
            listPlaceHolderView.bottomAnchor.constraint(equalTo: centerContainer.bottomAnchor),

            addBtn.trailingAnchor.constraint(equalTo: bottomContainer.trailingAnchor, constant: -OWLUI.elementLeft),
            addBtn.centerYAnchor.constraint(equalTo: bottomContainer.centerYAnchor),
            addBtn.widthAnchor.constraint(equalToConstant: english ? 104 : 72),
            addBtn.heightAnchor.constraint(equalToConstant: 24),
        ])
    }

    @objc private func whiteListChange(_ notification: Notification) {
        reloadData()
    }

    func reloadData() {
        let list = owlWlAppItems(OWLManager.shared.wlDic, keepingExpandFrom: wlList)
        wlList = list.sorted { ($0.name ?? "").compare($1.name ?? "") == .orderedAscending }
        reloadWhiteList()
    }

    func reloadWhiteList() {
        scrollView.isHidden = wlList.isEmpty
        listPlaceHolderView.isHidden = !wlList.isEmpty
        tableView.reloadData()
    }

    @objc private func clickBtn(_ sender: Any?) {
        if let selectWindowController, let select = selectWindowController.window?.contentViewController as? OWLSelectViewController {
            select.reloadData()
            selectWindowController.showWindow(nil)
            return
        }
        let size = view.frame.size
        let vc = OWLSelectViewController(frame: NSRect(origin: .zero, size: size))
        vc.onDismiss = { [weak self] in self?.selectWindowController = nil }
        let controller = OWLChildWindowController(viewController: vc)
        controller.onClose = { [weak self] in self?.selectWindowController = nil }
        selectWindowController = controller
        controller.present(over: view.window, size: size)
    }

    // MARK: NSTableViewDataSource / Delegate

    func numberOfRows(in tableView: NSTableView) -> Int { wlList.count }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        wlList[row].isExpand ? OWLUI.wlCellExpandHeight + OWLUI.wlCellFoldHeight : OWLUI.wlCellFoldHeight
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let identifier = NSUserInterfaceItemIdentifier("OwlTableRowView")
        let rowView = tableView.makeView(withIdentifier: identifier, owner: self) as? OWLWLTableRowView ?? {
            let view = OWLWLTableRowView(frame: .zero)
            view.identifier = identifier
            return view
        }()
        rowView.isExpand = wlList[row].isExpand
        return rowView
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let appItem = wlList[row]
        let cell: OWLWhitelistCell
        if appItem.isExpand {
            let identifier = NSUserInterfaceItemIdentifier("OwlWhitelistExpandCell")
            let expandCell = tableView.makeView(withIdentifier: identifier, owner: self) as? OWLWhitelistExpandCell ?? {
                let cell = OWLWhitelistExpandCell(frame: .zero)
                cell.identifier = identifier
                return cell
            }()
            let update: (Bool, OWLLogHardware) -> Void = { enable, hardware in
                appItem.setWatchValue(enable, forHardware: hardware)
                OWLManager.shared.addWhite(appItem: appItem)
            }
            expandCell.cameraCheckAction = { update($0.state != .off, .video) }
            expandCell.audioCheckAction = { update($0.state != .off, .audio) }
            expandCell.speakerCheckAction = { update($0.state != .off, .systemAudio) }
            expandCell.screenCheckAction = { button in
                update(button.state != .off, .screen)
                if #unavailable(macOS 15.0), button.state != .off {
                    OWLUI.showScreenPrivacyProtectionAlert()
                }
            }
            expandCell.automaticCheckAction = { update($0.state != .off, .automation) }
            cell = expandCell
        } else {
            let identifier = NSUserInterfaceItemIdentifier("OwlWhitelistFoldCell")
            cell = tableView.makeView(withIdentifier: identifier, owner: self) as? OWLWhitelistFoldCell ?? {
                let cell = OWLWhitelistFoldCell(frame: .zero)
                cell.identifier = identifier
                return cell
            }()
        }
        cell.foldOrExpandAction = { [weak self] in
            appItem.isExpand.toggle()
            self?.tableView.reloadData()
        }
        cell.removeAction = { [weak self] in
            OWLManager.shared.removeAppWhiteItem(identifier: appItem.identifier)
            self?.wlList.removeAll { $0 === appItem }
        }
        cell.updateAppItem(appItem)
        return cell
    }
}

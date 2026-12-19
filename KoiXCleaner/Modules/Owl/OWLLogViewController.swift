// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of OwlTableRowView (selection fill).
class OWLTableRowView: NSTableRowView {
    var selectedColor = KXAppThemeHelper.getTableViewRowSelectedColor()

    override func drawSelection(in dirtyRect: NSRect) {
        selectedColor.set()
        NSBezierPath(rect: bounds).fill()
    }
}

/// Port of OwlCellView (one log row).
private final class OWLLogCellView: NSView {
    let iconImageView = NSImageView()
    let labelProcess: NSTextField
    let labelTime: NSTextField
    let labelEvent: NSTextField
    let labelOperation: NSTextField

    override init(frame frameRect: NSRect) {
        let font = NSFontHelper.getLightSystemFont(12)
        labelProcess = OWLUI.label("", font: font, color: NSColor(hex: 0x94979B))
        labelTime = OWLUI.label("", font: font, color: NSColor(hex: 0x94979B))
        labelEvent = OWLUI.label("", font: font, color: NSColor(hex: 0x94979B))
        labelOperation = OWLUI.label("", font: font, color: NSColor(hex: 0x989A9E))
        super.init(frame: frameRect)
        iconImageView.imageScaling = .scaleProportionallyUpOrDown
        iconImageView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(iconImageView)
        for label in [labelProcess, labelTime, labelEvent, labelOperation] {
            label.maximumNumberOfLines = 1
            label.lineBreakMode = .byTruncatingTail
            label.cell?.truncatesLastVisibleLine = true
            addSubview(label)
        }
        let english = !KXLanguage.isChinese
        labelEvent.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        NSLayoutConstraint.activate([
            iconImageView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconImageView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 24),
            iconImageView.widthAnchor.constraint(equalToConstant: 20),
            iconImageView.heightAnchor.constraint(equalToConstant: 20),

            labelProcess.centerYAnchor.constraint(equalTo: centerYAnchor),
            labelProcess.leadingAnchor.constraint(equalTo: iconImageView.trailingAnchor, constant: 12),
            labelProcess.widthAnchor.constraint(equalToConstant: 90),

            labelTime.centerYAnchor.constraint(equalTo: centerYAnchor),
            labelTime.leadingAnchor.constraint(equalTo: leadingAnchor, constant: english ? 165 : 180),
            labelTime.widthAnchor.constraint(equalToConstant: 140),

            labelEvent.centerYAnchor.constraint(equalTo: centerYAnchor),
            labelEvent.leadingAnchor.constraint(equalTo: leadingAnchor, constant: english ? 335 : 350),
            labelEvent.trailingAnchor.constraint(lessThanOrEqualTo: labelOperation.leadingAnchor, constant: -4),

            labelOperation.centerYAnchor.constraint(equalTo: centerYAnchor),
            labelOperation.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 480),
            labelOperation.trailingAnchor.constraint(equalTo: trailingAnchor, constant: english ? -4 : -24),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}

/// Port of OwlLogViewController: the monitoring log (600 x 372).
final class OWLLogViewController: KXBaseViewController, NSTableViewDelegate, NSTableViewDataSource {
    private let frame: NSRect
    private let tableView = NSTableView()
    private let scroller = MMScroller()
    private let bLineview = NSView()

    init(frame: NSRect) {
        self.frame = frame
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    deinit { NotificationCenter.default.removeObserver(self) }

    override func loadView() {
        let contentView = NSView(frame: NSRect(x: 0, y: 0, width: frame.width, height: frame.height))
        contentView.wantsLayer = true
        contentView.layer?.backgroundColor = NSColor.white.cgColor

        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: frame.width,
                                                    height: frame.height - OWLUI.windowTitleHeight - 29))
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
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("OwlLogCellTime"))
        column.width = frame.width
        tableView.addTableColumn(column)
        tableView.frame = NSRect(x: 0, y: 0, width: scrollView.frame.width, height: scrollView.frame.height)
        contentView.addSubview(scrollView)
        view = contentView

        let tfTitle = OWLUI.label(OWLL("监控日志"), font: NSFontHelper.getMediumSystemFont(16),
                                  color: KXAppThemeHelper.getTitleColor(), alignment: .center)
        contentView.addSubview(tfTitle)

        bLineview.wantsLayer = true
        bLineview.layer?.backgroundColor = NSColor(white: 0.90, alpha: 1).cgColor
        bLineview.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(bLineview)

        let headerFont = NSFontHelper.getMediumSystemFont(12)
        let headerColor = KXAppThemeHelper.getSecondTextColor()
        let english = !KXLanguage.isChinese
        let headers: [(String, CGFloat)] = [
            ("软件进程", 24 + 5),
            ("时间", english ? 165 + 5 : 180 + 5),
            ("事件", english ? 335 + 5 : 350 + 5),
            ("操作记录", 480 + 5),
        ]
        var constraints: [NSLayoutConstraint] = [
            tfTitle.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 9),
            tfTitle.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            bLineview.topAnchor.constraint(equalTo: contentView.topAnchor, constant: OWLUI.windowTitleHeight),
            bLineview.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            bLineview.heightAnchor.constraint(equalToConstant: 1),
            bLineview.widthAnchor.constraint(equalTo: contentView.widthAnchor),
        ]
        for (title, left) in headers {
            let label = OWLUI.label(OWLL(title), font: headerFont, color: headerColor)
            contentView.addSubview(label)
            constraints += [
                label.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 52),
                label.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: left),
            ]
        }
        NSLayoutConstraint.activate(constraints)

        NotificationCenter.default.addObserver(self, selector: #selector(owlLogChange(_:)), name: .owlLogChange, object: nil)
    }

    override func viewWillLayout() {
        super.viewWillLayout()
        KXAppThemeHelper.setDivideLineColorFor(bLineview)
        KXAppThemeHelper.setLayerBackgroundWithMainBgColorFor(scroller)
    }

    @objc private func owlLogChange(_ notification: Notification) {
        tableView.reloadData()
    }

    // MARK: NSTableViewDataSource / Delegate

    func numberOfRows(in tableView: NSTableView) -> Int {
        OWLManager.shared.logArray.count
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat { 40 }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        OWLTableRowView(frame: .zero)
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let logs = OWLManager.shared.logArray
        guard row < logs.count else { return nil }
        let dict = logs[row]
        let view = OWLLogCellView(frame: NSRect(x: 0, y: 0, width: tableColumn?.width ?? frame.width, height: 32))
        view.identifier = NSUserInterfaceItemIdentifier("owlLogCellView")

        let setIcon: @Sendable (NSImage?) -> Void = { [weak view] icon in
            DispatchQueue.main.async { view?.iconImageView.image = icon ?? NSImage(named: "owl_default_icon") }
        }
        if let iconPath = dict[OWLKey.appIconPath] as? String {
            DispatchQueue.global(qos: .default).async {
                let data = FileManager.default.contents(atPath: iconPath)
                setIcon(data.flatMap(NSImage.init(data:)))
            }
        } else {
            setIcon(nil)
        }

        if let time = dict[OWLKey.time] as? String { view.labelTime.stringValue = time }
        if let appName = dict[OWLKey.appName] as? String { view.labelProcess.stringValue = appName }

        let appAction = OWLInt(dict[OWLKey.appAction])
        let hardware = OWLInt(dict[OWLKey.hardware])
        let userAction = OWLInt(dict[OWLKey.userAction])

        var actionText = ""
        switch OWLLogThirdAppAction(rawValue: appAction) {
        case .start:
            if hardware == OWLLogHardware.systemAudio.rawValue { actionText = "开始录制" }
            else if hardware == OWLLogHardware.automation.rawValue { actionText = "自动操作" }
            else { actionText = "正在使用" }
        case .startForScreenshot: actionText = "已截取"
        case .startForScreenRecording: actionText = "开始录制"
        case .stop:
            actionText = hardware == OWLLogHardware.systemAudio.rawValue ? "结束录制" : "停止使用"
        case .stopForScreenRecording: actionText = "结束录制"
        default: break
        }
        var hardwareText = ""
        switch OWLLogHardware(rawValue: hardware) {
        case .video: hardwareText = "摄像头"
        case .audio: hardwareText = "麦克风"
        case .systemAudio: hardwareText = "扬声器音频"
        case .screen: hardwareText = "屏幕内容"
        case .automation: hardwareText = "电脑"
        default: break
        }
        view.labelEvent.stringValue = OWLL(actionText + hardwareText)

        var userActionText = ""
        switch OWLLogUserAction(rawValue: userAction) {
        case .allow:
            userActionText = OWLL("本次允许")
        case .defaultAllow, .close, .content:
            let starts: [OWLLogThirdAppAction] = [.start, .startForScreenRecording, .startForScreenshot]
            if let action = OWLLogThirdAppAction(rawValue: appAction), starts.contains(action) {
                userActionText = OWLL("默认允许")
            }
        case .alwaysAllowed:
            userActionText = OWLL("永久允许")
        case .prevent:
            userActionText = OWLL("阻止")
        default:
            break
        }
        view.labelOperation.stringValue = userActionText
        return view
    }
}

// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of RunningAppPopViewController: asks to quit the running browsers before cleaning.
final class PVRunningAppPopViewController: KXBaseViewController, NSTableViewDataSource, NSTableViewDelegate {
    var data: PVPrivacyData?
    weak var parentController: NSViewController?

    private let browserApps: [PVBrowserApp]
    private weak var superViewController: PVResultViewController?
    private let runningAppsLabel = LMViewHelper.createNormalLabel(16, fontColor: LMAppThemeHelper.getTitleColor())

    /// apps: not empty
    init(apps: [PVBrowserApp], superController controller: PVResultViewController?) {
        browserApps = apps
        superViewController = controller
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 342, height: 370))
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = ""
        setupViews()
        updateLabel()
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        guard let window = view.window else { return }
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.styleMask = [.fullSizeContentView]
        window.isOpaque = false
        window.showsToolbarButton = false
        window.backgroundColor = .clear

        let screenFrame = window.screen?.frame ?? NSScreen.main?.frame ?? .zero
        var x = screenFrame.width / 2 - window.frame.width / 2
        var y = screenFrame.height / 2 - window.frame.height / 2
        if let parentWindow = parentController?.view.window {
            x = parentWindow.frame.width / 2 - window.frame.width / 2 + parentWindow.frame.minX
            y = parentWindow.frame.height / 2 - window.frame.height / 2 + parentWindow.frame.minY
        }
        window.setFrame(NSRect(x: x, y: y, width: window.frame.width, height: window.frame.height), display: true)
    }

    private func setupViews() {
        let alertImageView = NSImageView()
        alertImageView.image = NSImage(named: "alert")
        alertImageView.imageScaling = .scaleProportionallyUpOrDown
        alertImageView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(alertImageView)

        runningAppsLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(runningAppsLabel)

        let container = NSScrollView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        container.verticalScroller = MMScroller()
        container.autohidesScrollers = true
        container.drawsBackground = false
        container.hasVerticalScroller = true
        container.hasHorizontalScroller = false
        container.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(container)

        let killAllButton = LMViewHelper.createSmallGreenButton(12, title: KXL("RunningAppPopViewController_setupViews_killAllButton _1", "Privacy"))
        killAllButton.wantsLayer = true
        killAllButton.layer?.cornerRadius = 2
        killAllButton.target = self
        killAllButton.action = #selector(killAllAppsButtonClick)
        killAllButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(killAllButton)

        let cancelButton = LMBorderButton()
        cancelButton.title = KXL("RunningAppPopViewController_setupViews_cancelButton_2", "Privacy")
        cancelButton.target = self
        cancelButton.action = #selector(cancelKillButtonClick)
        cancelButton.font = .systemFont(ofSize: 12)
        cancelButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(cancelButton)

        let tableView = NSTableView()
        tableView.backgroundColor = LMAppThemeHelper.getMainBgColor()
        tableView.headerView = nil
        tableView.delegate = self
        tableView.dataSource = self
        tableView.selectionHighlightStyle = .none
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("col1"))
        column.resizingMask = .autoresizingMask
        column.isEditable = false
        column.width = 287
        tableView.addTableColumn(column)
        tableView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        container.documentView = tableView
        tableView.sizeLastColumnToFit()

        NSLayoutConstraint.activate([
            alertImageView.topAnchor.constraint(equalTo: view.topAnchor, constant: 34),
            alertImageView.leftAnchor.constraint(equalTo: view.leftAnchor, constant: 23),
            alertImageView.widthAnchor.constraint(equalToConstant: 40),
            alertImageView.heightAnchor.constraint(equalToConstant: 40),

            runningAppsLabel.leftAnchor.constraint(equalTo: alertImageView.rightAnchor, constant: 23),
            runningAppsLabel.centerYAnchor.constraint(equalTo: alertImageView.centerYAnchor),

            killAllButton.widthAnchor.constraint(equalToConstant: 60),
            killAllButton.heightAnchor.constraint(equalToConstant: 24),
            killAllButton.rightAnchor.constraint(equalTo: view.rightAnchor, constant: -20),
            killAllButton.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -10),

            cancelButton.widthAnchor.constraint(equalToConstant: 60),
            cancelButton.heightAnchor.constraint(equalToConstant: 24),
            cancelButton.rightAnchor.constraint(equalTo: killAllButton.leftAnchor, constant: -10),
            cancelButton.centerYAnchor.constraint(equalTo: killAllButton.centerYAnchor),

            container.leftAnchor.constraint(equalTo: view.leftAnchor, constant: 25),
            container.rightAnchor.constraint(equalTo: view.rightAnchor, constant: -30),
            container.topAnchor.constraint(equalTo: view.topAnchor, constant: 102),
            container.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -50),
        ])
    }

    // dismiss 不会触发 window 的 shouldClose / willClose 方法
    @objc private func killAllAppsButtonClick() {
        dismiss(nil)
        superViewController?.cleanAction(withRunningApps: browserApps, needKill: true)
    }

    @objc private func cancelKillButtonClick() {
        dismiss(nil)
    }

    func killSimpleAppAndCloseWindow(_ app: PVBrowserApp) {
        dismiss(nil)
        superViewController?.cleanAction(withRunningApps: [app], needKill: true)
    }

    private func updateLabel() {
        let runningNum = browserApps.filter(\.isRunning).count
        guard runningNum > 0 else { return }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 6
        let attributes: [NSAttributedString.Key: Any] = [
            .foregroundColor: LMAppThemeHelper.getTitleColor(),
            .font: NSFontHelper.getRegularSystemFont(16),
            .paragraphStyle: paragraph,
        ]
        runningAppsLabel.attributedStringValue = NSAttributedString(
            string: KXLF("RunningAppPopViewController_updateLabel_NSString_1", "Privacy", runningNum), attributes: attributes)
    }

    // MARK: table

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat { 50 }

    func numberOfRows(in tableView: NSTableView) -> Int { browserApps.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let identifier = tableColumn?.identifier ?? NSUserInterfaceItemIdentifier("col1")
        let cell = tableView.makeView(withIdentifier: identifier, owner: nil) as? PVBrowserAppTableCellView ?? {
            let cell = PVBrowserAppTableCellView(frame: .zero)
            cell.identifier = identifier
            return cell
        }()
        cell.controller = self
        cell.updateViews(by: browserApps[row])
        return cell
    }
}

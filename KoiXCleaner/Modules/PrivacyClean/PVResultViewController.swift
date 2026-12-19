// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of PrivacyResultViewController: outline of browser → category → item with checkboxes.
final class PVResultViewController: KXBaseViewController, NSOutlineViewDelegate, NSOutlineViewDataSource {
    private(set) var privacyData = PVPrivacyData()

    private var outlineView: NSOutlineView!
    private let titleLabel = KXViewHelper.createNormalLabel(20, fontColor: KXAppThemeHelper.getTitleColor())
    private var cleanButton: NSButton!
    /// 是否有完全磁盘访问权限
    private var hasFullDiskAccessAuthority = false
    private var getFullAccessWndController: GetFullAccessWndController?

    override func loadView() {
        view = NSView(frame: NSRect(origin: .zero, size: KXToolPage.size))
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupUI()
        hasFullDiskAccessAuthority = KXFullDiskAccessManager.getFullDiskAuthorationStatus() == .authorized
    }

    func updateViews(by data: PVPrivacyData?) {
        if let data {
            privacyData = data
            data.calculateSubItemsTotalNum()
        } else {
            privacyData = PVPrivacyData()
            privacyData.subItems = []
        }
        outlineView.reloadData()
        // 展开第一项
        if let first = privacyData.subItems?.first {
            outlineView.expandItem(first)
        }
        updateTitleView()
    }

    private func setupUI() {
        setupTitleView()
        setupOutlineView()
    }

    private func setupTitleView() {
        let host = view
        let imageView = KXViewHelper.createNormalImageView()
        imageView.image = NSImage(named: "privacy_clean")
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(imageView)

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(titleLabel)

        let button = KXViewHelper.createNormalGreenButton(20, title: KXL("PrivacyResultViewController_setupTitleView_cleanButton _1", "Privacy"))
        button.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(button)
        cleanButton = button

        // Back to the start page to scan again (the tool stays open in the main window).
        let backButton = KXBorderButton()
        backButton.title = KXLocalized("返回", "Back")
        backButton.font = .systemFont(ofSize: 12)
        backButton.focusRingType = .none
        backButton.target = self
        backButton.action = #selector(clickBackButton)
        backButton.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(backButton)

        KXToolUI.banner(in: host, top: KXToolPage.top, height: 89, starX: 58)
        KXToolUI.style(button)
        imageView.isHidden = true
        button.isEnabled = false
        button.target = self
        button.action = #selector(clickCleanButton)

        NSLayoutConstraint.activate([
            imageView.widthAnchor.constraint(equalToConstant: 72),
            imageView.heightAnchor.constraint(equalToConstant: 72),
            imageView.topAnchor.constraint(equalTo: host.topAnchor, constant: KXToolPage.top + 8),
            imageView.leftAnchor.constraint(equalTo: host.leftAnchor, constant: 40),

            titleLabel.leftAnchor.constraint(equalTo: imageView.rightAnchor, constant: 16),
            titleLabel.centerYAnchor.constraint(equalTo: imageView.centerYAnchor),

            backButton.leftAnchor.constraint(equalTo: titleLabel.rightAnchor, constant: 20),
            backButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            backButton.widthAnchor.constraint(equalToConstant: 60),
            backButton.heightAnchor.constraint(equalToConstant: 24),

            button.rightAnchor.constraint(equalTo: host.rightAnchor, constant: -40),
            button.widthAnchor.constraint(equalToConstant: 148),
            button.heightAnchor.constraint(equalToConstant: 48),
            button.centerYAnchor.constraint(equalTo: imageView.centerYAnchor),
        ])
    }

    @objc private func clickBackButton() {
        (view.kxToolController as? PVToolController)?.showStartViewController()
    }

    func cleanAction(withRunningApps apps: [PVBrowserApp]?, needKill: Bool) {
        (view.kxToolController as? PVToolController)?
            .showCleanProcessViewController(privacyData, runningApps: apps, needKill: needKill)
    }

    private func updateTitleView() {
        let totalSelected = (privacyData.subItems ?? []).reduce(0) { $0 + $1.selectedSubItemNum }
        // 注意 outline refresh 的时候只 refresh 到了 app 那一层, 需要也 refresh 最顶层 privacyData
        privacyData.selectedSubItemNum = totalSelected
        if totalSelected <= 0 {
            cleanButton.isEnabled = false
            titleLabel.stringValue = KXL("PrivacyResultViewController_updateTitleView_NSString_1", "Privacy")
        } else {
            cleanButton.isEnabled = true
            titleLabel.stringValue = KXLF("PrivacyResultViewController_updateTitleView_NSString_2", "Privacy", totalSelected)
        }
    }

    private func setupOutlineView() {
        let container = MMScrollView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        KXToolUI.panel(container)
        container.verticalScroller = MMScroller()
        container.autohidesScrollers = true
        container.hasVerticalScroller = true
        container.hasHorizontalScroller = false
        // 暗黑主题下 scrollbar 会自动变黑, 这里需要设置 drawsBackground = NO
        container.drawsBackground = false

        let outline = NSOutlineView()
        outlineView = outline
        outline.selectionHighlightStyle = .sourceList
        outline.floatsGroupRows = false
        outline.indentationMarkerFollowsCell = false
        outline.headerView = nil
        outline.backgroundColor = KXAppThemeHelper.getMainBgColor()

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("col1"))
        column.resizingMask = .autoresizingMask
        column.isEditable = false
        column.minWidth = 200
        column.headerCell.stringValue = "header"
        outline.addTableColumn(column)
        outline.outlineTableColumn = column

        container.documentView = outline
        // Below the banner, inset like it.
        container.frame = NSRect(x: 20, y: 20, width: view.bounds.width - 40, height: view.bounds.height - KXToolPage.top - 89 - 11 - 20)
        container.autoresizingMask = [.width, .height]
        view.addSubview(container)
        outline.sizeLastColumnToFit()
        outline.delegate = self
        outline.dataSource = self
        outline.target = self
        outline.action = #selector(clickOutlineView)
    }

    private func addBaseSubItemRows(_ indexSet: inout IndexSet, item: PVBasePrivacyData) {
        for sub in item.subItems ?? [] {
            let row = outlineView.row(forItem: sub)
            if row != -1 { indexSet.insert(row) }
            addBaseSubItemRows(&indexSet, item: sub)
        }
    }

    // MARK: data source

    private func children(of item: Any?) -> [PVBasePrivacyData] {
        if item == nil { return privacyData.subItems ?? [] }
        if let app = item as? PVPrivacyAppData { return app.subItems ?? [] }
        if let category = item as? PVPrivacyCategoryData { return category.subItems ?? [] }
        return []
    }

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        children(of: item).count
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        !children(of: item).isEmpty
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        let items = children(of: item)
        return index < items.count ? items[index] : NSObject()
    }

    func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat {
        if item is PVPrivacyItemData { return 40 }
        if item is PVPrivacyCategoryData || item is PVPrivacyAppData { return 64 }
        return 40
    }

    func outlineView(_ outlineView: NSOutlineView, objectValueFor tableColumn: NSTableColumn?, byItem item: Any?) -> Any? {
        "outlineView objectValueForTableColumn ...."
    }

    // MARK: delegate

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        let columnId = tableColumn?.identifier.rawValue ?? "col1"

        if let app = item as? PVPrivacyAppData {
            let identifier = NSUserInterfaceItemIdentifier(columnId + "_app")
            let cell = outlineView.makeView(withIdentifier: identifier, owner: nil) as? PVPrivacyAppTableCellView ?? {
                let cell = PVPrivacyAppTableCellView(frame: .zero)
                // cell 必须设置 identifier, 才不会每次都生成新的 view
                cell.identifier = identifier
                return cell
            }()
            cell.hasFullDiskAccessAuthority = hasFullDiskAccessAuthority
            cell.delegate = self
            cell.updateView(by: app)
            cell.checkButton.target = self
            cell.checkButton.action = #selector(checkButtonAction(_:))
            cell.checkButton.isEnabled = app.totalSubNum > 0
            return cell
        }

        if let category = item as? PVPrivacyCategoryData {
            let identifier = NSUserInterfaceItemIdentifier(columnId + "_category")
            let cell = outlineView.makeView(withIdentifier: identifier, owner: nil) as? PVPrivacyCategoryTableCellView ?? {
                let cell = PVPrivacyCategoryTableCellView(frame: .zero)
                cell.identifier = identifier
                return cell
            }()
            cell.delegate = self
            cell.hasFullDiskAccessAuthority = hasFullDiskAccessAuthority
            cell.belongSafari = (outlineView.parent(forItem: item) as? PVPrivacyAppData)?.appType == .safari
            cell.updateView(byItem: category)
            cell.checkButton.target = self
            cell.checkButton.action = #selector(checkButtonAction(_:))
            cell.checkButton.isHidden = category.totalSubNum <= 0
            return cell
        }

        if let itemData = item as? PVPrivacyItemData {
            let identifier = NSUserInterfaceItemIdentifier(columnId + "_item")
            let cell = outlineView.makeView(withIdentifier: identifier, owner: nil) as? PVPrivacyItemTableCellView ?? {
                let cell = PVPrivacyItemTableCellView(frame: .zero)
                cell.identifier = identifier
                return cell
            }()
            cell.updateView(by: itemData)
            cell.checkButton.target = self
            cell.checkButton.action = #selector(checkButtonAction(_:))
            return cell
        }
        return nil
    }

    func outlineView(_ outlineView: NSOutlineView, isGroupItem item: Any) -> Bool { false }

    func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool { false }

    func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
        PVResultTableRowView(frame: .zero)
    }

    // MARK: actions

    @objc private func clickOutlineView() {
        let row = outlineView.clickedRow
        guard row >= 0, let item = outlineView.item(atRow: row) else { return }
        var needExpand = false
        if item is PVPrivacyAppData {
            needExpand = true
        } else if let category = item as? PVPrivacyCategoryData, !(category.subItems ?? []).isEmpty {
            needExpand = true
        }
        guard needExpand else { return }
        if outlineView.isItemExpanded(item) {
            outlineView.animator().collapseItem(item)
        } else {
            outlineView.animator().expandItem(item)
        }
    }

    @objc private func clickCleanButton() {
        let apps = PVPrivacyDataManager.installedAndRunningBrowserApps()
        let data = privacyData
        let needClose = apps.filter { app in
            app.isRunning && (data.subItems ?? []).contains { appData in
                (appData as? PVPrivacyAppData)?.appType == app.appType && appData.selectedSubItemNum > 0
            }
        }

        // 清理前请求关闭 app
        if !needClose.isEmpty {
            let controller = PVRunningAppPopViewController(apps: needClose, superController: self)
            controller.data = data
            controller.parentController = self
            presentAsModalWindow(controller)
        } else {
            cleanAction(withRunningApps: nil, needKill: false)
        }
    }

    /// cell 的 checkButton
    @objc private func checkButtonAction(_ sender: Any?) {
        guard let checkBtn = sender as? NSButton else { return }
        // 正常点击不会是 off -> mix 的状态, 所以 mix 的状态时改为 on
        if checkBtn.state == .mixed { checkBtn.state = .on }

        let row = outlineView.row(for: checkBtn)
        if row != -1, let item = outlineView.item(atRow: row) as? PVBasePrivacyData {
            var reloadIndexSet = IndexSet(integer: row)
            // 更改自己子 item 的所有状态.
            item.setStateWithSubItemsIfHave(checkBtn.state)
            // 更改父 item 的所有状态.
            refreshSuperItemState(row, needRefresh: &reloadIndexSet)
            // 将子 item 全部添加到 needRefresh 中 (递归)
            addBaseSubItemRows(&reloadIndexSet, item: item)

            for index in reloadIndexSet {
                // view 不存在的时候不需要 reload, 防止卡顿.
                guard outlineView.view(atColumn: 0, row: index, makeIfNecessary: false) != nil else { continue }
                outlineView.reloadItem(outlineView.item(atRow: index))
                (outlineView.rowView(atRow: index, makeIfNecessary: false) as? PVResultTableRowView)?.moveExpandButtonToFront()
            }
        }
        updateTitleView()
    }

    private func refreshSuperItemState(_ curRow: Int, needRefresh reloadIndexSet: inout IndexSet) {
        var tempItem = outlineView.item(atRow: curRow)
        while let parent = outlineView.parent(forItem: tempItem) {
            tempItem = parent
            // 根据自己子 item 的状态去更新自己的 stateValue
            (parent as? PVBasePrivacyData)?.refreshItemStateValue()
            let row = outlineView.row(forItem: parent)
            if row != -1 { reloadIndexSet.insert(row) }
        }
    }

    // MARK: full disk access 权限申请引导页

    func openFullDiskAccessSettingGuidePage() {
        if getFullAccessWndController == nil {
            let controller = GetFullAccessWndController.shareInstance()
            controller.setParaentCenterPos(centerPoint(), suceessSeting: nil)
            getFullAccessWndController = controller
        }
        getFullAccessWndController?.window?.makeKeyAndOrderFront(nil)
    }

    private func centerPoint() -> CGPoint {
        guard let frame = view.window?.frame else { return .zero }
        return CGPoint(x: frame.midX, y: frame.midY)
    }
}

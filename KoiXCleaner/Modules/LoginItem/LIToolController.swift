// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of KXLoginItemManageWindowController: the Login Items tool, shown in the main window.
final class LIToolController: KXToolController {
    private let page = LIViewController()
    private var shown = false

    override init() {
        super.init()
        place(page.view)
    }

    /// Re-read the items when coming back, unless changes are waiting to be applied.
    override func toolWillAppear() {
        if shown { page.reloadIfIdle() }
        shown = true
    }
}

/// Port of KXLoginItemManageViewController (KoiX version: KXToolBrowser with on/off switches,
/// changes applied together after confirmation).
final class LIViewController: KXBaseViewController {
    private var browser: KXToolBrowser!
    private var entries: [KXToolItem] = []
    private let manager = LILoginItemManager.shared

    override func loadView() {
        browser = KXToolBrowser(title: nil,
                                segments: [KXLocalized("全部", "All"), KXLocalized("登录项", "Login"), KXLocalized("后台服务", "Services")],
                                size: KXToolPage.size)
        view = browser
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        browser.filterChanged = { [weak self] in self?.filterEntries() }
        browser.switchChanged = { [weak self] _ in self?.updateSummary() }
        browser.primary.title = KXLocalized("应用更改", "Apply changes")
        browser.primary.target = self
        browser.primary.action = #selector(apply(_:))
        browser.refresh.target = self
        browser.refresh.action = #selector(refresh(_:))
        refresh(nil)
    }

    /// Reloads unless items are loading or have unapplied changes.
    func reloadIfIdle() {
        if browser.refresh.isEnabled { refresh(nil) }
    }

    @objc private func refresh(_ sender: Any?) {
        browser.primary.isEnabled = false
        browser.refresh.isEnabled = false
        browser.headline.stringValue = KXLocalized("正在读取启动项…", "Reading login items…")
        entries = []
        browser.items = []
        browser.caption.stringValue = KXLocalized("正在检查登录项与后台服务的状态…", "Checking login items and background services…")
        DispatchQueue.global(qos: .userInitiated).async {
            var items: [LIBaseLoginItem] = []
            items += self.manager.getLaunchServiceItems()
            items += self.manager.getSystemLoginItems()
            items += self.manager.getAppLoginItems()
            DispatchQueue.main.async { self.displayItems(items) }
        }
    }

    private func displayItems(_ models: [LIBaseLoginItem]) {
        var result: [KXToolItem] = []
        for model in models {
            let item = KXToolItem()
            item.model = model
            item.on = model.isEnable
            item.path = model.appPath ?? ""
            var detail: String?
            if let service = model as? LIAppLaunchItem {
                item.path = service.filePath
                detail = service.fileName
            } else if let login = model as? LIAppLoginItem {
                item.path = login.loginItemPath
                detail = login.loginItemAppName
            }
            let pathName = UNPath.lastComponent(item.path)
            item.detail = detail ?? (pathName.isEmpty ? "—" : pathName)
            if let appName = model.appName, UNPath.ext(appName) == "app" {
                item.name = UNPath.deletingExt(appName)
            } else {
                item.name = model.appName ?? item.detail
            }
            item.image = NSWorkspace.shared.icon(forFile: model.appPath ?? item.path)
            result.append(item)
        }
        entries = result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        updateSummary()
        filterEntries()
    }

    private func filterEntries() {
        let filter = browser.filter.selectedSegment
        let query = browser.search.stringValue
        browser.items = entries.filter { item in
            guard let model = item.model as? LIBaseLoginItem else { return false }
            if filter != 0 && filter != (model.loginItemType == .service ? 2 : 1) { return false }
            if !query.isEmpty && !item.name.localizedCaseInsensitiveContains(query) && !item.detail.localizedCaseInsensitiveContains(query) {
                return false
            }
            return true
        }
    }

    private func updateSummary() {
        var active = 0, changes = 0
        let on = KXLocalized("已开启", "On"), off = KXLocalized("已关闭", "Off")
        for item in entries {
            guard let model = item.model as? LIBaseLoginItem else { continue }
            if model.isEnable { active += 1 }
            if item.on != model.isEnable { changes += 1 }
            let type = model.loginItemType == .service ? KXLocalized("后台服务", "Service") : KXLocalized("登录项", "Login item")
            item.facts = [[KXLocalized("类型", "Type"), type],
                          [KXLocalized("名称", "Name"), item.detail],
                          [KXLocalized("当前状态", "Current"), model.isEnable ? on : off],
                          [KXLocalized("应用后", "After changes"), item.on ? on : off]]
        }
        browser.headline.stringValue = String(format: KXLocalized("%lu 个启动项   ·   %lu 个已开启", "%lu items   ·   %lu enabled"), entries.count, active)
        browser.caption.stringValue = KXLocalized("管理登录时自动启动的应用和后台服务。", "Manage apps and services that start at login.")
        browser.summary.stringValue = String(format: KXLocalized("待应用 %lu 项更改", "%lu pending changes"), changes)
        browser.primary.isEnabled = changes > 0
        browser.refresh.isEnabled = changes == 0
    }

    @objc private func apply(_ sender: Any?) {
        var changes: [KXToolItem] = []
        var labels: [String] = []
        for item in entries {
            guard let model = item.model as? LIBaseLoginItem, model.isEnable != item.on else { continue }
            changes.append(item)
            labels.append("\(item.on ? KXLocalized("开启", "Enable") : KXLocalized("关闭", "Disable"))  \(item.name) · \(item.detail)")
        }
        KXToolUI.confirm(in: view.window, action: KXLocalized("应用启动项更改？", "Apply login item changes?"),
                         detail: labels.joined(separator: "\n")) { [weak self] in
            guard let self else { return }
            self.entries = []
            self.browser.items = []
            self.browser.primary.isEnabled = false
            self.browser.summary.stringValue = KXLocalized("正在应用…", "Applying…")
            DispatchQueue.global(qos: .userInitiated).async { [changes] in
                var systemChanges: [(item: LIAppLaunchItem, enable: Bool)] = []
                for item in changes {
                    guard let model = item.model as? LIBaseLoginItem else { continue }
                    model.isEnable = item.on
                    model.isDisabledByUser = !item.on
                    // System launchd items need root: batched into one administrator prompt.
                    if let service = model as? LIAppLaunchItem, service.domainType == .system {
                        systemChanges.append((service, item.on))
                    } else if item.on {
                        model.enableLoginItem()
                    } else {
                        model.disableLoginItem()
                    }
                }
                self.manager.applySystemChanges(systemChanges)
                DispatchQueue.main.async { self.refresh(nil) }
            }
        }
    }
}

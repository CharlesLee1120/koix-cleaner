// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Port of SafariPrivacyDataManager (latest version, f046690: the session / autofill items only
/// depend on Full Disk Access being granted).
final class PVSafariManager: PVBaseBrowserManager {
    nonisolated(unsafe) static let shared = PVSafariManager()

    override func browserDefaultPath() -> String? { userHomeDirectory() + "/Library/Safari" }

    override func browserDefaultType() -> PVAppType { .safari }

    /// 10.14 起有完全磁盘访问权限, 给予权限后即可扫描.
    private func isHasDataAccessPrivilege() -> Bool {
        KXFullDiskAccessManager.getFullDiskAuthorationStatus() == .authorized
    }

    private var safariPath: String { userHomeDirectory() + "/Library/Safari" }

    // MARK: scan

    override func history(running: Bool) -> PVPrivacyCategoryData? {
        let category = PVPrivacyCategoryData(.browserHistory)
        let opened = withReadableDB(safariPath + "/History.db", running: running) { db in
            NSLog("safari read HistoryDbPath is %@", db.databasePath)
            var items: [PVBasePrivacyData] = []
            db.query("select history_items.url as browser_url ,count(history_visits.history_item) as count_url from history_items,history_visits where history_visits.history_item==history_items.id  group by history_visits.history_item  order by visit_time desc") { row in
                items.append(PVPrivacyItemData(name: row.string("browser_url"), count: row.int("count_url")))
            }
            category.subItems = items
        }
        if !opened { NSLog("history db open failed") }
        return category
    }

    override func localStorage(running: Bool) -> PVPrivacyCategoryData? {
        let category = PVPrivacyCategoryData(.localStorage)
        category.subItems = privacyItemArray(byPath: safariPath + "/LocalStorage", fileLevel: 2, scanApp: false, includeDir: false)
        return category
    }

    override func autofillForm(running: Bool) -> PVPrivacyCategoryData? {
        guard isHasDataAccessPrivilege() else { return nil }
        let category = PVPrivacyCategoryData(.autofill)
        category.subItems = [itemData(byPath: safariPath + "/Form Values")].compactMap { $0 }
        return category
    }

    override func sessionStorage(running: Bool) -> PVPrivacyCategoryData? {
        // fix 10.14 上 LastSession.plist 文件无法删除的问题: 没有完全磁盘访问权限时不展示 Safari 的 session
        guard isHasDataAccessPrivilege() else { return nil }
        let category = PVPrivacyCategoryData(.session)
        category.subItems = [itemData(byPath: safariPath + "/LastSession.plist")].compactMap { $0 }
        return category
    }

    private var downloadHistoryPath: String { safariPath + "/Downloads.plist" }

    // MARK : safari 浏览器会定时清理下载纪录. safari 偏好设置中 -> 通用 -> 移除下载列表项 可以选择移除的时机.
    override func downloadHistory(running: Bool) -> PVPrivacyCategoryData? {
        var subItems: [PVBasePrivacyData] = []
        if let dictionary = NSDictionary(contentsOfFile: downloadHistoryPath),
           let array = dictionary["DownloadHistory"] as? [Any] {
            for case let download as [String: Any] in array {
                guard let entryPath = download["DownloadEntryPath"] as? String, !entryPath.isEmpty,
                      let entryURL = download["DownloadEntryURL"] as? String, !entryURL.isEmpty else { continue }
                let item = PVPrivacyPlistItemData()
                item.itemName = entryPath
                item.path = entryURL
                item.totalSubNum = 1
                subItems.append(item)
            }
        }
        let category = PVPrivacyCategoryData(.downloadHistory)
        category.subItems = subItems
        return category
    }

    /// 对于沙盒应用, NSHTTPCookieStorage 应该就无效了, 这时候需要使用 BinaryCookiesParser 解析的方法
    private var cookieStorage: HTTPCookieStorage {
        HTTPCookieStorage.sharedCookieStorage(forGroupContainerIdentifier: "Cookies")
    }

    override func cookies(running: Bool) -> PVPrivacyCategoryData? {
        let category = PVPrivacyCategoryData(.cookie)
        var byDomain: [String: PVPrivacyItemData] = [:]
        var order: [String] = []
        for cookie in cookieStorage.cookies ?? [] {
            let domain = cookie.domain
            if let item = byDomain[domain] {
                item.totalSubNum += 1
            } else {
                byDomain[domain] = PVPrivacyItemData(name: domain, count: 1)
                order.append(domain)
            }
        }
        category.subItems = order.compactMap { byDomain[$0] }
        return category
    }

    // MARK: clean

    override func cleanSessions(_ categoryData: PVPrivacyCategoryData?) -> Bool {
        guard let categoryData, categoryData.selectedSubItemNum != 0 else { return true }
        return cleanPrivacyFileArray(categoryData.subItems)
    }

    override func cleanLocalStorage(_ categoryData: PVPrivacyCategoryData?) -> Bool {
        guard let categoryData, categoryData.selectedSubItemNum != 0 else { return true }
        return cleanPrivacyFileArray(categoryData.subItems)
    }

    override func cleanAutoFillForm(_ categoryData: PVPrivacyCategoryData?) -> Bool {
        guard let categoryData, categoryData.selectedSubItemNum != 0 else { return true }
        return cleanPrivacyFileArray(categoryData.subItems)
    }

    override func cleanDownloadHistory(_ categoryData: PVPrivacyCategoryData?) -> Bool {
        guard let categoryData, categoryData.selectedSubItemNum != 0 else { return true }
        let path = downloadHistoryPath
        guard let data = FileManager.default.contents(atPath: path) else { return false }
        var format = PropertyListSerialization.PropertyListFormat.binary
        guard let root = (try? PropertyListSerialization.propertyList(from: data, options: [], format: &format)) as? [String: Any],
              var history = root["DownloadHistory"] as? [Any] else { return false }

        var modified = false
        for case let item as PVPrivacyPlistItemData in categoryData.subItems ?? [] where item.state == .on {
            let index = history.firstIndex { entry in
                guard let dict = entry as? [String: Any],
                      let entryPath = dict["DownloadEntryPath"] as? String, !entryPath.isEmpty,
                      let entryURL = dict["DownloadEntryURL"] as? String, !entryURL.isEmpty else { return false }
                return entryPath == item.itemName && entryURL == item.path
            }
            if let index {
                history.remove(at: index)
                modified = true
            }
        }
        guard modified else { return false }
        var newRoot = root
        newRoot["DownloadHistory"] = history
        guard let output = try? PropertyListSerialization.data(fromPropertyList: newRoot, format: format, options: 0) else { return false }
        return (try? output.write(to: URL(fileURLWithPath: path), options: .atomic)) != nil
    }

    override func cleanCookieData(_ categoryData: PVPrivacyCategoryData?) -> Bool {
        guard let categoryData, categoryData.selectedSubItemNum != 0 else { return true }
        var deleteNum = 0
        let storage = cookieStorage
        for case let item as PVPrivacyItemData in categoryData.subItems ?? [] where item.state == .on {
            for cookie in storage.cookies ?? [] where cookie.domain == item.itemName {
                storage.deleteCookie(cookie)
                deleteNum += 1
            }
        }
        return deleteNum > 0
    }

    override func cleanBrowserHistory(_ categoryData: PVPrivacyCategoryData?) -> Bool {
        guard let categoryData, categoryData.selectedSubItemNum != 0 else { return true }
        let path = safariPath + "/History.db"
        NSLog("safariHistoryDbPath is %@", path)
        guard let db = PVSQLiteDatabase(path: path) else { return false }
        let sql = """
        delete  from history_visits where history_visits.history_item  in (
        select v.history_item from history_visits v
        inner join history_items u
        on(u.id==v.history_item)
        where u.url=?
        )
        """
        return cleanData(by: db, executeSql: sql, at: categoryData)
    }
}

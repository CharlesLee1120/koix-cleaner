// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Port of FirefoxPrivacyManager.
///
/// Firefox 数据: https://support.mozilla.org/en-US/kb/profiles-where-firefox-stores-user-data
/// - Passwords: logins.json   - Cookies: cookies.sqlite   - Session: sessionstore.jsonlz4
/// - AutoComplete: formhistory.sqlite   - Downloads and history: places.sqlite
final class PVFirefoxManager: PVBaseBrowserManager {
    nonisolated(unsafe) static let shared = PVFirefoxManager()

    private nonisolated(unsafe) static var firefoxProfilePath: String?
    private static let lock = NSLock()

    override func browserDefaultPath() -> String? {
        Self.lock.lock()
        defer { Self.lock.unlock() }
        if Self.firefoxProfilePath == nil { Self.firefoxProfilePath = firefoxProfilesPath() }
        return Self.firefoxProfilePath
    }

    override func browserDefaultType() -> PVAppType { .firefox }

    /// Firefox 升级后有 .default 和 .default-release 两个目录, 老版本只有 .default
    private func firefoxProfilesPath() -> String? {
        let firefoxPath = userHomeDirectory() + "/Library/Application Support/Firefox/Profiles"
        let fileManager = FileManager.default
        let dirs = ((try? fileManager.contentsOfDirectory(atPath: firefoxPath)) ?? []).filter { $0.contains(".default") }
        for dir in dirs {
            var isDir: ObjCBool = false
            let fullDirPath = (firefoxPath as NSString).appendingPathComponent(dir)
            if fileManager.fileExists(atPath: fullDirPath, isDirectory: &isDir), isDir.boolValue {
                return fullDirPath
            }
        }
        return nil
    }

    private func profileFile(_ name: String) -> String? {
        browserDefaultPath().map { $0 + "/" + name }
    }

    // MARK: scan

    override func cookies(running: Bool) -> PVPrivacyCategoryData? {
        let category = PVPrivacyCategoryData(.cookie)
        guard let path = profileFile("cookies.sqlite") else { return category }
        _ = withReadableDB(path, running: running) { db in
            var items: [PVBasePrivacyData] = []
            db.query("SELECT baseDomain,count(baseDomain) as count_name FROM moz_cookies group by baseDomain") { row in
                items.append(PVPrivacyItemData(name: row.string("baseDomain"), count: row.int("count_name")))
            }
            category.subItems = items
        }
        return category
    }

    override func history(running: Bool) -> PVPrivacyCategoryData? {
        let category = PVPrivacyCategoryData(.browserHistory)
        guard let path = profileFile("places.sqlite") else { return category }
        _ = withReadableDB(path, running: running) { db in
            var items: [PVBasePrivacyData] = []
            db.query("select moz_places.url as browser_url, count(moz_historyvisits.place_id) as count_url from moz_places,moz_historyvisits where  moz_places.id==moz_historyvisits.place_id group by moz_historyvisits.place_id order by moz_historyvisits.visit_date desc") { row in
                items.append(PVPrivacyItemData(name: row.string("browser_url"), count: row.int("count_url")))
            }
            category.subItems = items
        }
        return category
    }

    /// 如果 firefox 下载文件后并未关闭 firefox, 下载纪录不会存储.
    override func downloadHistory(running: Bool) -> PVPrivacyCategoryData? {
        let category = PVPrivacyCategoryData(.downloadHistory)
        guard let path = profileFile("places.sqlite") else { return category }
        _ = withReadableDB(path, running: running) { db in
            var items: [PVBasePrivacyData] = []
            // anno_attribute_id = 2 : 在 moz_anno_attributes 表中代表 downloads/destinationFileURI
            db.query("select content from moz_annos where moz_annos.anno_attribute_id==2 ") { row in
                items.append(PVPrivacyItemData(name: row.string("content"), count: 1))
            }
            category.subItems = items
        }
        return category
    }

    override func sessionStorage(running: Bool) -> PVPrivacyCategoryData? {
        let category = PVPrivacyCategoryData(.session)
        guard let path = profileFile("sessionstore.jsonlz4") else { return category }
        category.subItems = [itemData(byPath: path)].compactMap { $0 }
        return category
    }

    override func autofillForm(running: Bool) -> PVPrivacyCategoryData? {
        let category = PVPrivacyCategoryData(.autofill)
        guard let path = profileFile("formhistory.sqlite") else { return category }
        _ = withReadableDB(path, running: running) { db in
            NSLog("firefox finally db path is %@", db.databasePath)
            var items: [PVBasePrivacyData] = []
            db.query("select value from moz_formhistory") { row in
                items.append(PVPrivacyItemData(name: row.string("value"), count: 1))
            }
            category.subItems = items
        }
        return category
    }

    override func savedPassword(running: Bool) -> PVPrivacyCategoryData? {
        let category = PVPrivacyCategoryData(.savePassword)
        guard let path = profileFile("logins.json") else { return category }
        var items: [PVBasePrivacyData] = []
        if let data = FileManager.default.contents(atPath: path),
           let dict = (try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)) as? [String: Any],
           let logins = dict["logins"] as? [Any] {
            for case let login as [String: Any] in logins {
                guard let hostname = login["hostname"] as? String else { continue }
                items.append(PVPrivacyItemData(name: hostname, count: 1))
            }
        }
        category.subItems = items
        return category
    }

    // MARK: clean

    private func cleanDb(_ name: String, sql: String, _ categoryData: PVPrivacyCategoryData?) -> Bool {
        guard let categoryData, categoryData.selectedSubItemNum > 0 else { return true }
        guard let path = profileFile(name) else { return false }
        guard let db = PVSQLiteDatabase(path: path) else { return false }
        NSLog("firefox db 打开成功")
        return cleanData(by: db, executeSql: sql, at: categoryData)
    }

    override func cleanCookieData(_ categoryData: PVPrivacyCategoryData?) -> Bool {
        cleanDb("cookies.sqlite", sql: "delete from moz_cookies where baseDomain = ?", categoryData)
    }

    override func cleanBrowserHistory(_ categoryData: PVPrivacyCategoryData?) -> Bool {
        cleanDb("places.sqlite", sql: "delete from moz_historyvisits where moz_historyvisits.place_id in ( select v.place_id from moz_historyvisits v inner join moz_places u on(u.id==v.place_id) where u.url = ? )", categoryData)
    }

    override func cleanDownloadHistory(_ categoryData: PVPrivacyCategoryData?) -> Bool {
        cleanDb("places.sqlite", sql: "delete from moz_annos where place_id in ( select place_id from moz_annos where  content = ? )", categoryData)
    }

    override func cleanAutoFillForm(_ categoryData: PVPrivacyCategoryData?) -> Bool {
        cleanDb("formhistory.sqlite", sql: "delete from moz_formhistory where value = ?", categoryData)
    }

    override func cleanSavedPasswords(_ categoryData: PVPrivacyCategoryData?) -> Bool {
        guard let categoryData, categoryData.selectedSubItemNum > 0 else { return true }
        guard let path = profileFile("logins.json"), let data = FileManager.default.contents(atPath: path),
              var root = (try? JSONSerialization.jsonObject(with: data, options: [.mutableContainers])) as? [String: Any],
              let logins = root["logins"] as? [Any] else { return false }

        let selected = Set((categoryData.subItems ?? []).compactMap { item -> String? in
            guard let item = item as? PVPrivacyItemData, item.state == .on else { return nil }
            return item.itemName
        })
        let kept = logins.filter { login in
            guard let dict = login as? [String: Any], let hostname = dict["hostname"] as? String else { return true }
            return !selected.contains(hostname)
        }
        guard kept.count != logins.count else { return true }
        root["logins"] = kept
        guard let output = try? JSONSerialization.data(withJSONObject: root) else { return false }
        return (try? output.write(to: URL(fileURLWithPath: path), options: .atomic)) != nil
    }

    override func cleanSessions(_ categoryData: PVPrivacyCategoryData?) -> Bool {
        guard let categoryData, categoryData.selectedSubItemNum > 0 else { return true }
        return cleanPrivacyFileArray(categoryData.subItems)
    }
}

// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

// Port of ChromePrivacyDataManager and its Chromium-based subclasses
// (Chromium, Microsoft Edge / Beta / Dev / Canary, Opera, QQBrowser).

class PVChromeManager: PVBaseBrowserManager {
    private let dataPath: String?

    /// Port of +sharedManagerWithDataPath: (a fresh manager per profile path instead of a
    /// shared one whose path is swapped).
    init(dataPath: String?) {
        self.dataPath = dataPath
        super.init()
    }

    override init() {
        dataPath = nil
        super.init()
    }

    override func browserDefaultPath() -> String? { dataPath }

    override func browserDefaultType() -> PVAppType { .chrome }

    private static var chromeDataPath: String {
        userHomeDirectory() + "/Library/Application Support/Google/Chrome"
    }

    /// ~/Library/Application Support/Google/Chrome/Default
    static func chromeDataDefaultPath() -> String {
        (chromeDataPath as NSString).appendingPathComponent("Default")
    }

    /// chrome 可以开启多用户模式. 不一定有 Default 目录. 相反可能含有 Profile 1 等类似的目录.
    static func browserDataPathArray() -> [String] {
        let fileManager = FileManager.default
        // default 目录(不一定存在) 即使不存在, 也要生成数据(防止安装了 Chrome 浏览器但没有任何一条数据的情况)
        var paths = [chromeDataDefaultPath()]

        let url = URL(fileURLWithPath: chromeDataPath)
        let subDirs = (try? fileManager.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey],
                                                             options: [.skipsHiddenFiles, .skipsPackageDescendants, .skipsSubdirectoryDescendants])) ?? []
        for subDir in subDirs {
            guard (try? subDir.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else { continue }
            guard subDir.relativeString.contains("Profile") else { continue }
            var isDirectory: ObjCBool = false
            if fileManager.fileExists(atPath: subDir.appendingPathComponent("History").path, isDirectory: &isDirectory), !isDirectory.boolValue {
                paths.append(subDir.path)
            }
        }
        return paths
    }

    /// 可能为空
    static func tryGetAccountName(byPath path: String?) -> String? {
        guard let path else { return nil }
        let preferencePath = (path as NSString).appendingPathComponent("Preferences")
        guard let data = FileManager.default.contents(atPath: preferencePath) else { return nil }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let profile = object["profile"] as? [String: Any] else { return nil }
        return profile["name"] as? String
    }

    private func profileFile(_ name: String) -> String? {
        browserDefaultPath().map { $0 + "/" + name }
    }

    private func openDefaultDb(_ name: String) -> PVSQLiteDatabase? {
        guard let path = profileFile(name) else { return nil }
        NSLog("chrome db path is %@", path)
        return PVSQLiteDatabase(path: path)
    }

    // MARK: scan

    override func downloadHistory(running: Bool) -> PVPrivacyCategoryData? {
        let category = PVPrivacyCategoryData(.downloadHistory)
        guard let path = profileFile("History") else { return category }
        _ = withReadableDB(path, running: running) { db in
            var downloads: [PVBasePrivacyData] = []
            db.query("SELECT target_path FROM downloads") { row in
                if let key = row.string("target_path") {
                    downloads.append(PVPrivacyItemData(name: key, count: 1))
                }
            }
            category.subItems = downloads
        }
        return category
    }

    override func cookies(running: Bool) -> PVPrivacyCategoryData? {
        let category = PVPrivacyCategoryData(.cookie)
        guard let path = profileFile("Cookies") else { return category }
        _ = withReadableDB(path, running: running) { db in
            var cookies: [PVBasePrivacyData] = []
            db.query("SELECT host_key,count(name) as count_name FROM cookies group by host_key") { row in
                cookies.append(PVPrivacyItemData(name: row.string("host_key"), count: row.int("count_name")))
            }
            category.subItems = cookies
        }
        return category
    }

    override func history(running: Bool) -> PVPrivacyCategoryData? {
        let category = PVPrivacyCategoryData(.browserHistory)
        guard let path = profileFile("History") else { return category }
        _ = withReadableDB(path, running: running) { db in
            var items: [PVBasePrivacyData] = []
            db.query("SELECT urls.url as browser_url ,count(visits.url) as count_url FROM urls, visits WHERE urls.id==visits.url group by visits.url order by urls.last_visit_time desc") { row in
                items.append(PVPrivacyItemData(name: row.string("browser_url"), count: row.int("count_url")))
            }
            category.subItems = items
        }
        return category
    }

    override func localStorage(running: Bool) -> PVPrivacyCategoryData? {
        let category = PVPrivacyCategoryData(.localStorage)
        category.subItems = privacyItemArray(byPath: profileFile("Local Storage"), fileLevel: 3, scanApp: false, includeDir: false)
        return category
    }

    override func sessionStorage(running: Bool) -> PVPrivacyCategoryData? {
        let category = PVPrivacyCategoryData(.session)
        var array: [PVBasePrivacyData] = []
        for name in ["Current Session", "Last Session", "Session Storage"] {
            if let path = profileFile(name), let item = itemData(byPath: path) { array.append(item) }
        }
        category.subItems = array
        return category
    }

    override func savedPassword(running: Bool) -> PVPrivacyCategoryData? {
        let category = PVPrivacyCategoryData(.savePassword)
        guard let path = profileFile("Login Data") else { return category }
        _ = withReadableDB(path, running: running) { db in
            var saved: [PVBasePrivacyData] = []
            db.query("select origin_url from logins") { row in
                if let key = row.string("origin_url") {
                    saved.append(PVPrivacyItemData(name: key, count: 1))
                }
            }
            category.subItems = saved
        }
        return category
    }

    // MARK: clean

    override func cleanSessions(_ categoryData: PVPrivacyCategoryData?) -> Bool {
        guard let categoryData, categoryData.selectedSubItemNum != 0 else { return true }
        return cleanPrivacyFileArray(categoryData.subItems)
    }

    // MARK 谨慎删除 localStorage 下面的文件. chrome 插件保存的数据 保存在这里!
    override func cleanLocalStorage(_ categoryData: PVPrivacyCategoryData?) -> Bool {
        guard let categoryData, categoryData.selectedSubItemNum != 0 else { return true }
        return cleanPrivacyFileArray(categoryData.subItems)
    }

    override func cleanSavedPasswords(_ categoryData: PVPrivacyCategoryData?) -> Bool {
        guard let categoryData, categoryData.selectedSubItemNum != 0 else { return true }
        guard let db = openDefaultDb("Login Data") else {
            NSLog("chrome save password db open failed")
            return false
        }
        return cleanData(by: db, executeSql: "delete from logins where origin_url = ?", at: categoryData)
    }

    override func cleanCookieData(_ categoryData: PVPrivacyCategoryData?) -> Bool {
        guard let categoryData, categoryData.selectedSubItemNum != 0 else { return true }
        guard let db = openDefaultDb("Cookies") else { return false }
        cleanData(by: db, executeSql: "delete from cookies where host_key = ?", at: categoryData)
        return true
    }

    override func cleanDownloadHistory(_ categoryData: PVPrivacyCategoryData?) -> Bool {
        guard let categoryData, categoryData.selectedSubItemNum != 0 else { return true }
        guard let db = openDefaultDb("History") else { return false }
        return cleanData(by: db, executeSql: "delete from downloads where target_path = ?", at: categoryData)
    }

    override func cleanBrowserHistory(_ categoryData: PVPrivacyCategoryData?) -> Bool {
        guard let categoryData, categoryData.selectedSubItemNum != 0 else { return true }
        guard let db = openDefaultDb("History") else { return false }
        let sql = "delete from visits where visits.id in ( select v.id from visits v inner join urls u on(u.id==v.url) where u.url = ? )"
        return cleanData(by: db, executeSql: sql, at: categoryData)
    }
}

/// Port of ChromiumPrivacyDataManager.
final class PVChromiumManager: PVChromeManager {
    override func browserDefaultPath() -> String? { userHomeDirectory() + "/Library/Application Support/Chromium/Default" }
    override func browserDefaultType() -> PVAppType { .chromium }
}

/// Port of MicrosoftEdgePrivacyDataManager.
final class PVMicrosoftEdgeManager: PVChromeManager {
    override func browserDefaultPath() -> String? { userHomeDirectory() + "/Library/Application Support/Microsoft Edge/Default" }
    override func browserDefaultType() -> PVAppType { .microsoftEdge }
}

/// Port of MicrosoftEdgeBetaPrivacyDataManager.
final class PVMicrosoftEdgeBetaManager: PVChromeManager {
    override func browserDefaultPath() -> String? { userHomeDirectory() + "/Library/Application Support/Microsoft Edge Beta/Default" }
    override func browserDefaultType() -> PVAppType { .microsoftEdgeBeta }
}

/// Port of MicrosoftEdgeDevPrivacyDataManager.
final class PVMicrosoftEdgeDevManager: PVChromeManager {
    override func browserDefaultPath() -> String? { userHomeDirectory() + "/Library/Application Support/Microsoft Edge Dev/Default" }
    override func browserDefaultType() -> PVAppType { .microsoftEdgeDev }
}

/// Port of MicrosoftEdgeCanaryPrivacyDataManager.
final class PVMicrosoftEdgeCanaryManager: PVChromeManager {
    override func browserDefaultPath() -> String? { userHomeDirectory() + "/Library/Application Support/Microsoft Edge Canary/Default" }
    override func browserDefaultType() -> PVAppType { .microsoftEdgeCanary }
}

/// Port of OperaPrivacyDataManager.
final class PVOperaManager: PVChromeManager {
    override func browserDefaultPath() -> String? { userHomeDirectory() + "/Library/Application Support/com.operasoftware.Opera" }
    override func browserDefaultType() -> PVAppType { .opera }
}

/// Port of QQBrowserPrivacyDataManager.
final class PVQQBrowserManager: PVChromeManager {
    override func browserDefaultPath() -> String? { userHomeDirectory() + "/Library/Application Support/QQBrowser2/Default" }
    override func browserDefaultType() -> PVAppType { .qqBrowser }
}

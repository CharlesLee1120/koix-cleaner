// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import Darwin

// Port of BaseBrowserPrivacyDataManager, including its path safety checks.

private func PVIsSystemPathAlias(_ prefix: String) -> Bool {
    prefix == "/tmp" || prefix == "/var" || prefix == "/etc"
}

/// Port of KXPrivacyPathHasUnsafeSymlink: rejects a path when any component (other than the
/// /tmp, /var, /etc aliases) is a symlink.
func PVPathHasUnsafeSymlink(_ path: String?) -> Bool {
    guard let path, !path.isEmpty else { return true }
    let standardized = (path as NSString).standardizingPath
    if standardized.isEmpty || !standardized.hasPrefix("/") || standardized == "/" { return true }

    var prefix = ""
    for part in (standardized as NSString).pathComponents {
        if part == "/" {
            prefix = "/"
            continue
        }
        prefix = prefix == "/" ? "/" + part : prefix + "/" + part
        var st = stat()
        if lstat(prefix, &st) != 0 {
            // 路径不存在时提前返回「没有不安全 symlink」是安全的：后续枚举 / 删除会拦。
            if errno == ENOENT || errno == ENOTDIR { return false }
            NSLog("[security] privacy lstat failed for %@ errno=%d", prefix, errno)
            return true
        }
        if (st.st_mode & S_IFMT) == S_IFLNK && !PVIsSystemPathAlias(prefix) {
            NSLog("[security] privacy reject symlink component: %@", prefix)
            return true
        }
    }
    return false
}

/// Port of KXPrivacyContainmentKey.
func PVContainmentKey(_ path: String?) -> String? {
    guard let path, !path.isEmpty else { return nil }
    var s = (path as NSString).standardizingPath
    if s.isEmpty || !s.hasPrefix("/") { return nil }
    for alias in ["/tmp", "/var", "/etc"] where s == alias || s.hasPrefix(alias + "/") {
        s = "/private" + s
        break
    }
    if s.count > 1 && s.hasSuffix("/") { s.removeLast() }
    return s
}

/// Port of KXPrivacyPathKeyStaysUnderVenueKey.
func PVPathKeyStaysUnderVenueKey(_ pathKey: String?, _ venueKey: String?) -> Bool {
    guard let pathKey, let venueKey, !pathKey.isEmpty, !venueKey.isEmpty else { return false }
    return pathKey == venueKey || pathKey.hasPrefix(venueKey + "/")
}

func PVPathStaysUnderVenue(_ path: String?, _ venue: String?) -> Bool {
    PVPathKeyStaysUnderVenueKey(PVContainmentKey(path), PVContainmentKey(venue))
}

class PVBaseBrowserManager {
    /// Set by PVPrivacyDataManager while cleaning: collects paths the user cannot delete,
    /// so they can be removed with one administrator prompt at the end.
    weak var cleanSession: PVPrivacyDataManager?

    init() {}

    func browserDefaultPath() -> String? {
        fatalError("sub class need rewrite this method")
    }

    func browserDefaultType() -> PVAppType {
        fatalError("method getBrowserDefaultType need implement at sub class")
    }

    func browserData(manager: PVPrivacyDataManager, running isRunning: Bool, processRate: Double, processStart startValue: Double) -> PVPrivacyAppData {
        let itemProcess = (1.0 / 7.0) * processRate
        var start = startValue
        let appType = browserDefaultType()
        let appName = appType.appName

        func report(_ suffix: String) {
            manager.delegate?.scanProcess(start + itemProcess, text: appName + suffix)
            start += itemProcess
        }

        let cookie = cookies(running: isRunning)
        report("/Cookie")
        let download = downloadHistory(running: isRunning)
        report("/Download History")
        let browserHistory = history(running: isRunning)
        report("/Browser History")
        let savedPasswords = savedPassword(running: isRunning)
        report("/Saved Passwords")
        let local = localStorage(running: isRunning)
        report("/Local Storage")
        let session = sessionStorage(running: isRunning)
        report("/Session")
        let autofill = autofillForm(running: isRunning)
        manager.delegate?.scanProcess(start + itemProcess, text: appName + "/Autofill Form")

        let appData = PVPrivacyAppData()
        appData.appType = appType
        appData.appName = appName
        appData.dataPath = browserDefaultPath()
        appData.subItems = [cookie, browserHistory, download, savedPasswords, local, session, autofill].compactMap { $0 }
        return appData
    }

    @discardableResult
    func cleanBrowserData(manager: PVPrivacyDataManager, data appData: PVPrivacyAppData?, processRate: Double, processStart startValue: Double) -> Bool {
        guard let appData, appData.selectedSubItemNum != 0 else { return true }
        if appData.appType != browserDefaultType() {
            NSLog("not  app ,can't process clean")
            return false
        }
        cleanSession = manager
        defer { cleanSession = nil }

        var processStart = startValue
        let categories = appData.subItems ?? []
        let itemProcess = processRate / Double(categories.count)
        var success = true
        let appName = browserDefaultType().appName

        for case let category as PVPrivacyCategoryData in categories {
            let progressText: String
            switch category.categoryType {
            case .cookie:
                progressText = appName + "/Cookie"
                success = cleanCookieData(category) && success
            case .browserHistory:
                progressText = appName + "/Browser History"
                success = cleanBrowserHistory(category) && success
            case .downloadHistory:
                progressText = appName + "/Download History"
                success = cleanDownloadHistory(category) && success
            case .savePassword:
                progressText = appName + "/Saved Passwords"
                success = cleanSavedPasswords(category) && success
            case .session:
                progressText = appName + "/Session"
                success = cleanSessions(category) && success
            case .localStorage:
                progressText = appName + "/Local Storage"
                success = cleanLocalStorage(category) && success
            case .autofill:
                progressText = appName + "/Autofill Form"
                success = cleanAutoFillForm(category) && success
            }
            processStart += itemProcess
            manager.delegate?.scanProcess(itemProcess + processStart, text: progressText)
        }
        return success
    }

    // MARK: scan, overridden per browser

    func cookies(running: Bool) -> PVPrivacyCategoryData? { nil }
    func autofillForm(running: Bool) -> PVPrivacyCategoryData? { nil }
    func downloadHistory(running: Bool) -> PVPrivacyCategoryData? { nil }
    func sessionStorage(running: Bool) -> PVPrivacyCategoryData? { nil }
    func savedPassword(running: Bool) -> PVPrivacyCategoryData? { nil }
    func history(running: Bool) -> PVPrivacyCategoryData? { nil }
    func localStorage(running: Bool) -> PVPrivacyCategoryData? { nil }

    // MARK: clean, overridden per browser

    func cleanCookieData(_ categoryData: PVPrivacyCategoryData?) -> Bool { true }
    func cleanBrowserHistory(_ categoryData: PVPrivacyCategoryData?) -> Bool { true }
    func cleanDownloadHistory(_ categoryData: PVPrivacyCategoryData?) -> Bool { true }
    func cleanSavedPasswords(_ categoryData: PVPrivacyCategoryData?) -> Bool { true }
    func cleanSessions(_ categoryData: PVPrivacyCategoryData?) -> Bool { true }
    func cleanLocalStorage(_ categoryData: PVPrivacyCategoryData?) -> Bool { true }
    func cleanAutoFillForm(_ categoryData: PVPrivacyCategoryData?) -> Bool { true }

    // MARK: helpers

    /// Port of -cleanDataBy:executeSql:at: — runs `sql` once per checked item, binding its name.
    @discardableResult
    func cleanData(by db: PVSQLiteDatabase, executeSql sql: String, at categoryData: PVPrivacyCategoryData) -> Bool {
        var cleanNum = 0
        db.beginTransaction()
        for case let item as PVPrivacyItemData in categoryData.subItems ?? [] {
            // The original used `break` here, which stopped at the first unchecked row and left
            // later checked rows untouched; skipping unchecked rows cleans exactly the selection.
            guard item.state == .on else { continue }
            if db.executeUpdate(sql, [item.itemName]) {
                cleanNum += item.totalSubNum
            } else {
                NSLog("Error %d: %@", db.lastErrorCode, db.lastErrorMessage)
            }
        }
        db.commit()
        db.close()
        NSLog("clean success %ld items", cleanNum)
        return true
    }

    /// Port of -getPrivacyItemArrayByPath:fileLevel:scanApp:includeDir:.
    /// level: 文件系统递归的深度, -1 递归到最后一层
    func privacyItemArray(byPath path: String?, fileLevel level: Int, scanApp: Bool, includeDir includeDirectory: Bool) -> [PVBasePrivacyData] {
        guard let path, !path.isEmpty, !PVPathHasUnsafeSymlink(path) else {
            NSLog("[security] privacy skip enum root: %@", path ?? "nil")
            return []
        }
        let venueKey = PVContainmentKey(path)
        let fileManager = FileManager.default
        let url = URL(fileURLWithPath: path)
        let options: FileManager.DirectoryEnumerationOptions = scanApp ? .skipsPackageDescendants : []
        guard let enumerator = fileManager.enumerator(at: url, includingPropertiesForKeys: [.isAliasFileKey, .isDirectoryKey],
                                                      options: options, errorHandler: nil) else { return [] }
        var array: [PVBasePrivacyData] = []
        for case let itemURL as URL in enumerator {
            let values = try? itemURL.resourceValues(forKeys: [.isAliasFileKey, .isDirectoryKey])
            if values?.isAliasFile == true { continue }
            if level != -1 && enumerator.level == level { enumerator.skipDescendants() }

            let itemPath = itemURL.path
            if PVPathHasUnsafeSymlink(itemPath) || !PVPathKeyStaysUnderVenueKey(PVContainmentKey(itemPath), venueKey) {
                continue
            }
            // 只有可以删除的 在显示在 LocalStorage 中.
            let isDeletable = fileManager.isDeletableFile(atPath: itemPath)
            guard let isDirectory = values?.isDirectory else { continue }
            if isDirectory && !includeDirectory && !isDeletable { continue }

            let item = PVPrivacyFileItemData()
            item.isDirectory = isDirectory
            item.itemName = fileName(byPath: itemPath)
            item.path = itemPath
            item.totalSubNum = 1
            array.append(item)
        }
        return array
    }

    /// Port of -cleanPrivacyFileArray:. Files the user cannot delete are handed to the admin
    /// prompt (the original's root daemon removal), still only inside this browser's data folder.
    func cleanPrivacyFileArray(_ array: [PVBasePrivacyData]?) -> Bool {
        guard let array else { return true }
        let fileManager = FileManager.default
        var successNum = 0
        var needDealNum = 0
        let venue = browserDefaultPath()
        let venueKey = PVContainmentKey(venue)
        var privileged: [String] = []

        for case let item as PVPrivacyFileItemData in array {
            guard let itemPath = item.path, item.state == .on else { continue }
            needDealNum += 1
            if PVPathHasUnsafeSymlink(itemPath) || !PVPathKeyStaysUnderVenueKey(PVContainmentKey(itemPath), venueKey) {
                NSLog("[security] privacy skip clean outside venue: %@", itemPath)
                continue
            }
            // 浏览器的 local storage 可能无法删除 (权限是-rw-------@)
            if fileManager.isDeletableFile(atPath: itemPath) {
                do {
                    try fileManager.removeItem(atPath: itemPath)
                    successNum += 1
                } catch {
                    NSLog("Error removing file at path: %@, error is %@", itemPath, error.localizedDescription)
                }
            } else {
                privileged.append(itemPath)
            }
        }

        if !privileged.isEmpty {
            if let cleanSession, let venue {
                cleanSession.addPrivilegedRemoval(privileged, venue: venue)
                successNum += privileged.count
            } else if PVPrivilegedRemove(privileged, venue: venue) {
                successNum += privileged.count
            }
        }
        return successNum == needDealNum
    }

    /// Port of -getItemDataByPath:.
    func itemData(byPath path: String) -> PVPrivacyFileItemData? {
        guard !path.isEmpty, !PVPathHasUnsafeSymlink(path), PVPathStaysUnderVenue(path, browserDefaultPath()) else { return nil }
        var st = stat()
        guard lstat(path, &st) == 0 else { return nil }
        let item = PVPrivacyFileItemData()
        item.totalSubNum = 1
        item.itemName = fileName(byPath: path)
        item.path = path
        item.isDirectory = (st.st_mode & S_IFMT) == S_IFDIR
        return item
    }

    /// Port of -getReadableDBByPath:running:. When the browser is running the database is copied
    /// to `koix_back_<name>` next to it and the copy is read. The block gets the open database;
    /// it is closed afterwards and the copy removed.
    func withReadableDB(_ defaultDbPath: String, running: Bool, _ body: (PVSQLiteDatabase) -> Void) -> Bool {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: defaultDbPath) else { return false }

        let folder = (defaultDbPath as NSString).deletingLastPathComponent
        let backDBPath = (folder as NSString).appendingPathComponent("koix_back_" + (defaultDbPath as NSString).lastPathComponent)

        var useBackDb = false
        if running {
            useBackDb = true
            if fileManager.fileExists(atPath: backDBPath) {
                do { try fileManager.removeItem(atPath: backDBPath) } catch {
                    useBackDb = false
                    NSLog("remove back path: %@ failed, error : %@", backDBPath, error.localizedDescription)
                }
            }
            if fileManager.isReadableFile(atPath: defaultDbPath) {
                do { try fileManager.copyItem(atPath: defaultDbPath, toPath: backDBPath) } catch {
                    useBackDb = false
                    NSLog("copy db %@ to  %@ failed, error : %@", defaultDbPath, backDBPath, error.localizedDescription)
                }
            }
        }

        let path = useBackDb ? backDBPath : defaultDbPath
        NSLog("getReadableDBByPath db path is %@", path)
        defer {
            if useBackDb {
                for suffix in ["", "-wal", "-shm", "-journal"] { try? fileManager.removeItem(atPath: backDBPath + suffix) }
            }
        }
        guard let db = PVSQLiteDatabase(path: path) else { return false }
        body(db)
        db.close()
        return true
    }

    func fileName(byPath filepath: String) -> String {
        filepath.components(separatedBy: "/").last ?? filepath
    }

    static func userHomeDirectory() -> String {
        FileManager.default.homeDirectoryForCurrentUser.path
    }

    func userHomeDirectory() -> String { Self.userHomeDirectory() }
}

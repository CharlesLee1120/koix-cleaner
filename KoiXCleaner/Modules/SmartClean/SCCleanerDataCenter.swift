// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import SQLite3

/// Port of the CleanStatus enum of KXCleanerDataCenter.
enum SCCleanStatus {
    case first, mainPage, scanProgress, scanResult, scanNoResult, cleanProgress, cleanResult
}

/// CleanSubcateSelectStatus: remembered check state of a sub item or action.
enum SCSubcateSelectStatus: Int {
    case noSet = 0, select, deselect
}

/// CleanResultType of the clean_result table.
enum SCCleanResultType: Int {
    case scan = 1, remove
}

/// Port of libcleaner/data/KXCleanerDataCenter (+KXCleanPatch): the shared scan state and the
/// KoiXClean.db database that remembers the user's selections.
/// Shared across GCD queues by design (as in the original); not checked by the compiler.
final class SCCleanerDataCenter: @unchecked Sendable {
    static let shared = SCCleanerDataCenter()

    // MARK: State used by the dashboard

    /// getCurrentCleanerStatus
    var status: SCCleanStatus = .first
    /// progressValues, 0...1.
    var progressValue: Double = 0
    var totalSize: UInt64 = 0
    var totalSelectSize: UInt64 = 0
    /// Bytes left while cleaning.
    var cleanLeftSize: UInt64 = 0

    // MARK: Other state

    var isBigPage = false
    var isScanning = false
    var isCleanning = false
    var startScanTime = 0
    var startCleanTime = 0
    var sysSelectSize: UInt64 = 0
    var appSelectSize: UInt64 = 0
    var intSelectSize: UInt64 = 0
    var scanFileNumss = 0
    var scanTimess: Double = 0
    var authStatus: KXFullDiskAuthorationStatus = .notDetermined
    /// Pending selection changes (sub item / action id → status) until the user agrees to keep them.
    private(set) var subcateStatusArr: [(id: String, status: SCSubcateSelectStatus)] = []
    private(set) var m_subCategoryDict: [String: SCCategorySubItem] = [:]
    private var categoryArr: [SCCategoryItem] = []
    private let dbLock = NSRecursiveLock()

    private init() {
        copyDbToMonitorContainers()
        createCleanTable()
        createCleanerStatusTable()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            self.resetDownloadSelectStatus()
            self.resetSketchCacheSelectStatus()
        }
    }

    // MARK: Database

    private var applicationSupportPath: String {
        let fm = FileManager.default
        let bundleId = Bundle.main.bundleIdentifier ?? KXConstants.mainBundleID
        let dir = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(bundleId, isDirectory: true)
        if !fm.fileExists(atPath: dir.path) {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: false)
        }
        return dir.path
    }

    private var dbPath: String { (applicationSupportPath as NSString).appendingPathComponent("KoiXClean.db") }

    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private enum SQLValue {
        case text(String)
        case int(Int64)
    }

    /// Opens the database, runs `body`, closes it (like the original FMDB usage).
    private func withDB<T>(_ body: (OpaquePointer) -> T) -> T? {
        dbLock.lock()
        defer { dbLock.unlock() }
        var db: OpaquePointer?
        guard sqlite3_open(dbPath, &db) == SQLITE_OK, let db else {
            NSLog("open failed")
            if let db { sqlite3_close(db) }
            return nil
        }
        sqlite3_busy_timeout(db, 3000)
        defer { sqlite3_close(db) }
        return body(db)
    }

    @discardableResult
    private func execute(_ db: OpaquePointer, _ sql: String, _ args: [SQLValue] = []) -> Bool {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
        defer { sqlite3_finalize(stmt) }
        bind(stmt, args)
        let rc = sqlite3_step(stmt)
        return rc == SQLITE_DONE || rc == SQLITE_ROW
    }

    private func bind(_ stmt: OpaquePointer?, _ args: [SQLValue]) {
        for (i, arg) in args.enumerated() {
            switch arg {
            case .text(let s): sqlite3_bind_text(stmt, Int32(i + 1), s, -1, Self.transient)
            case .int(let v): sqlite3_bind_int64(stmt, Int32(i + 1), v)
            }
        }
    }

    private func transaction(_ sql: String, _ args: [SQLValue] = []) {
        let ok = withDB { db -> Bool in
            sqlite3_exec(db, "BEGIN", nil, nil, nil)
            let result = execute(db, sql, args)
            sqlite3_exec(db, "COMMIT", nil, nil, nil)
            return result
        }
        if ok != true { NSLog("db statement failed: %@", sql) }
    }

    private func createCleanTable() {
        transaction("create table if not exists clean_result ( result_id INTEGER primary key AUTOINCREMENT, total_size UNSIGNED BIG INT NOT NULL, sys_size UNSIGNED BIG INT NOT NULL,  app_size UNSIGNED BIG INT NOT NULL, int_size UNSIGNED BIG INT NOT NULL, clean_type TINYINT not null, file_num UNSIGNED BIG INT not null, oprate_time UNSIGNED BIG INT not null,  createTime UNSIGNED BIG INT not null)")
    }

    /// Table remembering the last selection of each sub item / action.
    func createCleanerStatusTable() {
        transaction("create table if not exists clean_status (status_id INTEGER primary key AUTOINCREMENT,  subcate_id varchar(20) not null,  status integer not null)")
    }

    /// The status bar app reads a copy of the database.
    private func copyDbToMonitorContainers() {
        guard Bundle.main.bundleIdentifier == KXConstants.mainBundleID else { return }
        let fm = FileManager.default
        let src = dbPath
        guard fm.fileExists(atPath: src) else { return }
        let dst = ("~/Library/Application Support/\(KXConstants.monitorBundleID)/KoiXClean.db" as NSString).standardizingPath
        if fm.fileExists(atPath: dst) { try? fm.removeItem(atPath: dst) }
        do {
            try fm.copyItem(atPath: src, toPath: dst)
        } catch {
            NSLog("copyFailed error = %@", "\(error)")
        }
    }

    func addCleanRecord(totalSize: UInt64, sysSize: UInt64, appSize: UInt64, intSize: UInt64, cleanType: SCCleanResultType,
                        fileNum: Int, oprateTime: Int) {
        createCleanTable()
        let createTime = Int64(Date().timeIntervalSince1970)
        transaction("insert into clean_result (total_size, sys_size, app_size, int_size, clean_type, file_num, oprate_time, createTime) values (?, ?, ?, ?, ?, ?, ?, ?)",
                    [.int(Int64(clamping: totalSize)), .int(Int64(clamping: sysSize)), .int(Int64(clamping: appSize)),
                     .int(Int64(clamping: intSize)), .int(Int64(cleanType.rawValue)), .int(Int64(fileNum)),
                     .int(Int64(oprateTime)), .int(createTime)])
    }

    /// Inserts the default status of every sub item and action that has none yet.
    func addRecordIfNotExist(_ cateItem: SCCategoryItem) {
        for sub in cateItem.m_categorySubItemArray {
            if getSubcateSelectStatus(sub.subCategoryID) == .noSet {
                addNewRecord(sub.subCategoryID, recommend: sub.recommend)
            }
            // NOTE (original): the second level is stored too.
            for action in sub.m_actionItemArray where getSubcateSelectStatus(action.actionID) == .noSet {
                addNewRecord(action.actionID, recommend: action.recommend)
            }
        }
    }

    private func addNewRecord(_ subcateId: String?, recommend: Bool) {
        guard let subcateId else { return }
        transaction("insert into clean_status (subcate_id, status) values (?, ?)", [.text(subcateId), .int(recommend ? 1 : 2)])
    }

    func changeSubcate(_ subCateId: String?, selectStatus: SCSubcateSelectStatus) {
        guard let subCateId else { return }
        transaction("update clean_status set status = ? where subcate_id = ?", [.int(Int64(selectStatus.rawValue)), .text(subCateId)])
    }

    func getSubcateSelectStatus(_ subCateId: String?) -> SCSubcateSelectStatus {
        guard let subCateId else { return .noSet }
        let value = withDB { db -> Int32 in
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, "select status from clean_status where subcate_id = ?", -1, &stmt, nil) == SQLITE_OK else { return 0 }
            defer { sqlite3_finalize(stmt) }
            bind(stmt, [.text(subCateId)])
            var status: Int32 = 0
            while sqlite3_step(stmt) == SQLITE_ROW { status = sqlite3_column_int(stmt, 0) }
            return status
        } ?? 0
        return SCSubcateSelectStatus(rawValue: Int(value)) ?? .noSet
    }

    /// Whether the pending selection differs from the stored one.
    func needTipUserSaveSubcateStatus() -> Bool {
        for entry in subcateStatusArr where entry.status != .noSet {
            if entry.status != getSubcateSelectStatus(entry.id) { return true }
        }
        return false
    }

    func addSubcateStatusToDatabase(_ subCateId: String?, selectStatus: SCSubcateSelectStatus) {
        guard let subCateId else { return }
        if let index = subcateStatusArr.lastIndex(where: { $0.id == subCateId && $0.status != .noSet }) {
            if subcateStatusArr[index].status == selectStatus { return }
            subcateStatusArr.remove(at: index)
        }
        subcateStatusArr.append((subCateId, selectStatus))
    }

    func getSubcateStatus(_ subCateId: String) -> SCSubcateSelectStatus {
        subcateStatusArr.last { $0.id == subCateId && $0.status != .noSet }?.status ?? .noSet
    }

    func removeAllItemInSubCateArr() {
        subcateStatusArr.removeAll()
    }

    /// Writes the pending selection and refreshes the monitor's copy.
    func storeSubcateArrToDb() {
        for entry in subcateStatusArr { changeSubcate(entry.id, selectStatus: entry.status) }
        copyDbToMonitorContainers()
    }

    // MARK: KXCleanPatch

    private var bundleVersion: String { Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "" }

    /// Builds ≥ 1015 reset the remembered "Downloads" selection once.
    private func resetDownloadSelectStatus() {
        let key = "kxClean_resetDownloadSelectStatus_key"
        guard (bundleVersion as NSString).compare("1015") != .orderedAscending, !UserDefaults.standard.bool(forKey: key) else { return }
        changeSubcate("1007", selectStatus: .noSet)
        UserDefaults.standard.set(true, forKey: key)
    }

    /// Builds ≥ 1023 reset the remembered Sketch cache selection once.
    private func resetSketchCacheSelectStatus() {
        let key = "kxClean_resetSketchCacheSelectStatus_key"
        guard (bundleVersion as NSString).compare("1023") != .orderedAscending, !UserDefaults.standard.bool(forKey: key) else { return }
        changeSubcate("21021", selectStatus: .noSet)
        changeSubcate("com.bohemiancoding.sketch3.appstore1", selectStatus: .noSet)
        UserDefaults.standard.set(true, forKey: key)
    }

    // MARK: Categories

    /// Recomputes `totalSelectSize` from the check states.
    func refreshTotalSelectSize() {
        totalSelectSize = categoryArr.reduce(0) { $0 + $1.resultSelectedFileSize() }
    }

    func setCategoryArray(_ categories: [SCCategoryItem]) {
        categoryArr = categories
        for category in categories {
            for sub in category.m_categorySubItemArray {
                if let id = sub.subCategoryID { m_subCategoryDict[id] = sub }
            }
        }
    }

    func getCategoryArray() -> [SCCategoryItem] { categoryArr }

    /// Drops auto-adapted apps (category 2) whose scan found nothing.
    func removeSoftAdaptSubItemSizeIsZero() {
        for category in categoryArr where (category.categoryID as NSString?)?.integerValue == 2 {
            category.m_categorySubItemArray = category.m_categorySubItemArray.filter { $0.resultFileSize() != 0 || $0.bundleId == nil }
        }
    }
}

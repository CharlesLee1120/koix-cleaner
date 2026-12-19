// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

enum UNSortType: Int {
    case name = 0, size, lastUsedDate
}

/// Port of KXLocalAppListManager: finds installed apps, merges copies sharing a bundle ID,
/// scans their leftovers concurrently and keeps the list for the Uninstaller.
/// Thread safety is by hand (`scanLock` / `listLock`), as in the original.
final class UNLocalAppListManager: @unchecked Sendable {
    static let shared = UNLocalAppListManager()

    static let scanTypeAll = 1
    static let scanTypeIncrease = 2
    /// A full rescan is forced after one day.
    private static let reScanThreshold: TimeInterval = 24 * 60 * 60

    private let scanLock = NSRecursiveLock()
    private let listLock = NSLock()
    private var list: [UNLocalApp] = []
    private var scanCount = 0
    private var fullScanTime: TimeInterval = 0
    private var isStopScaning = false
    private let scanPaths: [String] = ["/Applications", UNPath.expand("~/Applications"), UNPath.expand("~/Downloads"),
                                       UNPath.expand("~/Desktop"), UNPath.expand("~/Documents")]

    private init() {
        NotificationCenter.default.addObserver(self, selector: #selector(onAppDeleteProgress(_:)), name: UNUninstallNotice.deleteProgress, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(onScanProgress(_:)), name: UNUninstallNotice.scanProgress, object: nil)
    }

    var appsList: [UNLocalApp] {
        get { listLock.lock(); defer { listLock.unlock() }; return list }
        set { listLock.lock(); list = newValue; listLock.unlock() }
    }

    /// Set when the window closes so running scans stop. Trash leftovers use their own scan type.
    var stopScaning: Bool {
        get { isStopScaning }
        set {
            isStopScaning = newValue
            UNPkgUninstallManager.clearAfterFinish()
        }
    }

    var isNeedFullScanBecauseOvertime: Bool {
        Date().timeIntervalSince1970 - fullScanTime > Self.reScanThreshold
    }

    func scanAllAppsItemAsync(_ sortType: UNSortType, ascending: Bool) {
        isStopScaning = false
        DispatchQueue.global().async { self.fullScan(sortType, ascending: ascending) }
    }

    private func fullScan(_ sortType: UNSortType, ascending: Bool) {
        scanLock.lock(); defer { scanLock.unlock() }
        fullScanTime = Date().timeIntervalSince1970
        appsList = mergeAppsByBundleId(enumLocalAppsWithPath())
        _ = appsListSorted(by: sortType, ascending: ascending)
        scanCount = 0
        scanItems(appsList, scanType: Self.scanTypeAll)
    }

    /// Returns true when the list is already complete; otherwise new apps are being scanned.
    @discardableResult
    func fastScan(_ sortType: UNSortType, ascending: Bool) -> Bool {
        isStopScaning = false
        scanLock.lock(); defer { scanLock.unlock() }
        let raw = enumLocalAppsWithPath()
        let (deleted, added) = compare(appsList, to: raw)
        var apps = appsList.filter { app in !deleted.contains { $0 === app } }
        apps += added
        appsList = mergeAppsByBundleId(apps)
        let unscanned = appsList.filter { !$0.isScanComplete }
        _ = appsListSorted(by: unscanned.isEmpty ? sortType : .name, ascending: ascending)
        if unscanned.isEmpty { return true }
        scanCount = 0
        scanItems(unscanned, scanType: Self.scanTypeIncrease)
        return false
    }

    private func scanItems(_ items: [UNLocalApp], scanType: Int) {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: UNUninstallNotice.listChanged, object: self,
                                            userInfo: [UNUninstallNotice.keyListChangedReason: UNUninstallNotice.reasonScanInit])
        }
        // Read once instead of per app.
        let loginItems = UNLoginItemManager.getAllValidLoginItems()
        UNPkgUninstallManager.searchAllPkgList()
        UNUninstallXMLParseManager.shared.startParseXML()
        let count = items.count
        DispatchQueue.concurrentPerform(iterations: count) { index in
            autoreleasepool {
                if self.isStopScaning { return }
                let app = items[index]
                app.setAllSystemLoginItems(loginItems)
                app.scanFileItems(.uninstall)
                guard app.isScanComplete else { return }
                let info: [String: Any] = [UNUninstallNotice.keyScanProgressCurObject: app,
                                           UNUninstallNotice.keyScanProgressTotal: count,
                                           UNUninstallNotice.keyScanType: scanType]
                DispatchQueue.main.async {
                    NotificationCenter.default.post(name: UNUninstallNotice.scanProgress, object: self, userInfo: info)
                }
            }
        }
    }

    func enumLocalAppsWithPath() -> [UNLocalApp] {
        let fromSystem = getAppsFromSystem()
        var paths = fromSystem
        for path in getAppsByEnumDir() where !fromSystem.contains(path) { paths.append(path) }
        let fm = FileManager.default
        return paths.filter { fm.fileExists(atPath: $0) }.map { UNLocalApp(path: $0) }
    }

    /// Copies sharing bundle ID *and* trust level are shown as one entry (see UNUninstallMergeKey).
    private func mergeAppsByBundleId(_ apps: [UNLocalApp]) -> [UNLocalApp] {
        var merged: [String: UNLocalApp] = [:]
        var order: [String] = []
        var result: [UNLocalApp] = []
        for app in apps {
            guard let bundleID = app.bundleID else {
                result.append(app)
                continue
            }
            let key = UNUninstallMergeKey(bundleID, app.bundlePath)
            if let existing = merged[key] {
                if !existing.isScanComplete && !app.isScanComplete {
                    existing.simpleMerge(app)
                } else if existing.isScanComplete && app.isScanComplete {
                    existing.bothScanCompleteMerge(app)
                } else {
                    existing.resetScanStateMerge(app)
                }
            } else {
                merged[key] = app.copy()
                order.append(key)
            }
        }
        result += order.compactMap { merged[$0] }
        return result
    }

    func appsListSorted(by sortType: UNSortType, ascending: Bool) -> [UNLocalApp] {
        let sorted = appsList.sorted { a, b in
            var result = a.showName.localizedCompare(b.showName)
            switch sortType {
            case .size:
                let x = a.totalSize, y = b.totalSize
                if x > y { result = .orderedDescending }
                if x < y { result = .orderedAscending }
            case .lastUsedDate:
                if let x = a.lastUsedDate, let y = b.lastUsedDate { result = x.compare(y) }
                else if a.lastUsedDate != nil { result = .orderedDescending }
                else if b.lastUsedDate != nil { result = .orderedAscending }
            case .name:
                break
            }
            return ascending ? result == .orderedAscending : result == .orderedDescending
        }
        appsList = sorted
        return sorted
    }

    private func compare(_ apps: [UNLocalApp], to raw: [UNLocalApp]) -> (deleted: [UNLocalApp], added: [UNLocalApp]) {
        var deleted: [UNLocalApp] = []
        var remaining = raw
        for left in apps {
            let same = remaining.filter { sameApp(left, $0) }
            if same.isEmpty {
                deleted.append(left)
            } else {
                remaining.removeAll { r in same.contains { $0 === r } }
            }
        }
        return (deleted, remaining)
    }

    private func sameApp(_ scanned: UNLocalApp, _ raw: UNLocalApp) -> Bool {
        if scanned.bundlePath == raw.bundlePath { return true }
        return scanned.otherSameBundleApps?.contains { $0.bundlePath == raw.bundlePath } ?? false
    }

    func uninstall(_ app: UNLocalApp) {
        app.delSelectedItem()
    }

    @objc private func onScanProgress(_ note: Notification) {
        guard let total = note.userInfo?[UNUninstallNotice.keyScanProgressTotal] as? Int else { return }
        scanCount += 1
        if scanCount == total {
            NotificationCenter.default.post(name: UNUninstallNotice.listChanged, object: self,
                                            userInfo: [UNUninstallNotice.keyListChangedReason: UNUninstallNotice.reasonScanEnd])
        }
    }

    @objc private func onAppDeleteProgress(_ note: Notification) {
        guard let app = note.object as? UNLocalApp, note.userInfo?[UNUninstallNotice.keyIsDelFinished] as? Bool == true else { return }
        var reason = UNUninstallNotice.reasonPartialDel
        // The .app itself is gone: drop the entry.
        if app.isBundleItemDelected {
            reason = UNUninstallNotice.reasonDel
            appsList = appsList.filter { $0 !== app }
        }
        // UNLocalApp is shared across the scan threads by design (as in the original).
        nonisolated(unsafe) let deletedApp = app
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: UNUninstallNotice.listChanged, object: self, userInfo: [
                UNUninstallNotice.keyListChangedReason: reason,
                UNUninstallNotice.keyDelItem: deletedApp,
            ])
        }
    }

    // MARK: Finding apps

    private typealias CopyAllApplicationURLs = @convention(c) (UnsafeMutablePointer<Unmanaged<CFArray>?>) -> OSStatus

    /// Launch Services' private `_LSCopyAllApplicationURLs`, filtered like the directory walk.
    private func getAppsFromSystem() -> [String] {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_LSCopyAllApplicationURLs") else { return [] }
        let copyAll = unsafeBitCast(symbol, to: CopyAllApplicationURLs.self)
        var unmanaged: Unmanaged<CFArray>?
        _ = copyAll(&unmanaged)
        guard let urls = unmanaged?.takeRetainedValue() as? [URL] else { return [] }
        var result: [String] = []
        for url in urls {
            var path = url.path
            while path.count > 1 && path.hasSuffix("/") { path.removeLast() }
            if fileValid(path) && bundleValid(path) { result.append(path) }
        }
        return result
    }

    private func getAppsByEnumDir() -> [String] {
        var results: [String] = []
        for path in scanPaths { scanApp(path, &results, depth: 0) }
        return results
    }

    private func scanApp(_ start: String, _ results: inout [String], depth: Int) {
        guard depth <= 3 else { return }
        var path = start
        var st = stat()
        guard lstat(path, &st) == 0 else { return }
        if (st.st_mode & S_IFMT) == S_IFLNK {
            // Skip links pointing inside the scanned folders (scanned anyway).
            guard let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: path) else { return }
            if scanPaths.contains(where: { destination.hasPrefix($0) }) { return }
            path = destination
        } else if (st.st_mode & S_IFMT) != S_IFDIR {
            return
        }
        if NSWorkspace.shared.isFilePackage(atPath: path) {
            if UNPath.ext(path).lowercased() == "app", fileValid(path), bundleValid(path) { results.append(path) }
        } else {
            for child in (try? FileManager.default.contentsOfDirectory(atPath: path)) ?? [] {
                scanApp(UNPath.join(path, child), &results, depth: depth + 1)
            }
        }
    }

    private func fileValid(_ filePath: String) -> Bool {
        guard FileManager.default.fileExists(atPath: filePath) else { return false }
        let home = NSHomeDirectory()
        // Only the user's home and /Applications (SogouInput is the exception).
        if !filePath.hasPrefix(home) && !filePath.hasPrefix("/Applications/") {
            return filePath.contains("SogouInput.app")
        }
        if filePath.hasPrefix(home + "/.Trash/") { return false }
        if filePath.hasPrefix(home + "/Library/") { return false }
        if filePath.hasPrefix(home + "/Applications/CrossOver/") { return false }
        if filePath.range(of: "/build/", options: .caseInsensitive) != nil { return false }
        if filePath.range(of: "\\/Applications \\(Parallels\\)\\/", options: .regularExpression) != nil { return false }
        // node_modules apps are project dependencies.
        if filePath.contains("node_modules") { return false }
        // Apps nested in another package.
        var parent = UNPath.deletingLast(filePath)
        while (parent as NSString).pathComponents.count > 2 {
            if !UNPath.ext(parent).isEmpty && NSWorkspace.shared.isFilePackage(atPath: parent) { return false }
            parent = UNPath.deletingLast(parent)
        }
        return UNPath.ext(filePath).lowercased() == "app"
    }

    private func bundleValid(_ bundlePath: String) -> Bool {
        let id = Bundle(path: bundlePath)?.bundleIdentifier ?? ""
        if id == "com.apple.TransporterApp" { return true }
        // Apple apps are skipped, except Keynote and Numbers.
        if id.hasPrefix("com.apple") {
            return id.hasPrefix("com.apple.iWork.Keynote") || id.hasPrefix("com.apple.iWork.Numbers")
        }
        if id.hasPrefix("org.koix.cleaner.lite") || id.hasPrefix("org.koix.cleaner.group") { return true }
        if id.hasPrefix("org.koix.cleaner") { return false }
        if id.hasPrefix("com.codeweavers.CrossOverHelper") { return false }
        if id.hasPrefix("com.vmware.proxyApp") { return false }
        if id.hasPrefix("com.parallels.ApplicationGroupBridge") || id.hasPrefix("com.parallels.winapp") { return false }
        return true
    }
}

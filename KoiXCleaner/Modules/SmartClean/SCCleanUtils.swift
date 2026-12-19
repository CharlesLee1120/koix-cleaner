// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import Security

private func SCStat(_ path: String) -> stat? {
    var st = stat()
    return stat(path, &st) == 0 ? st : nil
}

private func SCLStat(_ path: String) -> stat? {
    var st = stat()
    return lstat(path, &st) == 0 ? st : nil
}

// MARK: - KXFileAttributesTool

enum SCFileAttributesTool {
    private static let physicalBlock: UInt64 = 512
    private static let timeout: TimeInterval = 10

    /// Folder size via Spotlight first, then a full walk (10 s limit outside the Xcode folders).
    static func caluactionSize(_ path: String, isStopped: ((String) -> Bool)?, diskMode: Bool) -> UInt64 {
        guard FileManager.default.fileExists(atPath: path) else { return 0 }
        var fileSize: UInt64 = 0
        if let st = SCLStat(path) {
            if (st.st_mode & S_IFMT) == S_IFDIR {
                if let item = NSMetadataItem(url: URL(fileURLWithPath: path)),
                   let size = item.value(forAttribute: "kMDItemPhysicalSize") as? NSNumber {
                    fileSize = size.uint64Value
                }
                if fileSize == 0 {
                    fileSize = fastFolderSize(path, isStopped: isStopped, diskMode: diskMode)
                }
            } else if diskMode && st.st_blocks != 0 {
                fileSize += UInt64(st.st_blocks) * 512
            } else {
                fileSize += UInt64(max(0, st.st_size))
            }
        }
        return fileSize
    }

    private static let timeoutQueue = DispatchQueue(label: "org.koix.cleaner.smartclean.fileSize")

    private static func fastFolderSize(_ path: String, isStopped: ((String) -> Bool)?, diskMode: Bool) -> UInt64 {
        // A one-way timeout flag: set once by the timer queue, polled by the scan (a stale read
        // only costs one more file).
        final class Flag: @unchecked Sendable { var value = false }
        let timeoutFlag = Flag()
        if !isContainedInTimeoutWhitelist(path) {
            timeoutQueue.asyncAfter(deadline: .now() + timeout) { timeoutFlag.value = true }
        }
        guard let enumerator = FileManager.default.enumerator(at: URL(fileURLWithPath: path),
                                                              includingPropertiesForKeys: nil,
                                                              options: [], errorHandler: nil) else { return 0 }
        var total: UInt64 = 0
        var scanCount = 0
        for case let url as URL in enumerator {
            let stop: Bool = autoreleasepool {
                let resultPath = url.path
                guard let st = SCLStat(resultPath) else { return false }
                let type = st.st_mode & S_IFMT
                if type == S_IFLNK || type == S_IFDIR {
                    if !diskMode { total += UInt64(max(0, st.st_size)) }
                    return false
                }
                scanCount += 1
                if scanCount > 100 {
                    if let isStopped, isStopped(resultPath) { return true }
                    scanCount = 0
                }
                total += diskMode ? UInt64(st.st_blocks) * physicalBlock : UInt64(max(0, st.st_size))
                return timeoutFlag.value
            }
            if stop { break }
        }
        return total
    }

    static func isHiddenItemForPath(_ path: String) -> Bool {
        if (path as NSString).lastPathComponent.hasPrefix(".") { return true }
        guard let st = SCStat(path) else { return false }
        return (st.st_flags & UInt32(UF_HIDDEN)) != 0
    }

    private static let regexLock = NSLock()
    private nonisolated(unsafe) static var predicates: [String: NSPredicate] = [:]
    private nonisolated(unsafe) static var invalidPatterns: Set<String> = []

    /// Whole-string ICU regex match (`SELF MATCHES`), false for invalid patterns.
    static func assertRegex(_ regexString: String?, matchStr str: String?) -> Bool {
        guard let regexString, let str else { return false }
        regexLock.lock()
        var predicate = predicates[regexString]
        let invalid = invalidPatterns.contains(regexString)
        regexLock.unlock()
        if invalid { return false }
        if predicate == nil {
            guard (try? NSRegularExpression(pattern: regexString, options: [])) != nil else {
                NSLog("invalid regexstring: %@", regexString)
                regexLock.lock()
                invalidPatterns.insert(regexString)
                regexLock.unlock()
                return false
            }
            let created = NSPredicate(format: "SELF MATCHES %@", regexString)
            regexLock.lock()
            predicates[regexString] = created
            regexLock.unlock()
            predicate = created
        }
        return predicate?.evaluate(with: str) ?? false
    }

    private static let whitelistPaths: [String] = [NSHomeDirectory() + "/Library/Developer/CoreSimulator"]
    private static let whitelistRegex: [String] = [
        "/Library/Developer/CoreSimulator/Volumes/(.+)/Library/Developer/CoreSimulator/Profiles/Runtimes/(.+)",
        "/Library/Developer/CoreSimulator/Profiles/Runtimes/(.+)",
        NSHomeDirectory() + "/Library/Developer/Xcode/DerivedData/(.+)",
    ]

    private static func isContainedInTimeoutWhitelist(_ path: String) -> Bool {
        if whitelistPaths.contains(path) { return true }
        return whitelistRegex.contains { assertRegex($0, matchStr: path) }
    }
}

// MARK: - KXScanFileSizeCacheManager

final class SCScanFileSizeCacheManager {
    nonisolated(unsafe) static let manager = SCScanFileSizeCacheManager()
    private var dict: [String: UInt64]?
    private var rwlock = pthread_rwlock_t()

    private init() { pthread_rwlock_init(&rwlock, nil) }

    func start() {
        pthread_rwlock_wrlock(&rwlock)
        dict = [:]
        pthread_rwlock_unlock(&rwlock)
    }

    func end() {
        pthread_rwlock_wrlock(&rwlock)
        dict = nil
        pthread_rwlock_unlock(&rwlock)
    }

    func cachedFileSize(_ path: String) -> UInt64? {
        pthread_rwlock_rdlock(&rwlock)
        defer { pthread_rwlock_unlock(&rwlock) }
        return dict?[path]
    }

    func cacheFile(_ path: String, size: UInt64) {
        pthread_rwlock_wrlock(&rwlock)
        if dict != nil { dict?[path] = size }
        pthread_rwlock_unlock(&rwlock)
    }
}

// MARK: - KXCleanUtils

enum SCWeChatLocalCacheType {
    case none, old, v4, both
}

enum SCCleanUtils {
    static func caluactionSize(_ path: String) -> UInt64 {
        let manager = SCScanFileSizeCacheManager.manager
        if let cached = manager.cachedFileSize(path) { return cached }
        let size = SCFileAttributesTool.caluactionSize(path, isStopped: { _ in
            SCCleanManager.shared.isStopScan()
        }, diskMode: true)
        manager.cacheFile(path, size: size)
        return size
    }

    static func createTime(_ filePath: String) -> TimeInterval {
        guard let st = SCStat(filePath) else { return -1 }
        return TimeInterval(st.st_birthtimespec.tv_sec)
    }

    static func lastModificateionTime(_ filePath: String) -> TimeInterval {
        guard let st = SCStat(filePath) else { return -1 }
        return TimeInterval(st.st_mtimespec.tv_sec)
    }

    static func lastAccessTime(_ filePath: String) -> TimeInterval {
        guard FileManager.default.fileExists(atPath: filePath), let st = SCLStat(filePath) else { return 0 }
        return TimeInterval(st.st_atimespec.tv_sec)
    }

    static func assertRegex(_ regexString: String?, matchStr str: String?) -> Bool {
        SCFileAttributesTool.assertRegex(regexString, matchStr: str)
    }

    static func isHiddenItemForPath(_ path: String) -> Bool {
        SCFileAttributesTool.isHiddenItemForPath(path)
    }

    private static func fileSize(_ path: String) -> Int64 {
        guard let st = SCStat(path) else { return -1 }
        return Int64(st.st_size)
    }

    /// Empty directory or empty file (the original checked the directory itself for every
    /// child, which is kept as is).
    static func isEmptyDirectory(_ path: String, filterHiddenItem hiddenItem: Bool) -> Bool {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir) else { return true }
        if isDir.boolValue {
            let enumerator = FileManager.default.enumerator(at: URL(fileURLWithPath: path), includingPropertiesForKeys: nil,
                                                            options: [.skipsPackageDescendants, .skipsHiddenFiles],
                                                            errorHandler: nil)
            while enumerator?.nextObject() != nil {
                if !hiddenItem && isHiddenItemForPath(path) { continue }
                if fileSize(path) > 0 { return false }
            }
        } else if fileSize(path) > 0 {
            return false
        }
        return true
    }

    static func isBinarySignCode(_ executablePath: String) -> Bool {
        var code: SecStaticCode?
        let status = SecStaticCodeCreateWithPath(URL(fileURLWithPath: executablePath) as CFURL, [], &code)
        guard let code, status == errSecSuccess else { return false }
        var requirement: SecRequirement?
        let reqStatus = SecCodeCopyDesignatedRequirement(code, [], &requirement)
        return requirement != nil && reqStatus == errSecSuccess
    }

    private static func isSystemPathAlias(_ prefix: String) -> Bool {
        prefix == "/tmp" || prefix == "/var" || prefix == "/etc"
    }

    /// YES when any component (other than the /tmp, /var, /etc aliases) is a symlink.
    static func pathHasUnsafeSymlinkComponent(_ path: String) -> Bool {
        if path.isEmpty { return true }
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
                let err = errno
                if err == ENOENT || err == ENOTDIR { return false }
                NSLog("[security] lstat failed for %@ errno=%d", prefix, err)
                return true
            }
            if (st.st_mode & S_IFMT) == S_IFLNK && !isSystemPathAlias(prefix) {
                NSLog("[security] reject symlink component: %@", prefix)
                return true
            }
        }
        return false
    }

    static func containmentKeyForPath(_ path: String?) -> String? {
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

    private static func pathKey(_ pathKey: String?, staysUnderVenueKey venueKey: String?) -> Bool {
        guard let pathKey, let venueKey, !pathKey.isEmpty, !venueKey.isEmpty else { return false }
        if pathKey == venueKey { return true }
        return pathKey.hasPrefix(venueKey + "/")
    }

    static func path(_ path: String, staysUnderVenue venue: String) -> Bool {
        pathKey(containmentKeyForPath(path), staysUnderVenueKey: containmentKeyForPath(venue))
    }

    static func path(_ path: String, staysUnderVenueKey venueKey: String?) -> Bool {
        pathKey(containmentKeyForPath(path), staysUnderVenueKey: venueKey)
    }

    static func pathExistsWithoutFollowing(_ path: String?) -> Bool {
        guard let path, !path.isEmpty else { return false }
        return SCLStat(path) != nil
    }

    /// Skip KoiX Cleaner's own logs and caches.
    static func isKoiXCleanerFile(_ path: String) -> Bool {
        let fileName = (path as NSString).lastPathComponent
        if path.contains("/.Trash") { return false }
        if fileName == "org.koix.cleaner" || fileName == "org.koix.cleaner.monitor" || fileName == "org.koix.cleaner.lite" {
            return true
        }
        for prefix in ["KoiX Cleaner", "KoiXMonitor", "KoiXDaemon", "KoiX Cleaner Lite"] where fileName.hasPrefix(prefix) {
            return true
        }
        return false
    }

    static func checkURLFileType(_ pathURL: URL, typeKey: URLResourceKey) -> Bool {
        // The original tested `absoluteString` (a file:// URL) for a pipe, which never matches.
        if let st = SCStat(pathURL.absoluteString), (st.st_mode & S_IFMT) == S_IFIFO { return false }
        let values = try? pathURL.resourceValues(forKeys: [typeKey])
        return (values?.allValues[typeKey] as? Bool) ?? false
    }

    /// Enumerates `path`; returns false when the block asked to stop.
    @discardableResult
    static func contentPathAtPath(_ path: String, options: FileManager.DirectoryEnumerationOptions, level: Int32,
                                  propertiesKey keys: [URLResourceKey], block: (URL) -> Bool) -> Bool {
        guard let enumerator = FileManager.default.enumerator(at: URL(fileURLWithPath: path), includingPropertiesForKeys: keys,
                                                              options: options, errorHandler: nil) else { return true }
        for case let pathURL as URL in enumerator {
            if checkURLFileType(pathURL, typeKey: .isAliasFileKey) { continue }
            if level != -1 && enumerator.level == Int(level) { enumerator.skipDescendants() }
            if block(pathURL) { return false }
        }
        return true
    }

    private static let cacheLock = NSLock()
    private nonisolated(unsafe) static var cachePathDict: [String: [String]]?

    static func setScanCacheResult(_ dict: [String: [String]]) {
        cacheLock.lock()
        if cachePathDict == nil { cachePathDict = [:] }
        cachePathDict?.merge(dict) { _, new in new }
        cacheLock.unlock()
    }

    static func cacheResultWithPath(_ path: String) -> [String]? {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return cachePathDict?[path]
    }

    static func cleanScanCacheResult() {
        cacheLock.lock()
        cachePathDict = nil
        cacheLock.unlock()
    }

    static func processDirTruncatePath(_ path: String) -> [String]? {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else { return nil }
        var result: [String] = []
        if let enumerator = FileManager.default.enumerator(at: URL(fileURLWithPath: path), includingPropertiesForKeys: [.isDirectoryKey],
                                                           options: [], errorHandler: nil) {
            for case let url as URL in enumerator {
                if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true { continue }
                result.append(url.path)
            }
        }
        return result
    }

    private static let weChatContainer = "~/Library/Containers/com.tencent.xinWeChat/Data/"

    static func getUserLocalWeChatCachesType() -> SCWeChatLocalCacheType {
        func exists(_ relative: String) -> Bool {
            FileManager.default.fileExists(atPath: ((weChatContainer + relative) as NSString).expandingTildeInPath)
        }
        let hasCaches = exists("Library/Preferences/com.tencent.xinWeChat.plist") || exists("Library/Caches/Matrix/AppReboot/AppReboot.dat")
        let hasV3 = exists("Library/Caches/com.tencent.xinWeChat/Cache.db")
            || exists("Library/HTTPStorages/com.tencent.xinWeChat/httpstorages.sqlite")
        let hasV4 = exists("Documents/app_data/lock/lock.ini") || exists("Documents/xwechat_files/all_users/config/global_config.crc")
        if !hasCaches { return .none }
        if hasV3 && hasV4 { return .both }
        return hasV4 ? .v4 : .old
    }

    static func isWeChat4FromPath(_ path: String) -> Bool {
        (path as NSString).expandingTildeInPath.contains("/Library/Containers/com.tencent.xinWeChat/Data/Documents/xwechat_files")
    }

    static func isCurrentUserInstalledWeChat4() -> Bool {
        guard let bundle = Bundle(identifier: "com.tencent.xinWeChat") else { return false }
        let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let parts = version.components(separatedBy: ".")
        if parts.count < 3 { return false }
        return (parts[0] as NSString).integerValue >= 4
    }
}

// MARK: - KXCleanPathAllowlist

/// Scan/clean path allowlist: prefixes exported from the built-in rules plus the user's
/// home and the user's SystemTempDir root.
enum SCCleanPathAllowlist {
    private static let lock = NSLock()
    private nonisolated(unsafe) static var prefixes: [String] = []
    private nonisolated(unsafe) static var home: String?
    private nonisolated(unsafe) static var tempRoot: String?
    private nonisolated(unsafe) static var droppedParents: Set<String> = []
    private nonisolated(unsafe) static var loggedEmptyAllowlist = false
    private static let maxDroppedParentLogs = 20

    static func canonicalPath(_ path: String?) -> String? {
        guard let path, !path.isEmpty else { return nil }
        let expanded = (path as NSString).expandingTildeInPath
        let standardized = (expanded as NSString).standardizingPath
        var resolved = (standardized as NSString).resolvingSymlinksInPath
        if resolved.count > 1 && resolved.hasSuffix("/") { resolved.removeLast() }
        return resolved
    }

    private static func currentHome() -> String? {
        var home = String.getUserHomePath()
        if home.isEmpty { home = NSHomeDirectory() }
        return canonicalPath(home)
    }

    private static func systemTempDirRoot() -> String? {
        let parent = (NSTemporaryDirectory() as NSString).deletingLastPathComponent
        return canonicalPath((parent as NSString).appendingPathComponent("C"))
    }

    private static func isUnderPrefix(_ path: String, _ prefix: String) -> Bool {
        if path.isEmpty || prefix.isEmpty { return false }
        if path == prefix { return true }
        return path.hasPrefix(prefix.hasSuffix("/") ? prefix : prefix + "/")
    }

    private static func shouldKeepExportedPrefix(_ canonical: String, home: String?) -> Bool {
        if canonical.isEmpty { return false }
        if canonical == "/Users/Shared" || canonical.hasPrefix("/Users/Shared/") { return false }
        if canonical == "/Users" || canonical == "/Users/" { return false }
        if canonical.hasPrefix("/Users/") {
            guard let home, !home.isEmpty else { return false }
            return isUnderPrefix(canonical, home)
        }
        return true
    }

    private static func literalPrefixFromAbsValue(_ value: String?) -> String? {
        guard var cut = value, !cut.isEmpty else { return nil }
        if let range = cut.range(of: "(") { cut = String(cut[..<range.lowerBound]) }
        return canonicalPath(cut)
    }

    static func rebuild(fromCategoryDict categoryDict: [String: SCCategoryItem]) {
        let home = currentHome()
        let tempRoot = systemTempDirRoot()
        var list: [String] = []
        var seen: Set<String> = []
        func add(_ prefix: String?) {
            guard let prefix, !prefix.isEmpty, !seen.contains(prefix) else { return }
            guard shouldKeepExportedPrefix(prefix, home: home) else { return }
            seen.insert(prefix)
            list.append(prefix)
        }
        add(home)
        add(tempRoot)
        for category in categoryDict.values {
            for sub in category.m_categorySubItemArray {
                for action in sub.m_actionItemArray {
                    for pathItem in action.pathItemArray {
                        if pathItem.type == SCXMLKey.special && pathItem.value == SCXMLKey.temp {
                            add(tempRoot)
                            continue
                        }
                        guard pathItem.type == SCXMLKey.abs else { continue }
                        add(literalPrefixFromAbsValue(pathItem.value))
                    }
                }
            }
        }
        lock.lock()
        self.home = home
        self.tempRoot = tempRoot
        prefixes = list
        droppedParents = []
        loggedEmptyAllowlist = false
        lock.unlock()
        NSLog("KoiX Cleaner path allowlist prefixes = %lu home = %@ temp = %@", list.count, home ?? "", tempRoot ?? "")
        if categoryDict.isEmpty { NSLog("ERROR KoiX Cleaner path allowlist rebuilt from empty category dict") }
        if list.isEmpty { NSLog("ERROR KoiX Cleaner path allowlist EMPTY after rebuild, all abs paths will be rejected") }
    }

    static var homePrefix: String? {
        lock.lock()
        defer { lock.unlock() }
        return home
    }

    static var systemTempDirRootPrefix: String? {
        lock.lock()
        defer { lock.unlock() }
        return tempRoot
    }

    /// Relative values always pass; absolute paths must be under home, the temp root or an
    /// exported rule prefix.
    static func isAbsolutePathAllowed(_ path: String?) -> Bool {
        guard let path, !path.isEmpty, path.hasPrefix("/") else { return true }
        guard let canonical = canonicalPath(path), !canonical.isEmpty else { return false }
        lock.lock()
        let list = prefixes
        lock.unlock()
        if list.isEmpty {
            logEmptyAllowlistOnce()
            return false
        }
        return list.contains { isUnderPrefix(canonical, $0) }
    }

    private static func logEmptyAllowlistOnce() {
        lock.lock()
        let logged = loggedEmptyAllowlist
        loggedEmptyAllowlist = true
        lock.unlock()
        if !logged {
            NSLog("ERROR KoiX Cleaner path allowlist empty, reject all abs paths (rebuildFromCategoryDict not called or failed)")
        }
    }

    static func logRejectedScanPath(_ path: String) {
        if path.isEmpty { return }
        lock.lock()
        let empty = prefixes.isEmpty
        lock.unlock()
        if empty {
            logEmptyAllowlistOnce()
            return
        }
        var parent = (path as NSString).deletingLastPathComponent
        if parent.isEmpty { parent = path }
        lock.lock()
        var shouldLog = false
        if !droppedParents.contains(parent) && droppedParents.count < maxDroppedParentLogs {
            droppedParents.insert(parent)
            shouldLog = true
        }
        let count = droppedParents.count
        lock.unlock()
        if shouldLog {
            NSLog("KoiX Cleaner drop abs path not in allowlist parent = %@ sample = %@", parent, path)
            if count == maxDroppedParentLogs { NSLog("KoiX Cleaner drop abs path log capped at %lu parents", maxDroppedParentLogs) }
        }
    }

    private static func collectDisallowedPaths(_ item: SCResultItem, blocked: inout [String], seen: inout Set<String>, size: inout UInt64) {
        var itemHasBlocked = false
        for path in item.resultPath() where path.hasPrefix("/") && !isAbsolutePathAllowed(path) {
            itemHasBlocked = true
            let canonical = canonicalPath(path) ?? path
            if !seen.contains(canonical) {
                seen.insert(canonical)
                blocked.append(canonical)
            }
        }
        if itemHasBlocked { size += item.resultFileSize() }
        for sub in item.subResults { collectDisallowedPaths(sub, blocked: &blocked, seen: &seen, size: &size) }
    }

    static func resultItemHasDisallowedAbsolutePath(_ item: SCResultItem) -> Bool {
        if item.resultPath().contains(where: { $0.hasPrefix("/") && !isAbsolutePathAllowed($0) }) { return true }
        return item.subResults.contains { resultItemHasDisallowedAbsolutePath($0) }
    }

    /// Absolute result paths outside the allowlist and the size of the items holding them.
    static func disallowedAbsolutePaths(inResultDict resultDict: [String: [String: [SCResultItem]]]) -> (paths: [String], size: UInt64) {
        var blocked: [String] = []
        var seen: Set<String> = []
        var size: UInt64 = 0
        for subDict in resultDict.values {
            for array in subDict.values {
                for item in array { collectDisallowedPaths(item, blocked: &blocked, seen: &seen, size: &size) }
            }
        }
        return (blocked, size)
    }
}

// MARK: - KXDataCenter (cleaner keys only)

/// Stores smart cleaning preferences.
enum SCDataCenter {
    private static let saveKey = "KoiXCleanerConfiguration"
    private static let lock = NSLock()

    static func object(forKey key: String) -> Any? {
        lock.lock()
        defer { lock.unlock() }
        return (UserDefaults.standard.dictionary(forKey: saveKey))?[key]
    }

    static func setObject(_ value: Any?, forKey key: String) {
        lock.lock()
        var info = UserDefaults.standard.dictionary(forKey: saveKey) ?? [:]
        info[key] = value
        UserDefaults.standard.set(info, forKey: saveKey)
        lock.unlock()
    }
}

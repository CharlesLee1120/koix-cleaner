// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

// Ports of KXCleanerManager/KXCleanManager, KXRemoveManager and KXCleanerUtils.

/// Port of KXCleanManagerDelegate (all callbacks arrive on the main queue).
/// Every callback is made on the main queue.
@MainActor
protocol SCCleanManagerDelegate: AnyObject {
    func scanCategoryStart(_ item: SCCategoryItem)
    func scanSubCategoryDidStart(_ subItem: SCCategorySubItem)
    func scanSubCategoryDidEnd(_ subItem: SCCategorySubItem)
    func scanCategoryDidEnd(_ item: SCCategoryItem)
    func scanCategoryAllDidEnd(_ num: Int64)

    func cleanCategoryStart(_ categoryItem: SCCategoryItem?)
    func cleanCategoryEnd(_ categoryItem: SCCategoryItem?)
    func cleanProgressInfo(_ value: Float, item: SCCategoryItem?, path: String?, totalSize: UInt64)
    func cleanSubCategoryStart(_ subCategoryItem: SCCategorySubItem?)
    func cleanSubCategoryEnd(_ subCategoryItem: SCCategorySubItem?)
    func cleanFileNums(_ cleanFileNums: Int)
    func cleanResultDidEnd(_ totalSize: UInt64, leftSize: UInt64, notCleaned: [String])
    func cleanDidCancel()
}

extension Notification.Name {
    /// kKXCleanXMLItemParseEnd: object is the sorted [SCCategoryItem] or nil on failure.
    static let scCleanXMLItemParseEnd = Notification.Name("SCCleanXMLItemParseEnd")
}

// MARK: - KXCleanManager

/// Shared across GCD queues by design (as in the original); not checked by the compiler.
final class SCCleanManager: SCScanCategoryDelegate, @unchecked Sendable {
    static let shared = SCCleanManager()

    private let scanCategory = SCScanCategory()
    private let removeManager = SCRemoveManager()
    private let lock = NSRecursiveLock()
    private var categoryDictOrigin: [String: SCCategoryItem]?
    private var categoryDict: [String: SCCategoryItem] = [:]
    private var subCategoryDict: [String: SCCategorySubItem] = [:]
    private var scanCategoryStack: [String] = []
    private var curCategoryItem: SCCategoryItem?
    private var curScanCategoryArray: [SCCategoryItem] = []
    private var errLoopCount = 0
    private var stopScanFlag = false
    private weak var delegate: SCCleanManagerDelegate?
    /// File Move candidates (WeChat/QQ/WeCom media); their size was reported to the old result page.
    private let fileMoveArr: Set<String> = ["200013", "200014", "200015", "200017", "200024", "200025", "200026",
                                            "200034", "200035", "200036", "200037"]
    private var fileMoveTotalNum: Int64 = 0

    private init() {
        scanCategory.delegate = self
        removeManager.manager = self
        parseCleanXMLItem()
    }

    private static func sortedCategories(_ dict: [String: SCCategoryItem]) -> [SCCategoryItem] {
        dict.values.sorted { ($0.categoryID ?? "").compare($1.categoryID ?? "", options: .numeric) == .orderedAscending }
    }

    /// Fresh copies of the parsed categories for the next scan (posts the parse-end notification).
    func parseCleanXMLItem() {
        lock.lock()
        if let origin = categoryDictOrigin {
            var copies: [String: SCCategoryItem] = [:]
            for (key, item) in origin { copies[key] = item.copyItem() }
            categoryDict = copies
            lock.unlock()
            NotificationCenter.default.post(name: .scCleanXMLItemParseEnd, object: Self.sortedCategories(copies))
            return
        }
        lock.unlock()
        let parseManager = SCXMLParseManager.shared
        if !parseManager.startParaseXML(true) {
            if errLoopCount < 3 {
                errLoopCount += 1
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    DispatchQueue.global().async { self.parseCleanXMLItem() }
                }
            }
            NotificationCenter.default.post(name: .scCleanXMLItemParseEnd, object: nil)
            return
        }
        errLoopCount = 0
        let origin = parseManager.categoryItemDict()
        checkIfUserDidInstalledWechat4(origin)
        var copies: [String: SCCategoryItem] = [:]
        for (key, item) in origin { copies[key] = item.copyItem() }
        lock.lock()
        categoryDictOrigin = origin
        categoryDict = copies
        lock.unlock()
        NotificationCenter.default.post(name: .scCleanXMLItemParseEnd, object: Self.sortedCategories(copies))
    }

    /// WeChat 4 stores voice files elsewhere; product asked to hide that action then.
    private func checkIfUserDidInstalledWechat4(_ dict: [String: SCCategoryItem]) {
        guard SCCleanUtils.isCurrentUserInstalledWeChat4() else { return }
        guard let app = dict.values.first(where: { ($0.categoryID as NSString?)?.integerValue == 2 }) else { return }
        guard let weChat = app.m_categorySubItemArray.first(where: { ($0.subCategoryID as NSString?)?.integerValue == 20002 }) else { return }
        weChat.m_actionItemArray = weChat.m_actionItemArray.filter { ($0.actionID as NSString?)?.integerValue != 200027 }
    }

    // MARK: Scan

    /// Restores the remembered selection and starts scanning `array` (called off the main thread).
    func customStartScan(_ delegate: SCCleanManagerDelegate?, array: [SCCategoryItem]?) {
        let parseManager = SCXMLParseManager.shared
        lock.lock()
        let categories = categoryDict
        lock.unlock()
        let dataCenter = SCCleanerDataCenter.shared
        for categoryItem in categories.values {
            dataCenter.addRecordIfNotExist(categoryItem)
            categoryItem.state = .mixed
            if Thread.isMainThread {
                dataCenter.removeAllItemInSubCateArr()
            } else {
                DispatchQueue.main.sync { dataCenter.removeAllItemInSubCateArr() }
            }
            categoryItem.showHighlight = false
            categoryItem.isScanning = false
            categoryItem.showHignlightClean = false
            for sub in categoryItem.m_categorySubItemArray {
                applyFirstScanDefaults(sub)
                let status = dataCenter.getSubcateSelectStatus(sub.subCategoryID)
                if status == .select { sub.recommend = true } else if status == .deselect { sub.recommend = false }
                // NOTE (original): second-level states are reset here because some of them are
                // not shown in the review list and could not be changed there.
                if sub.showAction, !sub.m_actionItemArray.isEmpty {
                    let actions = sub.m_actionItemArray
                    var statusSelect = actions.count
                    for action in actions {
                        let actionStatus = dataCenter.getSubcateSelectStatus(action.actionID)
                        if actionStatus == .select { action.recommend = true } else if actionStatus == .deselect { action.recommend = false }
                        if action.actionID != nil {
                            if actionStatus == .deselect { statusSelect -= 1 }
                        } else {
                            statusSelect -= 1
                        }
                    }
                    if !actions.contains(where: { $0.actionID == nil }) {
                        if statusSelect > 0 && statusSelect != actions.count {
                            sub.state = .mixed
                        } else if statusSelect > 0 && statusSelect == actions.count {
                            sub.state = .on
                        }
                    }
                }
                sub.isScaned = false
                if let id = sub.subCategoryID {
                    lock.lock()
                    subCategoryDict[id] = sub
                    lock.unlock()
                }
            }
        }
        guard let delegate, !categories.isEmpty else { return }
        let scanArray = array ?? Array(categories.values)
        lock.lock()
        curScanCategoryArray = scanArray
        stopScanFlag = false
        lock.unlock()
        self.delegate = delegate
        scanCategory.m_filerDict = parseManager.filterItemDict()
        scanCategory.startScanAllCategoryArray(scanArray)
    }

    /// IntelliJ, Android Studio and PhpStorm caches are deselected on their first scan.
    private func applyFirstScanDefaults(_ sub: SCCategorySubItem) {
        // KoiX: unused-language removal is no longer pre-selected (deleting .lproj folders inside
        // signed apps breaks their code signature). Reset once a selection saved under the old default.
        if sub.subCategoryID == "1003", !KXSharedDefaults.bool("koix_language_default_off") {
            SCCleanerDataCenter.shared.changeSubcate(sub.subCategoryID, selectStatus: .deselect)
            KXSharedDefaults.set(true, "koix_language_default_off")
            return
        }
        let rules = [("com.jetbrains.intellij", "is_not_first_scan_inteligent"),
                     ("com.google.android.studio", "is_not_first_scan_android_studio"),
                     ("com.jetbrains.PhpStorm", "is_not_first_scan_php_studio")]
        for (bundleId, key) in rules where sub.bundleId == bundleId && !KXSharedDefaults.bool(key) {
            SCCleanerDataCenter.shared.changeSubcate(sub.subCategoryID, selectStatus: .deselect)
            KXSharedDefaults.set(true, key)
            return
        }
    }

    func stopScan() {
        lock.lock()
        stopScanFlag = true
        lock.unlock()
        scanCategory.isStopScan = true
    }

    func isStopScan() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return stopScanFlag
    }

    // MARK: SCScanCategoryDelegate (serial scan queue → main)

    func startScanCategory(_ categoryID: String?) {
        DispatchQueue.main.async { [weak self] in
            guard let self, let categoryID else { return }
            self.lock.lock()
            let category = self.categoryDict[categoryID]
            let sub = self.subCategoryDict[categoryID]
            self.lock.unlock()
            if let category {
                self.curCategoryItem = category
                self.scanCategoryStack.append(categoryID)
                self.delegate?.scanCategoryStart(category)
            }
            if let sub {
                self.scanCategoryStack.append(categoryID)
                self.delegate?.scanSubCategoryDidStart(sub)
            }
        }
    }

    func scanProgressInfo(_ value: Float, scanPath path: String?, resultItem item: SCResultItem?, actionItem: SCActionItem?) {
        // The dashboard samples progress itself; per-path callbacks only fed the old windows.
    }

    func scanCategoryDidEnd(_ categoryID: String?) {
        DispatchQueue.main.async { [weak self] in
            guard let self, let categoryID else { return }
            if !self.scanCategoryStack.isEmpty { self.scanCategoryStack.removeLast() }
            self.lock.lock()
            let isCategory = self.categoryDict[categoryID] != nil
            let sub = self.subCategoryDict[categoryID]
            self.lock.unlock()
            if !isCategory {
                if let sub {
                    self.delegate?.scanSubCategoryDidEnd(sub)
                    for action in sub.m_actionItemArray where self.fileMoveArr.contains(action.actionID ?? "") {
                        self.fileMoveTotalNum += Int64(clamping: action.resultFileSize())
                    }
                }
            } else if let current = self.curCategoryItem {
                self.lock.lock()
                self.curScanCategoryArray.removeAll { $0 === current }
                let remaining = self.curScanCategoryArray.count
                let stopped = self.stopScanFlag
                self.lock.unlock()
                self.delegate?.scanCategoryDidEnd(current)
                current.sortResultItem()
                if remaining == 0 || stopped {
                    NSLog("smart clean: scan finished")
                    self.delegate?.scanCategoryAllDidEnd(self.fileMoveTotalNum)
                    self.fileMoveTotalNum = 0
                }
            }
        }
    }

    // MARK: Clean

    /// Removes the selected results of every category that is not off. Main queue only.
    @MainActor @discardableResult
    func startCleaner() -> Bool {
        lock.lock()
        let categories = categoryDict
        lock.unlock()
        var removeItemDict: [String: [String: [SCResultItem]]] = [:]
        for category in categories.values where category.state != .off {
            var subDict: [String: [SCResultItem]] = [:]
            for sub in category.m_categorySubItemArray {
                var size: UInt64 = 0
                subDict[sub.subCategoryID ?? ""] = sub.getSelectedResultItem(&size)
            }
            removeItemDict[category.categoryID ?? ""] = subDict
        }
        return removeManager.startCleaner(removeItemDict)
    }

    fileprivate func category(_ id: String) -> SCCategoryItem? {
        lock.lock()
        defer { lock.unlock() }
        return categoryDict[id]
    }

    fileprivate func subCategory(_ id: String) -> SCCategorySubItem? {
        lock.lock()
        defer { lock.unlock() }
        return subCategoryDict[id]
    }

    // MARK: SCRemoveManager callbacks (main queue)

    @MainActor fileprivate func cleanCategoryStart(_ categoryId: String) { delegate?.cleanCategoryStart(category(categoryId)) }
    @MainActor fileprivate func cleanCategoryEnd(_ categoryId: String) { delegate?.cleanCategoryEnd(category(categoryId)) }
    @MainActor fileprivate func cleanSubCategoryStart(_ id: String) { delegate?.cleanSubCategoryStart(subCategory(id)) }
    @MainActor fileprivate func cleanSubCategoryEnd(_ id: String) { delegate?.cleanSubCategoryEnd(subCategory(id)) }
    @MainActor fileprivate func cleanFileNums(_ count: Int) { delegate?.cleanFileNums(count) }
    @MainActor fileprivate func cleanDidCancel() { delegate?.cleanDidCancel() }

    @MainActor fileprivate func cleanProgressInfo(_ value: Float, categoryKey key: String, path: String?, totalSize: UInt64) {
        delegate?.cleanProgressInfo(value, item: category(key), path: path, totalSize: totalSize)
    }

    @MainActor fileprivate func cleanResultDidEnd(_ totalSize: UInt64, leftSize: UInt64, notCleaned: [String]) {
        delegate?.cleanResultDidEnd(totalSize, leftSize: leftSize, notCleaned: notCleaned)
    }
}

// MARK: - KXRemoveManager

/// Shared across GCD queues by design (as in the original); not checked by the compiler.
final class SCRemoveManager: @unchecked Sendable {
    fileprivate weak var manager: SCCleanManager?
    private let lock = NSLock()
    private var curRemoveSizeDict: [String: UInt64] = [:]
    private var removeAllSize: UInt64 = 0
    private var cleanedItemCount = 0
    private var cleanFileNums = 0
    private var xcodeRuntimeListInfo: [String: String] = [:]
    /// Paths the user could not remove, grouped by clean type, removed with one admin prompt.
    private var rootPending: [(path: String, type: SCCleanType)] = []
    /// Items whose removal needed administrator rights.
    private var rootItems: [SCResultItem] = []

    // MARK: Statistics

    private func saveCleanResult(_ size: UInt64) {
        SCDataCenter.setObject(Date().timeIntervalSince1970, forKey: "KXLastCleanTime")
        SCDataCenter.setObject(NSNumber(value: size), forKey: "KXLastCleanSize")
        let total = ((SCDataCenter.object(forKey: "KXTotalCleanSize") as? NSNumber)?.uint64Value ?? 0) &+ size
        SCDataCenter.setObject(NSNumber(value: total), forKey: "KXTotalCleanSize")
        SCCleanerUtils.saveCurrentCleanSize(size)
    }

    // MARK: Removal

    /// User-level removal; failures needing root are queued for the admin prompt.
    private func removeItemWithCleanType(_ array: [String], cleanType type: SCCleanType, item: SCResultItem) {
        let userType: McCleanRemoveType
        switch type {
        case .cutBinary, .deleteBinary:
            // Binary slimming is not used by the built-in rules and is not supported.
            NSLog("smart clean: skip binary slimming for %@", array.first ?? "")
            return
        case .truncate:
            userType = .truncate
        case .deletePackage, .moveTrash:
            userType = .moveTrash
        case .removeLogin:
            // Broken login items are not produced by the built-in rules.
            NSLog("smart clean: skip login item cleanup")
            return
        default:
            userType = .remove
        }
        if type == .safariCookies {
            let storage = HTTPCookieStorage.shared
            for cookie in storage.cookies ?? [] { storage.deleteCookie(cookie) }
        }
        if type != .removeLanguage { checkIfNeedRemoveXcodeRuntimeSimulator(array) }
        var needsRoot = false
        for path in array where !McCoreFunction.shared.cleanItemAtPath(path, array: nil, removeType: userType) {
            // Already gone (or a dangling link that was removed) needs nothing more.
            guard SCCleanUtils.pathExistsWithoutFollowing(path) else { continue }
            lock.lock()
            rootPending.append((path, type))
            lock.unlock()
            needsRoot = true
        }
        if needsRoot {
            lock.lock()
            rootItems.append(item)
            lock.unlock()
        }
    }

    /// Removes the queued paths as root after one administrator prompt; returns what is left.
    private func removeRootPending() -> [String] {
        lock.lock()
        let pending = rootPending
        rootPending.removeAll()
        lock.unlock()
        guard !pending.isEmpty else { return [] }
        // Root never follows a user symlink and never touches protected system folders.
        let safe = pending.filter {
            KXPrivileged.isSafeToRemove($0.path) && !SCCleanUtils.pathHasUnsafeSymlinkComponent($0.path)
        }
        var lines: [String] = []
        let removePaths = safe.filter { $0.type != .moveTrash && $0.type != .deletePackage && $0.type != .truncate }.map(\.path)
        if !removePaths.isEmpty { lines.append(KXPrivileged.chunkedCommand("/bin/rm -rf --", removePaths)) }
        let trash = (NSHomeDirectory() as NSString).appendingPathComponent(".Trash")
        var used = Set<String>()
        for entry in safe where entry.type == .moveTrash || entry.type == .deletePackage {
            let name = (entry.path as NSString).lastPathComponent
            let base = (name as NSString).deletingPathExtension
            let ext = (name as NSString).pathExtension
            var candidate = name
            var index = 1
            while FileManager.default.fileExists(atPath: (trash as NSString).appendingPathComponent(candidate)) || used.contains(candidate) {
                candidate = ext.isEmpty ? "\(base) \(index)" : "\(base) \(index).\(ext)"
                index += 1
            }
            used.insert(candidate)
            let dest = (trash as NSString).appendingPathComponent(candidate)
            lines.append("/bin/mv -f -- \(KXPrivileged.quote(entry.path)) \(KXPrivileged.quote(dest)) && /usr/sbin/chown -R \(getuid()) \(KXPrivileged.quote(dest))")
        }
        for entry in safe where entry.type == .truncate {
            lines.append(": > \(KXPrivileged.quote(entry.path))")
        }
        var adminOK = false
        if !lines.isEmpty {
            let prompt = KXText("KoiX Cleaner 需要管理员权限来清理部分系统文件。", "KoiX Cleaner needs administrator rights to clean some system files.")
            adminOK = KXPrivileged.runShell(lines.joined(separator: "\n"), prompt: prompt)
            if !adminOK { NSLog("smart clean: administrator removal cancelled or failed") }
        }
        var left: [String] = []
        for entry in pending {
            let attempted = safe.contains { $0.path == entry.path }
            if !attempted {
                left.append(entry.path)
            } else if entry.type == .truncate {
                if !adminOK { left.append(entry.path) }
            } else if SCCleanUtils.pathExistsWithoutFollowing(entry.path) {
                left.append(entry.path)
            }
        }
        return left
    }

    private func checkIfNeedRemoveXcodeRuntimeSimulator(_ array: [String]) {
        for path in array where FileManager.default.fileExists(atPath: path)
            && path.contains("Library/Developer/CoreSimulator/Profiles/Runtimes/iOS") {
            let fileName = ((path as NSString).lastPathComponent as NSString).deletingPathExtension.lowercased()
            for (key, value) in xcodeRuntimeListInfo where key.lowercased().hasPrefix(fileName) {
                NSLog("[XR] value : %@", value)
                let result = KXShellExcuteHelper.executeLaunchPath("/usr/bin/xcrun", arguments: ["simctl", "runtime", "delete", value])
                NSLog("[XR] result : %@", result ?? "")
            }
        }
    }

    private func updateXcodeRuntimeListInfo() {
        guard NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.dt.Xcode") != nil,
              FileManager.default.fileExists(atPath: "/usr/bin/xcrun") else {
            NSLog("[XR] Xcode not installed. Aborting runtime list update.")
            return
        }
        let output = KXShellExcuteHelper.executeLaunchPath("/usr/bin/xcrun", arguments: ["simctl", "runtime", "list"]) ?? ""
        var result: [String: String] = [:]
        var isIOSSection = false
        output.enumerateLines { line, _ in
            if line.contains("-- iOS --") {
                isIOSSection = true
                return
            } else if line.hasPrefix("--") {
                isIOSSection = false
                return
            }
            guard isIOSSection, line.hasPrefix("iOS") else { return }
            let parts = line.components(separatedBy: " - ")
            if parts.count >= 2, let uuid = parts[1].components(separatedBy: " ").first {
                result[parts[0].trimmingCharacters(in: .whitespaces)] = uuid
            }
        }
        xcodeRuntimeListInfo = result
    }

    private func removeResultItemDict(_ removeItemDict: [String: [SCResultItem]], categoryId: String, totalCount: Int) {
        DispatchQueue.main.async { [weak self] in self?.manager?.cleanCategoryStart(categoryId) }
        for subKey in removeItemDict.keys.sorted() {
            DispatchQueue.main.async { [weak self] in self?.manager?.cleanSubCategoryStart(subKey) }
            let items = removeItemDict[subKey] ?? []
            DispatchQueue.concurrentPerform(iterations: items.count) { index in
                let resultItem = items[index]
                let array = Array(resultItem.resultPath())
                let cleanType = resultItem.cleanType
                var resultSize: UInt64 = 0
                if array.contains(where: { FileManager.default.fileExists(atPath: $0) }) {
                    resultSize = resultItem.resultFileSize()
                }
                self.removeItemWithCleanType(array, cleanType: cleanType, item: resultItem)
                let itemFileSize = resultSize == 0 ? resultItem.resultFileSize() : 0
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.cleanedItemCount += 1
                    if resultSize == 0 { self.removeAllSize -= min(self.removeAllSize, itemFileSize) }
                    let progress = Float(self.cleanedItemCount) / Float(max(totalCount, 1))
                    let total = self.curRemoveSizeDict[subKey] ?? 0
                    self.curRemoveSizeDict[subKey] = total - min(total, resultSize)
                    if cleanType == .deleteBinary || cleanType == .deletePackage {
                        self.cleanFileNums += 1
                    } else {
                        self.cleanFileNums += array.count
                    }
                    self.manager?.cleanProgressInfo(progress, categoryKey: categoryId, path: array.first, totalSize: resultSize)
                }
                Thread.sleep(forTimeInterval: 4.0 / Double(max(totalCount, 1)))
            }
            DispatchQueue.main.async { [weak self] in self?.manager?.cleanSubCategoryEnd(subKey) }
        }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.manager?.cleanFileNums(self.cleanFileNums)
        }
        DispatchQueue.main.async { [weak self] in self?.manager?.cleanCategoryEnd(categoryId) }
    }

    /// Keeps one language per app when every language of it was selected.
    private func processLanguageItemArray(_ removeItemDict: inout [String: [String: [SCResultItem]]]) {
        guard var systemCategory = removeItemDict["1"], let languageItems = systemCategory["1003"], !languageItems.isEmpty else { return }
        let systemLanguages = UserDefaults.standard.array(forKey: "AppleLanguages") as? [String] ?? []
        var languageDict: [String: [String]] = [:]
        var languageItemDict: [String: [SCResultItem]] = [:]
        var order: [String] = []
        for item in languageItems {
            guard let path = item.path, let key = item.languageKey else { continue }
            if languageDict[path] == nil { order.append(path) }
            languageDict[path, default: []].append(key)
            languageItemDict[path, default: []].append(item)
        }
        let keepLanguages = SCDataCenter.object(forKey: "KXCleanerKeepLanguages") as? [String] ?? []
        var removeLanguageArray: [SCResultItem] = []
        for key in order {
            let localizations = Bundle(path: key)?.localizations ?? []
            var haveDefault = false
            for language in localizations {
                var languageID = NSLocale.canonicalLanguageIdentifier(from: language)
                if let range = languageID.range(of: "-") { languageID = String(languageID[..<range.lowerBound]) }
                if keepLanguages.contains(languageID) {
                    haveDefault = true
                    break
                }
            }
            var keepLanguage: String?
            let selected = languageDict[key] ?? []
            if !haveDefault && localizations.count <= selected.count {
                keepLanguage = systemLanguages.first { selected.contains($0) }
            }
            for item in languageItemDict[key] ?? [] {
                if let keepLanguage, item.languageKey == keepLanguage { continue }
                removeLanguageArray.append(item)
            }
        }
        if !removeLanguageArray.isEmpty {
            systemCategory["1003"] = removeLanguageArray
            removeItemDict["1"] = systemCategory
        }
    }

    private static func totalCount(_ dict: [String: [String: [SCResultItem]]]) -> Int {
        dict.values.reduce(0) { $0 + $1.values.reduce(0) { $0 + $1.count } }
    }

    private func processClean(_ input: [String: [String: [SCResultItem]]]) {
        var resultDict = input
        updateXcodeRuntimeListInfo()
        DispatchQueue.main.sync {
            cleanedItemCount = 0
            cleanFileNums = 0
        }
        lock.lock()
        rootPending.removeAll()
        rootItems.removeAll()
        lock.unlock()
        processLanguageItemArray(&resultDict)
        let totalCount = Self.totalCount(resultDict)
        for (key, subDict) in resultDict {
            removeResultItemDict(subDict, categoryId: key, totalCount: totalCount)
        }
        let notCleaned = removeRootPending()
        lock.lock()
        let leftSize = rootItems.filter { item in item.resultPath().contains { notCleaned.contains($0) } }
            .reduce(UInt64(0)) { $0 + $1.resultFileSize() }
        lock.unlock()
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let cleaned = self.removeAllSize - min(self.removeAllSize, leftSize)
            self.saveCleanResult(cleaned)
            self.manager?.cleanResultDidEnd(self.removeAllSize, leftSize: leftSize, notCleaned: notCleaned)
        }
    }

    /// Called on the main queue; returns false when nothing will be cleaned.
    @MainActor
    func startCleaner(_ resultDict: [String: [String: [SCResultItem]]]) -> Bool {
        var total: UInt64 = 0
        curRemoveSizeDict = [:]
        cleanFileNums = 0
        for subDict in resultDict.values {
            for (subKey, items) in subDict {
                let size = items.reduce(UInt64(0)) { $0 + $1.resultFileSize() }
                curRemoveSizeDict[subKey] = size
                total += size
            }
        }
        removeAllSize = total
        if resultDict.isEmpty {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.manager?.cleanResultDidEnd(self.removeAllSize, leftSize: 0, notCleaned: [])
            }
            return false
        }
        let blocked = SCCleanPathAllowlist.disallowedAbsolutePaths(inResultDict: resultDict)
        if !blocked.paths.isEmpty && !confirmHomeCleanForBlockedPaths(blocked.paths, totalSize: blocked.size) {
            manager?.cleanDidCancel()
            return false
        }
        DispatchQueue.global().async { self.processClean(resultDict) }
        return true
    }

    @MainActor private func confirmHomeCleanForBlockedPaths(_ blockedPaths: [String], totalSize: UInt64) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = KXL("以下路径不在清理名单内，确认要删除吗？", "Cleaner")
        let showCount = min(blockedPaths.count, 20)
        var lines = Array(blockedPaths.prefix(showCount))
        if blockedPaths.count > showCount {
            lines.append(String(format: KXL("以及另外 %lu 条路径", "Cleaner"), blockedPaths.count - showCount))
        }
        let sizeText = String.stringFromSize(totalSize, delimiter: " ", diskMode: true)
        alert.informativeText = String(format: KXL("共 %lu 条，约 %@", "Cleaner"), blockedPaths.count, sizeText) + "\n"
            + lines.joined(separator: "\n")
        alert.addButton(withTitle: KXL("取消", "Cleaner"))
        alert.addButton(withTitle: KXL("确认删除", "Cleaner"))
        return alert.runModal() == .alertSecondButtonReturn
    }
}

// MARK: - KXCleanerUtils

enum SCCleanerUtils {
    /// Per-month clean size (keeps the five most recent months).
    static func saveCurrentCleanSize(_ size: UInt64) {
        if size == 0 { return }
        var dict = SCDataCenter.object(forKey: "KXMothCleanSize") as? [String: NSNumber] ?? [:]
        let months = Calendar.current.dateComponents([.month], from: Date(timeIntervalSince1970: 0), to: Date()).month ?? 0
        let monthKey = "\(months)"
        dict[monthKey] = NSNumber(value: (dict[monthKey]?.uint64Value ?? 0) &+ size)
        if dict.count > 5 {
            var removeKey: String?
            var curMonth = months
            for key in dict.keys where (key as NSString).integerValue < curMonth {
                removeKey = key
                curMonth = (key as NSString).integerValue
            }
            if removeKey == nil {
                for key in dict.keys where (key as NSString).integerValue > curMonth {
                    removeKey = key
                    curMonth = (key as NSString).integerValue
                }
            }
            if let removeKey { dict.removeValue(forKey: removeKey) }
        }
        SCDataCenter.setObject(dict, forKey: "KXMothCleanSize")
    }
}

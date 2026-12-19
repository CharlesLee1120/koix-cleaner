// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

// Port of libcleaner/KXXMLItem (KXBaseItem, KXCategoryItem, KXCategorySubItem,
// KXActionItem, KXResultItem, KXFilterItem, KXCautionItem) and KXXMLItemDefine.h.

/// KXActionType: how an action collects its results.
enum SCActionType: Int {
    case file = 0, leftCache, leftLog, dir, language, brokenRegister, brokenPlist, appLeft,
         binary, otherBinary, installPackage, developer, mail, soft, softAppCache, derivedApp,
         archives, wechatAvatar, wechatImage, wechatImage90, wechatFile, wechatVideo, wechatAudio
}

/// KXCleanType: how a result is removed.
enum SCCleanType: Int {
    case none = 0, remove, moveTrash, cutBinary, deleteBinary, deletePackage, truncate,
         removeLogin, removeLanguage, safariCookies, dbRecord
}

/// SandboxType of KXActionItem.
enum SCSandboxType: Int {
    case yes = 0, not, multi, notDetermine
}

/// XML keys (KXXMLItemDefine.h).
enum SCXMLKey {
    static let id = "id", column = "column", relation = "relation", value = "value", value1 = "value1"
    static let action = "action", sandbox = "sandbox", type = "type", file = "file"
    static let leftCache = "leftcache", leftLog = "leftlog", language = "language", os = "os"
    static let cleanEmptyFolder = "cleanemptyfolder", cleanHiddenFile = "cleanhiddenfile"
    static let mail = "mail", soft = "soft", derivedApp = "derivedapp", archives = "archive", appCache = "appcache"
    static let wechatAvatar = "wechatAvatar", wechatImage = "wechatImage", wechatImage90 = "wechatImage90"
    static let wechatFile = "wechatFile", wechatVideo = "wechatVideo", wechatAudio = "wechatAudio"
    static let appPath = "apppath", bundle = "bundle", appVersion = "appversion", buildVersion = "buildversion"
    static let bundleId = "bundleid", appStoreBundleId = "appstorebundleid", recommend = "recommend"
    static let defaultState = "defaultstate", fastMode = "fastmode", showAction = "showaction", clean = "clean"
    static let truncate = "truncate", moveTrash = "movetrash", cutBinary = "cutbinary", deleteBinary = "deleteBinary"
    static let deletePackage = "deletePackage", removeLanguage = "removelanguage", safariCookies = "safaricookie"
    static let atom = "atom", fileName = "filename", filePath = "filepath", level = "level", cleaner = "cleaner"
    static let path = "path", garbage = "garbage", filters = "filters", filter = "filter", cautions = "cautions"
    static let caution = "caution", appName = "appname", category = "category", item = "item"
    static let title = "title", tips = "tips", special = "special", temp = "SystemTempDir"
    static let fireFoxProfiles = "FireFoxProfiles", languageKey = "laungeuagekey"
    static let developer = "developer", brokenRegister = "brokenregister", brokenPlist = "brokenplist"
    static let dir = "dir", appLeft = "appleft", binary = "binary", otherBinary = "otherBinary"
    static let installPackage = "InstallPackage", searchName = "searchname", searchBundle = "searchbundle", abs = "abs"
}

let SCIconImageSize: CGFloat = 16

/// Port of the KXScanDelegate protocol (implemented by SCScanCategory).
protocol SCScanDelegate: AnyObject {
    func xmlFilterDict() -> [String: SCFilterItem]
    func needStopScan() -> Bool
    @discardableResult
    func scanProgressInfo(_ value: Float, scanPath path: String?, resultItem item: SCResultItem?, actionItem: SCActionItem?) -> Bool
    func scanActionCompleted(_ actionItem: SCActionItem?)
    func currentScanCategoryKey() -> String?
}

// MARK: - KXBaseItem

/// `@unchecked Sendable`: the scanner fills the item tree on its serial action queue and the UI reads it on the main thread (as in the original); not compiler-checked.
class SCBaseItem: NSObject, @unchecked Sendable {
    /// Guards the mutable collections of the item (scan threads append, main thread reads).
    let itemLock = NSRecursiveLock()
    var progressValue: Float = 0
    var m_totalSize: UInt64 = 0
    var m_stateValue: NSControl.StateValue = .off
    /// Matching OS versions (regex); nil means all.
    var os: String?

    func locked<T>(_ body: () -> T) -> T {
        itemLock.lock()
        defer { itemLock.unlock() }
        return body()
    }

    /// Port of -copyWithZone: of KXBaseItem (subclasses copy their own fields).
    func copyBase(into copy: SCBaseItem) {
        copy.progressValue = progressValue
        copy.state = state
        copy.m_totalSize = m_totalSize
        copy.m_stateValue = m_stateValue
    }

    func checkVersion(_ curSysVersion: String?) -> Bool {
        if let regex = os, !regex.isEmpty {
            if !SCCleanUtils.assertRegex(regex, matchStr: curSysVersion) { return false }
        }
        return true
    }

    /// Results (KXResultItem) below this item.
    func resultItemArray() -> [SCResultItem] {
        subItemArray().compactMap { $0 as? SCResultItem }
    }

    /// Direct children shown in the outline.
    func subItemArray() -> [SCBaseItem] { [] }

    func removeAllResultItem() {
        progressValue = 0
        m_totalSize = 0
    }

    func getSelectedResultItem(_ size: inout UInt64) -> [SCResultItem] {
        var ret: [SCResultItem] = []
        if m_stateValue == .on {
            size += resultFileSize()
            for result in resultItemArray() {
                let subs = result.subResults
                if !subs.isEmpty { ret.append(contentsOf: subs) } else { ret.append(result) }
            }
        } else {
            let array = subItemArray()
            let isResultItem = array.last is SCResultItem
            for baseItem in array {
                if isResultItem, baseItem.state == .on, let result = baseItem as? SCResultItem {
                    size += result.resultFileSize()
                    let subs = result.subResults
                    if subs.isEmpty { ret.append(result) } else { ret.append(contentsOf: subs) }
                } else {
                    ret.append(contentsOf: baseItem.getSelectedResultItem(&size))
                }
            }
        }
        return ret
    }

    func resultFileSize() -> UInt64 { m_totalSize }

    func resultSelectedFileSize() -> UInt64 {
        if m_stateValue == .on { return resultFileSize() }
        if m_stateValue == .off { return 0 }
        var total: UInt64 = 0
        for item in resultItemArray() { total += item.resultSelectedFileSize() }
        return total
    }

    func scanFileNums() -> Int { 0 }

    /// Port of -setState: (cascades to the children unless mixed).
    var state: NSControl.StateValue {
        get { m_stateValue }
        set {
            m_stateValue = newValue
            if newValue == .mixed { return }
            cascadeState(newValue)
        }
    }

    func cascadeState(_ value: NSControl.StateValue) {
        for sub in subItemArray() { sub.state = value }
    }

    /// Children whose states decide this item's state in -refreshStateValue; nil keeps the
    /// current value (KXResultItem / KXActionItem without children).
    func stateChildren() -> [SCBaseItem]? {
        let array = subItemArray()
        return array.isEmpty ? nil : array
    }

    func refreshStateValue() {
        guard let children = stateChildren() else { return }
        var on = 0, mixed = 0
        for child in children {
            if child.state == .on { on += 1 } else if child.state == .mixed { mixed += 1 }
        }
        if children.isEmpty {
            m_stateValue = m_stateValue != .off ? .on : .off
        } else if on == children.count {
            m_stateValue = .on
        } else if on == 0 && mixed == 0 {
            m_stateValue = .off
        } else {
            m_stateValue = .mixed
        }
    }

    func itemID() -> String? { nil }
}

private func SCSortBySizeDescending(_ items: inout [SCResultItem]) {
    items.sort { $0.resultFileSize() > $1.resultFileSize() }
}

// MARK: - KXCategorySubItem

final class SCCategorySubItem: SCBaseItem, @unchecked Sendable {
    private var actionItems: [SCActionItem] = []
    private var resultItems: [SCResultItem] = []

    var subCategoryID: String?
    var bundleId: String?
    var appStoreBundleId: String?
    private var _recommend = true
    var defaultState: NSControl.StateValue = .off
    var isCautious = false
    var showAction = false
    var fastMode = true
    var title: String?
    var tips: String?
    var isScanning = false
    var isScaned = false
    var isCleanning = false

    override init() {
        super.init()
        m_stateValue = .on
    }

    func copyItem() -> SCCategorySubItem {
        let copy = SCCategorySubItem()
        copyBase(into: copy)
        copy.subCategoryID = subCategoryID
        copy.bundleId = bundleId
        copy.appStoreBundleId = appStoreBundleId
        copy.recommend = recommend
        copy.defaultState = defaultState
        copy.isCautious = isCautious
        copy.showAction = showAction
        copy.fastMode = fastMode
        copy.title = title
        copy.tips = tips
        copy.actionItems = m_actionItemArray.map { $0.copyItem() }
        copy.isScanning = isScanning
        copy.isScaned = isScaned
        copy.isCleanning = isCleanning
        return copy
    }

    var m_actionItemArray: [SCActionItem] {
        get { locked { actionItems } }
        set { locked { actionItems = newValue } }
    }

    /// Port of -setRecommend: with its state side effects.
    var recommend: Bool {
        get { _recommend }
        set {
            _recommend = newValue
            if newValue && m_stateValue == .mixed { return }
            if !newValue {
                state = .off
                return
            }
            m_stateValue = .on
        }
    }

    func refreshResultSize() {
        locked {
            var size: UInt64 = 0
            for item in resultItems { size += item.resultFileSize() }
            m_totalSize = size
        }
    }

    override func resultFileSize() -> UInt64 {
        locked {
            if !resultItems.isEmpty { return m_totalSize }
            var size: UInt64 = 0
            for action in actionItems { size += action.resultFileSize() }
            return size
        }
    }

    func addActionItem(_ item: SCActionItem) {
        locked { actionItems.append(item) }
        if item.state == .off && m_stateValue == .on { m_stateValue = .mixed }
    }

    func sortResultItem() {
        locked { SCSortBySizeDescending(&resultItems) }
    }

    func sortResultItemsUsing(_ sorter: (inout [SCResultItem]) -> Void) {
        locked { sorter(&resultItems) }
    }

    func addResultItem(_ item: SCResultItem?) {
        guard let item else { return }
        locked {
            if !resultItems.contains(where: { $0 === item }) {
                resultItems.append(item)
                m_totalSize += item.resultFileSize()
            }
        }
        item.state = state
    }

    override func resultItemArray() -> [SCResultItem] {
        if showAction {
            var array: [SCResultItem] = []
            for action in m_actionItemArray { array.append(contentsOf: action.resultItemArray()) }
            return array
        }
        return locked { resultItems }
    }

    override func scanFileNums() -> Int {
        m_actionItemArray.reduce(0) { $0 + $1.scanFileNums() }
    }

    override func subItemArray() -> [SCBaseItem] {
        showAction ? m_actionItemArray : locked { resultItems }
    }

    override func removeAllResultItem() {
        super.removeAllResultItem()
        if showAction {
            for action in m_actionItemArray { action.removeAllResultItem() }
        } else {
            locked { resultItems.removeAll() }
        }
    }

    override func cascadeState(_ value: NSControl.StateValue) {
        if showAction {
            // NOTE (original): a first-level click selects every action, not only recommended ones.
            for action in m_actionItemArray { action.state = value == .off ? .off : .on }
        } else {
            for result in resultItemArray() { result.state = value }
        }
    }

    override func stateChildren() -> [SCBaseItem]? {
        showAction ? m_actionItemArray : resultItemArray()
    }

    func resetItemState() {
        if !showAction {
            m_stateValue = recommend ? .on : .off
        } else {
            for action in m_actionItemArray { action.resetItemState() }
            refreshStateValue()
        }
    }

    override func itemID() -> String? { subCategoryID }
}

// MARK: - KXCategoryItem

final class SCCategoryItem: SCBaseItem, @unchecked Sendable {
    private var subItems: [SCCategorySubItem] = []
    private var resultItems: [SCResultItem] = []

    var categoryID: String?
    var m_id: Int32 = 0
    var title: String?
    var tips: String?
    private var _recommend = true
    var isScanning = false
    var showHighlight = false
    var isCleanning = false
    var showHignlightClean = false

    override init() {
        super.init()
        m_stateValue = .on
    }

    func copyItem() -> SCCategoryItem {
        let copy = SCCategoryItem()
        copyBase(into: copy)
        copy.categoryID = categoryID
        copy.m_id = m_id
        copy.title = title
        copy.tips = tips
        copy.subItems = m_categorySubItemArray.map { $0.copyItem() }
        copy.recommend = recommend
        copy.isScanning = isScanning
        copy.showHighlight = showHighlight
        copy.isCleanning = isCleanning
        copy.showHignlightClean = showHignlightClean
        return copy
    }

    var m_categorySubItemArray: [SCCategorySubItem] {
        get { locked { subItems } }
        set { locked { subItems = newValue } }
    }

    var recommend: Bool {
        get { _recommend }
        set {
            _recommend = newValue
            m_stateValue = newValue ? .on : .off
        }
    }

    override func resultFileSize() -> UInt64 {
        locked {
            if !resultItems.isEmpty { return m_totalSize }
            var size: UInt64 = 0
            for sub in subItems { size += sub.resultFileSize() }
            return size
        }
    }

    func addSubCategoryItem(_ subItem: SCCategorySubItem) {
        locked { subItems.append(subItem) }
    }

    func addResultItem(_ item: SCResultItem) {
        locked {
            if !resultItems.contains(where: { $0 === item }) {
                resultItems.append(item)
                m_totalSize += item.resultFileSize()
            }
        }
        item.state = state
    }

    /// Only results, no sub items.
    var showResult: Bool { m_categorySubItemArray.isEmpty }

    override func subItemArray() -> [SCBaseItem] {
        showResult ? locked { resultItems } : m_categorySubItemArray
    }

    override func resultItemArray() -> [SCResultItem] {
        if showResult { return locked { resultItems } }
        var array: [SCResultItem] = []
        for sub in m_categorySubItemArray { array.append(contentsOf: sub.resultItemArray()) }
        return array
    }

    override func scanFileNums() -> Int {
        m_categorySubItemArray.reduce(0) { $0 + $1.scanFileNums() }
    }

    override func removeAllResultItem() {
        super.removeAllResultItem()
        if !m_categorySubItemArray.isEmpty {
            for sub in m_categorySubItemArray { sub.removeAllResultItem() }
        } else {
            locked { resultItems.removeAll() }
        }
    }

    override func stateChildren() -> [SCBaseItem]? {
        showResult ? resultItemArray() : m_categorySubItemArray
    }

    func resetItemScanState() {
        if recommend { m_stateValue = .on }
        if !showResult {
            for sub in m_categorySubItemArray { sub.resetItemState() }
            refreshStateValue()
        }
    }

    private func sortItemArray(_ items: inout [SCResultItem]) {
        if items.isEmpty { return }
        SCSortBySizeDescending(&items)
        for result in items { result.sortSubResults(sortItemArray) }
    }

    func sortResultItem() {
        if showResult {
            locked { sortItemArray(&resultItems) }
        } else {
            for sub in m_categorySubItemArray {
                if sub.showAction {
                    // The flattened copy was sorted; only the nested result arrays changed.
                    for result in sub.resultItemArray() { result.sortSubResults(sortItemArray) }
                } else {
                    sub.sortResultItemsUsing(sortItemArray)
                }
            }
        }
    }

    func refreshResultSize() {
        var size: UInt64 = 0
        for item in resultItemArray() { size += item.resultFileSize() }
        m_totalSize = size
    }

    override func itemID() -> String? { categoryID }
}

// MARK: - KXActionAtomItem / KXActionPathItem

final class SCActionAtomItem {
    var resultFilters: String?
}

final class SCActionPathItem {
    var filename: String?
    /// Directory depth to enumerate; 1 = only the first level.
    var level: Int32 = 1
    var type: String?
    var value: String?
    var value1: String?
    var scanFilters: String?
}

// MARK: - KXActionItem

final class SCActionItem: SCBaseItem, @unchecked Sendable {
    private var resultSet: Set<SCResultItem> = []
    private var resultItems: [SCResultItem] = []
    private var pathItems: [SCActionPathItem] = []

    var actionID: String?
    var type: SCActionType = .file
    private var _recommend = true
    var showResult = false
    var cleanemptyfolder = false
    var cleanhiddenfile = false
    var title: String?
    var atomItem: SCActionAtomItem?
    var cautionID: String?
    var cleanType: SCCleanType = .remove
    var sandboxType: SCSandboxType = .yes
    var appPath: String?
    var bundleID: String?
    var appstoreBundleID: String?
    var appSearchName: String?
    var appVersion: String?
    var buildVersion: String?
    var scanFileNum = 0

    override init() {
        super.init()
        m_stateValue = .on
    }

    func copyItem() -> SCActionItem {
        let copy = SCActionItem()
        copyBase(into: copy)
        copy.actionID = actionID
        copy.type = type
        copy.os = os
        copy.recommend = recommend
        copy.showResult = showResult
        copy.cleanemptyfolder = cleanemptyfolder
        copy.cleanhiddenfile = cleanhiddenfile
        copy.title = title
        // The original atom/path item copies returned self, so they stay shared.
        copy.atomItem = atomItem
        copy.pathItems = pathItemArray
        copy.cautionID = cautionID
        copy.cleanType = cleanType
        copy.appPath = appPath
        copy.bundleID = bundleID
        copy.appstoreBundleID = appstoreBundleID
        copy.appSearchName = appSearchName
        copy.appVersion = appVersion
        copy.buildVersion = buildVersion
        copy.scanFileNum = scanFileNum
        copy.sandboxType = sandboxType
        return copy
    }

    var pathItemArray: [SCActionPathItem] { locked { pathItems } }

    var m_resultItemArray: [SCResultItem] { locked { resultItems } }

    var recommend: Bool {
        get { _recommend }
        set {
            _recommend = newValue
            m_stateValue = newValue ? .on : .off
        }
    }

    func addActionPathItem(_ item: SCActionPathItem) {
        locked {
            if !pathItems.contains(where: { $0 === item }) { pathItems.append(item) }
        }
    }

    func addResultItem(_ item: SCResultItem) {
        locked {
            if !resultSet.contains(item) {
                resultSet.insert(item)
                m_totalSize += item.resultFileSize()
            }
        }
        item.state = state
        if item.title?.contains("IntelliJIdea") == true { item.state = .off }
    }

    func addResultCompleted() {
        locked {
            resultItems.append(contentsOf: resultSet)
            resultSet.removeAll()
        }
    }

    override func subItemArray() -> [SCBaseItem] { m_resultItemArray }

    override func resultItemArray() -> [SCResultItem] { m_resultItemArray }

    override func scanFileNums() -> Int { scanFileNum }

    override func removeAllResultItem() {
        super.removeAllResultItem()
        locked { resultItems.removeAll() }
    }

    func resetItemState() {
        m_stateValue = recommend ? .on : .off
    }

    private func checkAppVersion(_ bundle: Bundle?) -> Bool {
        guard let bundle else { return false }
        let shortVersion = bundle.infoDictionary?["CFBundleShortVersionString"] as? String
        let bundleVersion = bundle.infoDictionary?["CFBundleVersion"] as? String
        return SCCleanUtils.assertRegex(appVersion, matchStr: shortVersion)
            || SCCleanUtils.assertRegex(buildVersion, matchStr: bundleVersion)
    }

    func checkAppVersion() -> Bool {
        if let appPath, FileManager.default.fileExists(atPath: appPath) {
            return checkAppVersion(Bundle(path: appPath))
        }
        if let bundleID {
            return checkAppVersion(Bundle(identifier: bundleID))
        }
        return true
    }
}

// MARK: - KXResultItem

final class SCResultItem: SCBaseItem, @unchecked Sendable {
    private var pathSet: Set<String> = []
    private var subItems: [SCResultItem]?
    private var fileSize: UInt64 = 0

    var iconImage: NSImage?
    var title: String?
    var path: String?
    var showPath: String?
    var languageKey: String?
    var showHierarchyType = 3
    var cautionID: String?
    private var _cleanType: SCCleanType = .none

    override init() {
        super.init()
        m_stateValue = .on
    }

    convenience init(path rpath: String) {
        self.init()
        let image = NSWorkspace.shared.icon(forFile: rpath)
        image.size = NSSize(width: SCIconImageSize, height: SCIconImageSize)
        iconImage = image
        title = FileManager.default.displayName(atPath: rpath)
        path = rpath
        showPath = rpath
    }

    convenience init(path rpath: String, icon: NSImage?) {
        self.init()
        icon?.size = NSSize(width: SCIconImageSize, height: SCIconImageSize)
        iconImage = icon
        title = (rpath as NSString).lastPathComponent
        path = rpath
        showPath = rpath
    }

    convenience init(languageKey key: String?) {
        self.init()
        title = key
    }

    func setFileSize(_ size: UInt64) {
        locked { fileSize = size }
    }

    func addResultWithPathArray(_ pathArray: [String]) {
        for rpath in pathArray { addResultWithPath(rpath) }
    }

    func addResultWithPath(_ rpath: String) {
        let added: Bool = locked {
            if pathSet.contains(rpath) { return false }
            if rpath.hasPrefix("/") && !SCCleanPathAllowlist.isAbsolutePathAllowed(rpath) {
                SCCleanPathAllowlist.logRejectedScanPath(rpath)
                return false
            }
            pathSet.insert(rpath)
            return true
        }
        guard added else { return }
        var delta: UInt64 = 0
        if cleanType != .cutBinary && cleanType != .deleteBinary {
            delta += SCCleanUtils.caluactionSize(rpath)
        }
        if cleanType == .deleteBinary {
            let attributes = try? FileManager.default.attributesOfItem(atPath: rpath)
            let size = (attributes?[.size] as? NSNumber)?.int32Value ?? 0
            delta += UInt64(max(0, Int64(size / 2)))
        }
        locked {
            fileSize += delta
            if fileSize == 0 { fileSize = 1000 }
        }
    }

    /// The original asked the root daemon for the size; without a daemon the size is
    /// computed with user privileges (unreadable folders report what is readable).
    func addResultWithPathByDeamonCalculateSize(_ rpath: String) {
        let added: Bool = locked {
            if pathSet.contains(rpath) { return false }
            if rpath.hasPrefix("/") && !SCCleanPathAllowlist.isAbsolutePathAllowed(rpath) {
                SCCleanPathAllowlist.logRejectedScanPath(rpath)
                return false
            }
            pathSet.insert(rpath)
            return true
        }
        guard added else { return }
        let size = SCFileAttributesTool.caluactionSize(rpath, isStopped: nil, diskMode: true)
        locked { fileSize += size }
    }

    func resultPath() -> Set<String> { locked { pathSet } }

    func addSubResultItem(_ item: SCResultItem) {
        locked {
            if subItems?.contains(where: { $0 === item }) == true { return }
            fileSize = 0
            if subItems == nil { subItems = [] }
            subItems?.append(item)
        }
        item.state = state
    }

    /// Sub results (language items group one result per app).
    var subResults: [SCResultItem] { locked { subItems ?? [] } }

    override func subItemArray() -> [SCBaseItem] { subResults }

    override func resultItemArray() -> [SCResultItem] { subResults }

    func sortSubResults(_ sorter: (inout [SCResultItem]) -> Void) {
        locked {
            guard var items = subItems else { return }
            sorter(&items)
            subItems = items
        }
    }

    override func resultFileSize() -> UInt64 {
        let subs = subResults
        if !subs.isEmpty {
            var size: UInt64 = 0
            for item in subs { size += item.resultFileSize() }
            locked { fileSize = size }
            return size
        }
        return locked { fileSize }
    }

    var cleanType: SCCleanType {
        get { _cleanType }
        set {
            if _cleanType == newValue { return }
            _cleanType = newValue
            for item in subResults { item.cleanType = newValue }
        }
    }
}

// MARK: - KXFilterItem

final class SCFilterItem {
    var filterID: String?
    var column: String?
    var relation: String?
    var value: String?
    var action: String?
    var andFilterItem: SCFilterItem?
    var orFilterItem: SCFilterItem?
    var logicLevel: Int32 = 0

    /// Fresh copy without the and/or links (the links are rebuilt by every SCFilterParse).
    func copyItem() -> SCFilterItem {
        let copy = SCFilterItem()
        copy.filterID = filterID
        copy.column = column
        copy.relation = relation
        copy.value = value
        copy.action = action
        return copy
    }

    private func checkFilterWithFilePath(_ path: String) -> Bool {
        var retValue = true
        let column = self.column ?? ""
        let relation = self.relation ?? ""
        let value = self.value ?? ""
        if column == SCXMLKey.fileName || column == SCXMLKey.languageKey || column == SCXMLKey.filePath || column == "bundleid" {
            var compareValue: String?
            var tempValue = value
            if column == SCXMLKey.fileName {
                compareValue = (path as NSString).lastPathComponent
            } else if column == SCXMLKey.filePath {
                compareValue = path
                tempValue = (value as NSString).standardizingPath
            } else if column == SCXMLKey.languageKey {
                compareValue = path
            } else {
                compareValue = Bundle(path: path)?.bundleIdentifier
            }
            let compare = compareValue ?? ""
            if relation == "is" {
                if compareValue != tempValue { retValue = false }
            } else if relation == "contains" {
                if tempValue.isEmpty || (compare as NSString).range(of: tempValue).length == 0 { retValue = false }
            } else if relation == "match" {
                if !SCCleanUtils.assertRegex(tempValue, matchStr: compareValue) { retValue = false }
            } else if relation == "begin with" {
                if compareValue == nil || !compare.hasPrefix(tempValue) || tempValue.isEmpty { retValue = false }
            } else if relation == "end with" {
                let range = (compare as NSString).range(of: tempValue)
                if tempValue.isEmpty || range.length == 0 || range.location + range.length != (compare as NSString).length {
                    retValue = false
                }
            }
        } else if column == "filesize" {
            let fileSize = SCCleanUtils.caluactionSize(path)
            if relation == "greater" {
                if fileSize < UInt64(max(0, (value as NSString).longLongValue)) { retValue = false }
            }
        } else if column == "app" {
            if relation == "is" && value == "signed" && !SCCleanUtils.isBinarySignCode(path) { retValue = false }
        } else if column == "time" {
            let createTime = SCCleanUtils.createTime(path)
            let lastModifyTime = SCCleanUtils.lastModificateionTime(path)
            let recentTime = createTime > lastModifyTime ? createTime : lastModifyTime
            let currentTime = Date().timeIntervalSince1970
            let extraTime = currentTime - recentTime
            let limit = Double((value as NSString).longLongValue) * 24 * 60 * 60
            if relation == "greater" && recentTime != 0 {
                if extraTime > 0 && extraTime <= limit { retValue = false }
            } else if relation == "smaller" && recentTime != 0 {
                if extraTime > 0 && extraTime >= limit { retValue = false }
            }
        }
        if action == "exclude" { retValue = !retValue }
        return retValue
    }

    func checkFilterWithPath(_ path: String) -> Bool {
        let column = self.column ?? ""
        if column.hasPrefix("sub") {
            let value = self.value ?? ""
            var comparePath = value
            if column == "subfilepath" { comparePath = (comparePath as NSString).standardizingPath }
            var count = 0
            if let enumerator = FileManager.default.enumerator(atPath: path) {
                while let curObject = enumerator.nextObject() as? String {
                    if curObject.hasPrefix(".") { continue }
                    let curPath = (path as NSString).appendingPathComponent(curObject)
                    count += 1
                    if column == "subfilecount" && count > (value as NSString).integerValue { return true }
                    if column == "subfilepath" && curPath == comparePath { return true }
                }
            }
            if column == "subfilecount" && count > (value as NSString).integerValue { return true }
            return false
        }
        return checkFilterWithFilePath(path)
    }
}

// MARK: - KXCautionItem

final class SCCautionItem {
    var cautionID: String?
    var column: String?
    var bundleID: String?
    var appName: String?
    private var _value: String?

    var value: String? {
        get { _value }
        set { _value = column == "filepath" ? (newValue.map { ($0 as NSString).expandingTildeInPath }) : newValue }
    }

    func fliterCleanItem(_ path: String?, bundleID bundle: inout String?, appName name: inout String?) -> Bool {
        bundle = bundleID
        name = appName
        guard let path else { return false }
        if column == "filename" {
            if SCCleanUtils.assertRegex(_value, matchStr: (path as NSString).lastPathComponent) { return true }
        } else if column == "filepath" {
            if SCCleanUtils.assertRegex(_value, matchStr: path) { return true }
        }
        return false
    }
}

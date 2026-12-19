// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

// Port of KXLocalApp / KXFileGroup / KXFileItem. Used by the Uninstaller
// module (full app list) and by the trash watcher (leftovers of an app dropped in the Trash).

/// Notification names and userInfo keys (original string values kept).
enum UNUninstallNotice {
    static let deleteProgress = Notification.Name("notification_delected_progress")
    static let scanProgress = Notification.Name("ScanProgressNotification")
    static let listChanged = Notification.Name("NotificationListChanged")

    static let keyDelProgress = "key_del_progress"
    static let keyIsDelFinished = "key_is_del_finished"
    static let keyListChangedReason = "key_listChangedReason"
    static let keyDelItem = "key_delItem"
    static let keyScanProgressTotal = "ScanProgressKeyTotal"
    static let keyScanProgressCurObject = "ScanProgressKeyCurObject"
    static let keyScanType = "KeyScanType"

    static let reasonDel = 1
    static let reasonPartialDel = 2
    static let reasonScanEnd = 3
    /// First pass done: only app paths are known, sizes and leftovers not scanned yet.
    static let reasonScanInit = 4
}

enum UNAppScanType {
    /// Leftovers of an app the user dragged to the Trash.
    case trashLeftover
    /// Uninstaller module.
    case uninstall
}

enum UNFileType: Int {
    case bundle = 1, support, cache, preference, state, reporter, log, sandbox, daemon, loginItem
    /// kext shown by bundle ID (brew rules).
    case kextWithBundleId
    /// kext shown by path (pkg rules).
    case kextWithPath
    case signal, fileSystem, preferencePane
    case other
}

// MARK: - KXFileItem

final class UNFileItem: CustomStringConvertible {
    var path: String
    var isSelected = false
    var type: UNFileType
    var isDeleted = false
    private var cachedSize: Int?
    private let sizeLock = NSLock()

    init(path: String, type: UNFileType) {
        self.path = path
        self.type = type
    }

    var name: String { UNPath.lastComponent(path) }

    var icon: NSImage {
        switch type {
        case .loginItem: return NSImage(named: "login_item") ?? NSWorkspace.shared.icon(forFile: path)
        case .kextWithPath, .kextWithBundleId: return NSImage(named: "kernel_extension") ?? NSWorkspace.shared.icon(forFile: path)
        case .signal: return NSImage(named: "running_app") ?? NSWorkspace.shared.icon(forFile: path)
        default: return NSWorkspace.shared.icon(forFile: path)
        }
    }

    /// mdls physical size first (apps), then a block walk.
    var size: Int {
        sizeLock.lock(); defer { sizeLock.unlock() }
        if let cachedSize { return cachedSize }
        var size = MdlsToolsHelper.getAppSizeByPath(path, andFileType: "app")
        if size <= 0 { size = Int(clamping: UNPath.diskSize(atPath: path)) }
        cachedSize = size
        return size
    }

    var description: String { "path:\(path), isSelected:\(isSelected)" }

    static func needShowPath(_ item: UNFileItem) -> Bool {
        !(item.type == .kextWithBundleId || item.type == .signal || item.type == .loginItem)
    }

    static func typeName(_ type: UNFileType) -> String {
        let suffix: String
        switch type {
        case .bundle: suffix = "1"
        case .support: suffix = "2"
        case .cache: suffix = "3"
        case .preference: suffix = "4"
        case .state: suffix = "5"
        case .reporter: suffix = "6"
        case .log: suffix = "7"
        case .sandbox: suffix = "8"
        case .daemon: suffix = "9"
        case .loginItem: suffix = "10"
        case .kextWithPath: suffix = "11"
        case .kextWithBundleId: suffix = "12"
        case .signal: suffix = "13"
        case .fileSystem: suffix = "14"
        case .preferencePane: suffix = "15"
        case .other: suffix = "99"
        }
        return KXL("KXFileItem_getKXFileTypeName_1553153166_" + suffix, "TrashWatch")
    }
}

// MARK: - KXFileGroup

final class UNFileGroup: CustomStringConvertible {
    var fileType: UNFileType
    private var items: [UNFileItem] = []
    private var runningTotal = 0

    init(type: UNFileType) { fileType = type }

    var filePaths: [UNFileItem] {
        get { items }
        set {
            items = newValue
            runningTotal = newValue.reduce(0) { $0 + $1.size }
        }
    }

    /// Kept up to date by merge / add / remove.
    var totalSize: Int {
        if runningTotal < 0 { runningTotal = 0 }
        return runningTotal
    }

    var selectedCount: Int { items.filter(\.isSelected).count }
    var selectedSize: Int { items.filter(\.isSelected).reduce(0) { $0 + $1.size } }

    var selectedState: NSControl.StateValue {
        let count = selectedCount
        if count == 0 { return .off }
        return count == items.count ? .on : .mixed
    }

    var description: String { "GroupType: \(fileType.rawValue), items:\(items)" }

    func containsPath(_ path: String) -> Bool { items.contains { $0.path == path } }

    func merge(_ group: UNFileGroup) {
        for item in group.filePaths {
            if containsPath(item.path) { continue }
            var isParent = false
            for i in items.indices {
                if items[i].path.isParentPath(item.path) {
                    isParent = true
                    break
                }
                if item.path.isParentPath(items[i].path) {
                    runningTotal -= items[i].size
                    runningTotal += item.size
                    items[i] = item
                    isParent = true
                }
            }
            if isParent { continue }
            addFileItem(item)
        }
    }

    func removeItem(_ item: UNFileItem) {
        items.removeAll { $0 === item }
        runningTotal -= item.size
    }

    func removeItem(at index: Int) {
        guard index < items.count else { return }
        runningTotal -= items[index].size
        items.remove(at: index)
    }

    func addFileItem(_ item: UNFileItem) {
        items.append(item)
        runningTotal += item.size
    }

    func cleanDeletedItem() {
        items.removeAll { $0.isDeleted }
    }

    func copy() -> UNFileGroup {
        let group = UNFileGroup(type: fileType)
        group.items = items
        group.runningTotal = runningTotal
        return group
    }
}

// MARK: - KXLocalApp

/// `@unchecked Sendable`: app records are built on the list manager's queue and handed to the main thread; not compiler-checked.
final class UNLocalApp: CustomStringConvertible, @unchecked Sendable {
    private(set) var bundlePath: String
    var isScanComplete = false

    private var _bundleID: String?
    private var _appName: String?
    private var _showName: String?
    private var _executableName: String?
    private var _version: String?
    private var _bundleSize: UInt64?
    private var _lastUsedDate: Date??
    private var _infoDict: [String: Any]?
    private var groups: [UNFileGroup]?
    private var others: [UNLocalApp]?
    private var predefinedScanner = UNPredefinedScanner()
    private var pkgProvider: UNPkgUninstallProvider?
    private var loginItems: [UNLoginItem]?
    private var scanType: UNAppScanType = .uninstall
    private var lastPostDate: Date?

    init(path: String) {
        bundlePath = path
        // Trash leftovers must be requested explicitly; default to the uninstaller flow.
        scanType = .uninstall
        pkgProvider = UNPkgUninstallManager.shared.provider(forAppBundleId: bundleID)
    }

    private init(copying other: UNLocalApp) {
        bundlePath = other.bundlePath
        _bundleID = other._bundleID
        _appName = other._appName
        _showName = other._showName
        _executableName = other._executableName
        _version = other._version
        _bundleSize = other._bundleSize
        _lastUsedDate = other._lastUsedDate
        isScanComplete = other.isScanComplete
        predefinedScanner = other.predefinedScanner
        pkgProvider = other.pkgProvider
        scanType = other.scanType
        groups = (other.groups ?? []).map { $0.copy() }
    }

    func copy() -> UNLocalApp { UNLocalApp(copying: self) }

    func setAllSystemLoginItems(_ items: [UNLoginItem]?) { loginItems = items }

    var fileItemGroup: [UNFileGroup] { groups ?? [] }
    var otherSameBundleApps: [UNLocalApp]? { others }

    /// Groups that still contain items.
    var validFileItemGroup: [UNFileGroup] { fileItemGroup.filter { !$0.filePaths.isEmpty } }

    /// "name#bundleId".
    func getNameWithBundleId() -> String { (_appName ?? "") + "#" + (_bundleID ?? "") }

    private var infoDict: [String: Any]? {
        if let _infoDict { return _infoDict }
        var dict: [String: Any]?
        let infoPath = bundlePath + "/Contents/Info.plist"
        if FileManager.default.fileExists(atPath: infoPath) {
            dict = NSDictionary(contentsOfFile: infoPath) as? [String: Any]
        }
        if dict == nil { dict = Bundle(path: bundlePath)?.infoDictionary }
        _infoDict = dict
        return dict
    }

    var bundleID: String? {
        if _bundleID == nil {
            let id = infoDict?[kCFBundleIdentifierKey as String] as? String
            if let id, !id.isEmpty { _bundleID = id } else { return nil }
        }
        return _bundleID
    }

    var appName: String? {
        if _appName == nil {
            var name = infoDict?[kCFBundleNameKey as String] as? String
            if name == nil || name!.isEmpty {
                name = UNPath.deletingExt(UNPath.lastComponent(bundlePath))
                if name!.isEmpty { return nil }
            }
            _appName = name
        }
        return _appName
    }

    var showName: String {
        if let _showName { return _showName }
        var display = Bundle(path: bundlePath)?.localizedInfoDictionary?["CFBundleDisplayName"] as? String
        if display == nil || display!.isEmpty {
            display = UNPath.deletingExt(UNPath.lastComponent(bundlePath))
            if display!.isEmpty { display = appName }
        }
        _showName = display ?? ""
        return _showName!
    }

    var executableName: String? {
        if _executableName == nil {
            var name = infoDict?[kCFBundleExecutableKey as String] as? String
            if name == nil || name!.isEmpty {
                name = Bundle(path: bundlePath)?.executablePath.map(UNPath.lastComponent)
                if name == nil || name!.isEmpty { name = appName }
            }
            _executableName = name
        }
        return _executableName
    }

    var version: String? {
        if let _version { return _version }
        let shortStr = infoDict?["CFBundleShortVersionString"] as? String
        let short = (shortStr?.isEmpty == false) ? UNPath.versionString(shortStr) : nil
        let bundleStr = infoDict?[kCFBundleVersionKey as String] as? String
        let build = (bundleStr?.isEmpty == false) ? UNPath.versionString(bundleStr) : nil
        var result: String?
        if short == nil && build == nil { result = "0.0" }
        if short == nil {
            result = build
        } else if build == nil {
            result = short
        } else if let short, let build {
            if short == build || short.hasPrefix(build) || short.hasSuffix(build) {
                result = short
            } else if build.hasPrefix(short) || build.hasSuffix(short) {
                result = build
            } else {
                let a = short.components(separatedBy: "."), b = build.components(separatedBy: ".")
                var same = true
                for i in 0..<min(a.count, b.count) where (a[i] as NSString).intValue != (b[i] as NSString).intValue {
                    same = false
                    break
                }
                result = same ? (a.count > b.count ? short : build) : short
            }
        }
        _version = result
        return result
    }

    var bundleSize: UInt64 {
        if let _bundleSize { return _bundleSize }
        var size: UInt64 = 0
        if let item = MDItemCreate(kCFAllocatorDefault, bundlePath as CFString) {
            size = (MDItemCopyAttribute(item, kMDItemFSSize) as? NSNumber)?.uint64Value ?? 0
        } else if let attrs = try? FileManager.default.attributesOfItem(atPath: bundlePath) {
            size = (attrs[.size] as? NSNumber)?.uint64Value ?? 0
        }
        if size == 0 { size = UNPath.diskSize(atPath: bundlePath) }
        _bundleSize = size
        return size
    }

    var lastUsedDate: Date? {
        if let cached = _lastUsedDate { return cached }
        var date: Date?
        if let item = MDItemCreate(kCFAllocatorDefault, bundlePath as CFString) {
            date = MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
        }
        _lastUsedDate = .some(date)
        return date
    }

    var totalSize: Int { fileItemGroup.reduce(0) { $0 + $1.totalSize } }

    var icon: NSImage {
        let image = NSWorkspace.shared.icon(forFile: bundlePath)
        image.size = NSSize(width: 32, height: 32)
        return image
    }

    var fileItemCount: Int { fileItemGroup.reduce(0) { $0 + $1.filePaths.count } }
    var isBundleItemDelected: Bool { (groupByType(.bundle)?.filePaths.count ?? 0) == 0 }
    var selectedCount: Int { fileItemGroup.reduce(0) { $0 + $1.selectedCount } }
    var selectedSize: Int { fileItemGroup.reduce(0) { $0 + $1.selectedSize } }

    var description: String {
        "bundleId:\(bundleID ?? "nil"), isScanComplete:\(isScanComplete), appName:\(appName ?? ""), showName:\(showName), version:\(version ?? ""), bundlePath:\(bundlePath), totalSize:\(totalSize)"
    }

    func groupByType(_ type: UNFileType) -> UNFileGroup? { fileItemGroup.first { $0.fileType == type } }

    func cleanDeletedItems() { fileItemGroup.forEach { $0.cleanDeletedItem() } }

    // MARK: Merging apps sharing a bundle ID

    /// Plain merge before any leftover scan: keep the most recently used (or newest major version) as the main entry.
    func simpleMerge(_ merged: UNLocalApp) {
        var replace = false
        let mine = lastUsedDate, theirs = merged.lastUsedDate
        if mine == nil && theirs == nil {
            replace = compareVersion(version, merged.version) == .orderedAscending
        } else if let mine, let theirs {
            replace = mine < theirs
        } else if mine == nil && theirs != nil {
            replace = true
        }
        let other: UNLocalApp
        if replace {
            other = copy()
            _appName = merged.appName
            _showName = merged.showName
            _executableName = merged.executableName
            _version = merged.version
            bundlePath = merged.bundlePath
            _lastUsedDate = .some(merged.lastUsedDate)
        } else {
            other = merged
        }
        if others == nil { others = [] }
        others?.append(other)
    }

    /// One of the two was not scanned yet: both need a new scan.
    func resetScanStateMerge(_ app: UNLocalApp) {
        isScanComplete = false
        app.isScanComplete = false
        simpleMerge(app)
        groups = nil
    }

    func bothScanCompleteMerge(_ app: UNLocalApp) {
        simpleMerge(app)
        for group in app.fileItemGroup {
            groupByType(group.fileType)?.merge(group)
        }
    }

    private func compareVersion(_ v1: String?, _ v2: String?) -> ComparisonResult {
        let a = Int((v1 ?? "").components(separatedBy: ".").first ?? "") ?? 0
        let b = Int((v2 ?? "").components(separatedBy: ".").first ?? "") ?? 0
        if b > a { return .orderedAscending }
        if b < a { return .orderedDescending }
        return .orderedSame
    }

    // MARK: Scanning

    private var appliesOfficialScanRules: Bool { scanType != .trashLeftover }

    private func official(_ results: [String]) -> [String] { appliesOfficialScanRules ? results : [] }

    private func stopped(_ scanType: UNAppScanType) -> Bool {
        scanType == .uninstall && UNLocalAppListManager.shared.stopScaning
    }

    func scanFileItems(_ scanType: UNAppScanType) {
        self.scanType = scanType
        var result: [UNFileGroup] = []
        // Predefined (brew-style) rules are not applied to Trash leftovers.
        if appliesOfficialScanRules { predefinedScanner.setScanApp((appName ?? "") + ".app") }
        if stopped(scanType) { return }
        pkgProvider?.searchAllItems()
        if stopped(scanType) { return }
        result.append(searchBundles())
        result.append(searchKext())
        result.append(searchFileSystem())
        result.append(searchPreferencePane())
        result.append(searchLoginItem())
        if stopped(scanType) { return }
        result.append(searchSupports())
        if stopped(scanType) { return }
        result.append(searchCaches())
        result.append(searchPreferences())
        if stopped(scanType) { return }
        result.append(searchStates())
        result.append(searchCrashReporters())
        result.append(searchLogs())
        result.append(searchSandboxs())
        result.append(searchLaunchDaemons(result))
        result.append(searchOthers())
        // Drop duplicate / nested paths (later groups lose to earlier ones).
        removeDup(result)
        groups = result
        if stopped(scanType) { return }
        isScanComplete = true
    }

    private func removeDup(_ groups: [UNFileGroup]) {
        for i in stride(from: groups.count - 1, through: 0, by: -1) {
            var kept: [UNFileItem] = []
            for item in groups[i].filePaths {
                var exists = false
                for j in stride(from: groups.count - 1, through: 0, by: -1) where j != i {
                    if Self.filepathExists(item, at: groups[j]) {
                        exists = true
                        break
                    }
                }
                if !exists { kept.append(item) }
            }
            groups[i].filePaths = kept
        }
        if let bundleGroup = groups.first(where: { $0.fileType == .bundle }), bundleGroup.filePaths.isEmpty {
            bundleGroup.addFileItem(UNFileItem(path: bundlePath, type: .bundle))
        }
    }

    /// Same path, or nested in an item of `group` (children of `item` are dropped from `group`).
    private static func filepathExists(_ item: UNFileItem, at group: UNFileGroup) -> Bool {
        if group.containsPath(item.path) { return true }
        let items = group.filePaths
        for idx in stride(from: items.count - 1, through: 0, by: -1) {
            let current = items[idx]
            if current.path.isParentPath(item.path) { return true }
            if item.path.isParentPath(current.path) { group.removeItem(at: idx) }
        }
        return false
    }

    private func items(_ paths: [String], _ type: UNFileType) -> [UNFileItem] {
        paths.map {
            let item = UNFileItem(path: $0, type: type)
            item.isSelected = type != .other
            return item
        }
    }

    private func group(_ type: UNFileType, _ items: [UNFileItem]) -> UNFileGroup {
        let group = UNFileGroup(type: type)
        group.filePaths = items
        return group
    }

    private func searchApplication() -> UNFileGroup { group(.bundle, items([bundlePath], .bundle)) }

    private func searchBundles() -> UNFileGroup {
        let application = searchApplication()
        for other in others ?? [] { application.merge(other.searchApplication()) }
        application.merge(group(.bundle, items(pkgProvider?.searchBundles() ?? [], .bundle)))
        return application
    }

    /// pkg results (paths) win over brew results (bundle IDs); only one kind is used.
    private func searchKext() -> UNFileGroup {
        let result = UNFileGroup(type: .kextWithPath)
        let pkg = pkgProvider?.scanKext() ?? []
        let predefined = official(predefinedScanner.scanKext())
        if !pkg.isEmpty {
            result.fileType = .kextWithPath
            result.filePaths = items(pkg, .kextWithPath)
        } else if !predefined.isEmpty {
            result.fileType = .kextWithBundleId
            result.filePaths = items(predefined, .kextWithBundleId)
        }
        return result
    }

    private func searchFileSystem() -> UNFileGroup { group(.fileSystem, items(pkgProvider?.searchFileSystem() ?? [], .fileSystem)) }

    private func searchPreferencePane() -> UNFileGroup {
        group(.preferencePane, items(pkgProvider?.searchPreferencePane() ?? [], .preferencePane))
    }

    private func searchLoginItem() -> UNFileGroup {
        var paths: [String] = []
        if let item = UNLoginItemManager.loginItem(at: bundlePath, in: loginItems) { paths.append(item.displayName) }
        return group(.loginItem, items(paths, .loginItem))
    }

    private func searchSupports() -> UNFileGroup {
        let g = UNFileGroup(type: .support)
        var all = Set(searchFiles(UNSearchPath.supportPaths, [.name, .bundleID, .company], nil, g))
        all.formUnion(official(predefinedScanner.scanSupports()))
        all.formUnion(pkgProvider?.scanSupports() ?? [])
        g.filePaths = removeDupInArray(items(Array(all), .support))
        return g
    }

    private func searchCaches() -> UNFileGroup {
        let g = UNFileGroup(type: .cache)
        var result = searchFiles(UNSearchPath.cachesPaths, [.name, .bundleID, .company], nil, g)
        result += official(predefinedScanner.scanCaches())
        g.filePaths = removeDupInArray(items(result, .cache))
        return g
    }

    private func searchPreferences() -> UNFileGroup {
        let g = UNFileGroup(type: .preference)
        var result = searchFiles(UNSearchPath.preferencesPaths, [.bundleID, .name], nil, g)
        result += official(predefinedScanner.scanPreferences())
        g.filePaths = removeDupInArray(items(result, .preference))
        return g
    }

    private func searchStates() -> UNFileGroup {
        let g = UNFileGroup(type: .state)
        var result = searchFiles(UNSearchPath.statePaths, [.bundleID], nil, g)
        result += official(predefinedScanner.scanStates())
        g.filePaths = removeDupInArray(items(result, .state))
        return g
    }

    private func searchCrashReporters() -> UNFileGroup {
        let g = UNFileGroup(type: .reporter)
        // "_<hex id or date>..." suffix of crash report names.
        var result = searchFiles(UNSearchPath.crashReportPaths, [.name, .bundleID, .company],
                                 "_(([0-9a-fA-F-]{5,})|([0-9]{4}(-[0-9]{1,2}){2})).*", g)
        result += official(predefinedScanner.scanCrashReporters())
        g.filePaths = removeDupInArray(items(result, .reporter))
        return g
    }

    private func searchLogs() -> UNFileGroup {
        let g = UNFileGroup(type: .log)
        var result = searchFiles(UNSearchPath.logPaths, [.name, .bundleID, .company], nil, g)
        result += official(predefinedScanner.scanLogs())
        g.filePaths = removeDupInArray(items(result, .log))
        return g
    }

    private func searchSandboxs() -> UNFileGroup {
        let g = UNFileGroup(type: .sandbox)
        var result = searchFiles(UNSearchPath.sandboxsPaths, [.bundleID], nil, g)
        result += containerFromPlist()
        result += official(predefinedScanner.scanSandboxs())
        g.filePaths = removeDupInArray(items(result, .sandbox))
        return g
    }

    private func path(_ path: String, isInside directory: String) -> Bool {
        guard !path.isEmpty, !directory.isEmpty else { return false }
        let p = UNPath.resolved(path), d = UNPath.resolved(directory)
        if p == d { return true }
        return p.hasPrefix(d.hasSuffix("/") ? d : d + "/")
    }

    private func isSystemInterpreterPath(_ path: String) -> Bool {
        let resolved = UNPath.resolved(path)
        return ["/usr/bin", "/bin", "/usr/sbin", "/sbin", "/usr/libexec"].contains { resolved == $0 || resolved.hasPrefix($0 + "/") }
    }

    private func programPaths(_ plist: [String: Any]) -> [String] {
        var paths: [String] = []
        if let program = plist["Program"] as? String, !program.isEmpty { paths.append(program) }
        if let args = plist["ProgramArguments"] as? [Any] {
            for case let p as String in args where !p.isEmpty && !paths.contains(p) { paths.append(p) }
        } else if let arg = plist["ProgramArguments"] as? String, !arg.isEmpty, !paths.contains(arg) {
            paths.append(arg)
        }
        return paths
    }

    /// For Trash leftovers a launchd plist belongs to the app only when its program lives in the
    /// bundle, or is an existing executable outside the Trash signed by the same team.
    private func trashLeftoverOwnsLaunchPlist(_ plistPath: String) -> Bool {
        guard let plist = NSDictionary(contentsOfFile: plistPath) as? [String: Any] else { return false }
        let trashDir = (UNPath.expand("~/.Trash") as NSString).standardizingPath
        let appTeam = UNTrashCodeSign.teamIDOfCode(atPath: bundlePath)
        for program in programPaths(plist) {
            let resolved = UNPath.resolved(program)
            if path(resolved, isInside: bundlePath) { return true }
            if isSystemInterpreterPath(resolved) { continue }
            if !FileManager.default.fileExists(atPath: resolved) { continue }
            if path(resolved, isInside: trashDir) { continue }
            if let appTeam, !appTeam.isEmpty, let exeTeam = UNTrashCodeSign.teamIDOfCode(atPath: resolved), exeTeam == appTeam {
                return true
            }
        }
        return false
    }

    private func searchLaunchDaemons(_ groups: [UNFileGroup]) -> UNFileGroup {
        let g = UNFileGroup(type: .daemon)
        let paths = UNSearchPath.daemonPaths
        // Exact matches.
        let exact = searchFiles(paths, [.bundleID], "\\.plist", g)
        var all = Set(exact)
        // Fuzzy matches, confirmed by the program path inside the plist.
        let fuzzy = searchFiles(paths, [.bundleID], ".{1,}\\.plist", g)
        var confirmed: [String] = []
        let fm = FileManager.default
        for plistPath in fuzzy {
            let dict = NSDictionary(contentsOfFile: plistPath) as? [String: Any]
            guard let program = dict?["Program"] ?? dict?["ProgramArguments"] else { continue }
            var exes: [String] = []
            if let array = program as? [Any] {
                for case let p as String in array where fm.fileExists(atPath: p) { exes.append(p) }
            } else if let p = program as? String, fm.fileExists(atPath: p) {
                exes.append(p)
            }
            outer: for exe in exes {
                for group in groups {
                    for item in group.filePaths where item.path == exe || item.path.isParentPath(exe) {
                        confirmed.append(plistPath)
                        break outer
                    }
                }
            }
        }
        if scanType == .trashLeftover {
            var owned = Set<String>()
            for candidate in Set(exact + fuzzy) where trashLeftoverOwnsLaunchPlist(candidate) { owned.insert(candidate) }
            for p in pkgProvider?.scanLaunchDaemons() ?? [] where trashLeftoverOwnsLaunchPlist(p) { owned.insert(p) }
            all = owned
        } else {
            all.formUnion(confirmed)
            all.formUnion(predefinedScanner.scanLaunchDaemons())
            all.formUnion(pkgProvider?.scanLaunchDaemons() ?? [])
        }
        g.filePaths = removeDupInArray(items(Array(all), .daemon))
        return g
    }

    private func searchOthers() -> UNFileGroup {
        let g = UNFileGroup(type: .other)
        let paths = ["/Library", UNPath.expand("~/Library"), "/Users/Shared", UNPath.expand("~/Library/WebKit")]
        let found = searchFiles(paths, [.company, .name, .bundleID], nil, g)
        let predefined = official(predefinedScanner.scanOthers())
        var set = Set(found)
        set.formUnion(predefined)
        set.formUnion(pkgProvider?.scanOthers() ?? [])
        // VMware virtual machines / Android Studio projects; not for Trash leftovers.
        if appliesOfficialScanRules { set.formUnion(searchCustomPath() ?? []) }
        removeSubPathIfExist(&set)
        let result = items(Array(set), .other)
        // "Other" is unchecked by default, except predefined results.
        for item in result where predefined.contains(item.path) { item.isSelected = true }
        g.filePaths = result
        return g
    }

    private func searchCustomPath() -> [String]? {
        if scanType == .trashLeftover { return nil }
        let fm = FileManager.default
        if bundleID == "com.vmware.fusion" {
            let dir = UNPath.expand("~/") + "/Virtual Machines.localized/"
            guard let names = try? fm.contentsOfDirectory(atPath: dir), !names.isEmpty else { return nil }
            return names.compactMap { name in
                let p = UNPath.join(dir, name)
                var isDir: ObjCBool = false
                fm.fileExists(atPath: p, isDirectory: &isDir)
                return isDir.boolValue && UNPath.ext(p) == "vmwarevm" ? p : nil
            }
        }
        if bundleID == "com.google.android.studio" {
            return androidStudioRecentProjects()
        }
        return nil
    }

    private func androidStudioRecentProjects() -> [String]? {
        let fm = FileManager.default
        var xmls: [String] = []
        for dir in [UNPath.expand("~/Library/Application Support/Google"), UNPath.expand("~/Library/Preferences")] {
            let predicate = NSPredicate(format: "SELF like %@", "AndroidStudio*")
            for match in ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).filter({ predicate.evaluate(with: $0) }) {
                let xml = "\(dir)/\(match)/options/recentProjects.xml"
                var isDir: ObjCBool = false
                if fm.fileExists(atPath: xml, isDirectory: &isDir), !isDir.boolValue { xmls.append(xml) }
            }
        }
        guard !xmls.isEmpty else { return nil }
        var set = Set<String>()
        for xml in xmls { set.formUnion(UNASRecentProjectsXMLParser().parseXML(atPath: xml) ?? []) }
        return Array(set)
    }

    /// Drop paths that contain another path of the set (e.g. ~/Library/Android and ~/Library/Android/sdk).
    private func removeSubPathIfExist(_ set: inout Set<String>) {
        let snapshot = set
        let remove = snapshot.filter { outer in snapshot.contains { $0 != outer && outer.contains($0) } }
        set.subtract(remove)
    }

    private func removeDupInArray(_ array: [UNFileItem]) -> [UNFileItem] {
        var result: [UNFileItem] = []
        for item in array {
            var skip = false
            for j in result.indices {
                if item.path == result[j].path || result[j].path.isParentPath(item.path) {
                    skip = true
                    break
                }
                if item.path.isParentPath(result[j].path) {
                    result[j] = item
                    skip = true
                    break
                }
            }
            if !skip { result.append(item) }
        }
        return result
    }

    /// Containers whose Container.plist points into this app's bundle.
    private func containerFromPlist() -> [String] {
        var result: [String] = []
        let fm = FileManager.default
        let containers = UNPath.expand("~/Library/Containers")
        for sub in (try? fm.contentsOfDirectory(atPath: containers)) ?? [] {
            autoreleasepool {
                let plistPath = UNPath.join(containers, UNPath.join(sub, "Container.plist"))
                guard let dict = NSDictionary(contentsOfFile: plistPath) as? [String: Any],
                      let info = dict["SandboxProfileDataValidationInfo"] as? [String: Any],
                      let params = info["SandboxProfileDataValidationParametersKey"] as? [String: Any] else { return }
                var dyldPaths: [String] = []
                if let s = params["application_dyld_paths"] as? String { dyldPaths = [s] }
                else if let a = params["application_dyld_paths"] as? [String] { dyldPaths = a }
                let bundle = params["application_bundle"] as? String
                if bundle == bundlePath { return }
                let dyldMatch = dyldPaths.contains { !bundlePath.isEmpty && $0.hasPrefix(bundlePath) }
                let bundleMatch = (bundle?.hasPrefix(bundlePath) ?? false) && dyldPaths.contains { $0.contains(bundlePath) }
                if dyldMatch || bundleMatch { result.append(UNPath.deletingLast(plistPath)) }
            }
        }
        return result
    }

    private struct SearchOptions: OptionSet {
        let rawValue: Int
        static let name = SearchOptions(rawValue: 1)
        static let bundleID = SearchOptions(rawValue: 2)
        static let company = SearchOptions(rawValue: 4)
    }

    private func matchedNameFromXML(_ group: UNFileGroup) -> String? {
        if scanType == .trashLeftover { return "" }
        for item in UNUninstallXMLParseManager.shared.uninstallItems where item.bundleId == bundleID {
            switch group.fileType {
            case .support: return item.applicationSupportName
            case .sandbox: return item.containerName
            case .cache: return item.cacheName
            case .preference: return item.preferenceName
            case .log: return item.logName
            case .other: return item.otherName
            case .reporter: return item.crashReporterName
            case .daemon: return item.launchServiceName
            default: return ""
            }
        }
        return ""
    }

    /// Escapes regex metacharacters; nil renders as "(null)" like the original string formatting.
    private static func regexEscape(_ s: String?) -> String {
        guard let s else { return "(null)" }
        return UNTrashInstalledMatch.regexEscape(s)
    }

    private static func squash(_ s: String?) -> String? { s?.replacingOccurrences(of: " ", with: "").lowercased() }

    /// Case and space insensitive match of the direct children of `paths` against the app's
    /// names (`.name`), bundle ID (`.bundleID`) or "<company>/<name>" (`.company`).
    private func searchFiles(_ paths: [String], _ options: SearchOptions, _ suffixRegex: String?, _ group: UNFileGroup) -> [String] {
        var result: [String] = []
        let fm = FileManager.default
        let show = Self.squash(showName)
        let bundleName = Self.squash(appName)
        let exe = Self.squash(executableName)
        let matchBundle = Self.squash(bundleID)
        let xmlName = Self.squash(matchedNameFromXML(group))
        let footer = (suffixRegex?.isEmpty == false) ? suffixRegex! : "(\\..*){0,}\\b"
        let nameRegex: String
        if let xmlName, !xmlName.isEmpty {
            nameRegex = "\\b((\(Self.regexEscape(xmlName)))|(\(Self.regexEscape(bundleName)))|(\(Self.regexEscape(exe)))|(\(Self.regexEscape(show))))\(footer)"
        } else {
            nameRegex = "\\b((\(Self.regexEscape(bundleName)))|(\(Self.regexEscape(exe)))|(\(Self.regexEscape(show))))\(footer)"
        }
        let namePred = NSPredicate(format: "SELF MATCHES %@", nameRegex)
        let bundleIDRegex: String
        if options.contains(.bundleID), let xmlName, !xmlName.isEmpty {
            bundleIDRegex = "\\b(\\w+\\.)?((\(Self.regexEscape(matchBundle)))|(\(Self.regexEscape(xmlName))))\(footer)"
        } else {
            bundleIDRegex = "\\b(\\w+\\.)?(\(Self.regexEscape(matchBundle)))\(footer)"
        }
        let bundleIDPred = NSPredicate(format: "SELF MATCHES %@", bundleIDRegex)

        var company: String?
        if let parts = bundleID?.components(separatedBy: "."), parts.count == 3 { company = Self.squash(parts[1]) }
        if bundleID == "com.jetbrains.apps.activator" { company = "jetbrains" }

        // MacBooster keeps a second support folder "MacBoosterAB".
        if group.fileType == .support, appliesOfficialScanRules, appName?.contains("MacBooster") == true {
            let p = UNPath.join(UNPath.expand("~/Library/Application Support"), "MacBoosterAB")
            if fm.fileExists(atPath: p) { result.append(p) }
        }

        for base in paths {
            for sub in (try? fm.contentsOfDirectory(atPath: base)) ?? [] {
                let subPath = UNPath.join(base, sub)
                let matchSub = Self.squash(sub) ?? ""
                if options.contains(.name), namePred.evaluate(with: matchSub) {
                    result.append(subPath)
                    continue
                }
                if options.contains(.bundleID), bundleIDPred.evaluate(with: matchSub) {
                    result.append(subPath)
                    continue
                }
                if options.contains(.company), let company, matchSub == company {
                    for third in (try? fm.contentsOfDirectory(atPath: subPath)) ?? [] {
                        let matchThird = Self.squash(third) ?? ""
                        if namePred.evaluate(with: matchThird) || bundleIDPred.evaluate(with: matchThird) {
                            result.append(UNPath.join(subPath, third))
                        }
                    }
                }
            }
        }
        return result
    }

    // MARK: Removing

    /// Removes the selected items on a background queue, posting `UNUninstallNotice.deleteProgress`
    /// (object = self). See `UNLeftoverRemover` for what happens to each kind of item.
    func delSelectedItem() {
        let progressMax = selectedCount + fileItemGroup.count
        DispatchQueue.global().async {
            var count = 0
            self.lastPostDate = Date()
            var bundleTotal = 0
            var work: [(UNFileGroup, [UNFileItem])] = []
            for group in self.fileItemGroup {
                if group.fileType == .bundle { bundleTotal = group.filePaths.count }
                work.append((group, group.filePaths.filter(\.isSelected)))
            }
            // pkg receipts are forgotten (admin) only when every copy of the app goes away.
            let selectedBundles = work.first { $0.0.fileType == .bundle }?.1 ?? []
            let forgetPkg = bundleTotal > 0 && selectedBundles.count == bundleTotal ? self.pkgProvider?.pkgBundleId : nil
            self.postProgress(0, progressMax, finished: false)
            let removed = UNLeftoverRemover().remove(work.flatMap { $0.1 }, forgetPkg: forgetPkg,
                                                     whenGone: selectedBundles.map(\.path))
            var removedBundles: [UNFileItem] = []
            for (group, selected) in work {
                self.postProgress(count, progressMax, finished: false)
                count += 1
                for item in selected where removed.contains(ObjectIdentifier(item)) {
                    item.isDeleted = true
                    group.removeItem(item)
                    if item.type == .bundle { removedBundles.append(item) }
                    self.postProgress(count, progressMax, finished: false)
                    count += 1
                }
            }
            self.clearLeftoverThings(removedBundles, bundleTotal: bundleTotal)
            self.postProgress(progressMax, progressMax, finished: true)
        }
    }

    /// After the app is gone: unpin it from the Dock (the pkg receipt is handled by the remover).
    private func clearLeftoverThings(_ removedBundles: [UNFileItem], bundleTotal: Int) {
        guard !removedBundles.isEmpty, bundleTotal > 0 else { return }
        removedBundles.forEach(removeIconFromDock)
    }

    private func postProgress(_ value: Int, _ max: Int, finished: Bool) {
        let progress = max > 0 ? Float(value) / Float(max) : 1
        // Keep posts at least 20 ms apart so the progress animation never goes backwards.
        while let last = lastPostDate, last.timeIntervalSinceNow > -0.02 { usleep(20_000) }
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: UNUninstallNotice.deleteProgress, object: self, userInfo: [
                UNUninstallNotice.keyDelProgress: progress,
                UNUninstallNotice.keyIsDelFinished: finished,
            ])
        }
        lastPostDate = Date()
    }

    /// Removes persistent Dock tiles pointing at the removed bundle (or a same-named app when it was in the Trash).
    private func removeIconFromDock(_ item: UNFileItem) {
        let dock = "com.apple.dock" as CFString
        CFPreferencesAppSynchronize(dock)
        guard let apps = CFPreferencesCopyAppValue("persistent-apps" as CFString, dock) as? [Any] else { return }
        var remove = IndexSet()
        let fm = FileManager.default
        for (index, info) in apps.enumerated() {
            guard let tile = (info as? [String: Any])?["tile-data"] as? [String: Any],
                  let file = tile["file-data"] as? [String: Any],
                  let urlString = file["_CFURLString"] as? String,
                  let filePath = URL(string: urlString)?.path else { continue }
            let dockName = UNPath.deletingExt(UNPath.lastComponent(filePath)).lowercased()
            let app = (appName ?? "").lowercased(), exe = (executableName ?? "").lowercased()
            if filePath.hasPrefix(item.path) {
                remove.insert(index)
            } else if (item.path as NSString).abbreviatingWithTildeInPath.hasPrefix("~/.Trash"), !fm.fileExists(atPath: filePath),
                      app.hasPrefix(dockName) || exe.hasPrefix(dockName) || dockName.hasPrefix(app) || dockName.hasPrefix(exe)
                        || UNPath.lastComponent(item.path).lowercased().hasPrefix(dockName) {
                remove.insert(index)
            }
        }
        guard !remove.isEmpty else { return }
        let kept = apps.enumerated().filter { !remove.contains($0.offset) }.map(\.element)
        CFPreferencesSetAppValue("persistent-apps" as CFString, kept as CFArray, dock)
        CFPreferencesAppSynchronize(dock)
        _ = KXShellExcuteHelper.executeLaunchPath("/usr/bin/killall", arguments: ["Dock"])
    }
}

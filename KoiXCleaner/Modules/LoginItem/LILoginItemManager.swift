// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
// LSSharedFileList globals predate Swift concurrency annotations.
@preconcurrency import CoreServices
import ServiceManagement

// Port of KXAppLoginItemManage (KXLoginItemManager, KXBaseLoginItem, KXAppLoginItem,
// KXAppLaunchItem, KXLoginItemCacheHelper, KXLocalApp, KXLocalAppHelper).

enum LILoginItemType {
    case systemItem
    case appItem
    case service
}

enum LILaunchServiceDomainType {
    case system
    case user
}

/// Port of KXLoginItemCacheHelper: "disabled by user" flags kept in the app's user defaults.
final class LILoginItemCacheHelper {
    nonisolated(unsafe) static let shared = LILoginItemCacheHelper()
    private var dict: [String: [String: Any]] = [:]
    private let lock = NSLock()

    func value(forKey cacheKey: String, uid: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return (load(cacheKey)[uid] as? Bool) ?? false
    }

    /// Returns true when the stored value changed.
    func set(_ value: Bool, forKey cacheKey: String, uid: String) {
        lock.lock(); defer { lock.unlock() }
        var sub = load(cacheKey)
        let last = (sub[uid] as? Bool) ?? false
        if value { sub[uid] = true } else { sub.removeValue(forKey: uid) }
        dict[cacheKey] = sub
        if last != value { UserDefaults.standard.set(sub, forKey: cacheKey) }
    }

    private func load(_ key: String) -> [String: Any] {
        if let sub = dict[key] { return sub }
        let sub = UserDefaults.standard.dictionary(forKey: key) ?? [:]
        dict[key] = sub
        return sub
    }
}

/// Port of KXBaseLoginItem (also used as-is for "system" login items).
class LIBaseLoginItem {
    var appPath: String?
    var appName: String?
    var loginItemType: LILoginItemType = .systemItem
    var isEnable = false

    init(appPath: String?, type: LILoginItemType = .systemItem) {
        self.appPath = appPath
        appName = appPath.map(UNPath.lastComponent)
        loginItemType = type
    }

    /// Unique identifier used for the "disabled by user" cache.
    var uid: String? { (appPath?.isEmpty == false) ? appPath : nil }
    var cacheKey: String { "KXBaseLoginItemCacheKey" }

    var isDisabledByUser: Bool {
        get { uid.map { LILoginItemCacheHelper.shared.value(forKey: cacheKey, uid: $0) } ?? false }
        set { if let uid { LILoginItemCacheHelper.shared.set(newValue, forKey: cacheKey, uid: uid) } }
    }

    func disableLoginItem() {
        let manager = LILoginItemManager.shared
        switch loginItemType {
        case .systemItem: if let appPath { manager.removeSystemLoginItem(appPath: appPath) }
        case .appItem: if let id = (self as? LIAppLoginItem)?.loginItemBundleId { manager.disableAppLoginItem(bundleId: id) }
        case .service: if let item = self as? LIAppLaunchItem { manager.disableLaunchItem(item) }
        }
    }

    func enableLoginItem() {
        let manager = LILoginItemManager.shared
        switch loginItemType {
        case .systemItem: if let appPath { manager.addSystemLoginItem(appPath: appPath) }
        case .appItem: if let id = (self as? LIAppLoginItem)?.loginItemBundleId { manager.enableAppLoginItem(bundleId: id) }
        case .service: if let item = self as? LIAppLaunchItem { manager.enableLaunchItem(item) }
        }
    }
}

/// Port of KXAppLoginItem: a helper app in <App>/Contents/Library/LoginItems.
final class LIAppLoginItem: LIBaseLoginItem {
    var loginItemPath: String
    var loginItemAppName: String
    private var infoDict: [String: Any]?

    init(appPath: String, loginItemPath: String, type: LILoginItemType) {
        self.loginItemPath = loginItemPath
        loginItemAppName = UNPath.lastComponent(loginItemPath)
        super.init(appPath: appPath, type: type)
        let infoPath = loginItemPath + "/Contents/Info.plist"
        if FileManager.default.fileExists(atPath: infoPath) { infoDict = NSDictionary(contentsOfFile: infoPath) as? [String: Any] }
        if infoDict == nil { infoDict = Bundle(path: loginItemPath)?.infoDictionary }
    }

    var loginItemBundleId: String? {
        let id = infoDict?[kCFBundleIdentifierKey as String] as? String
        return (id?.isEmpty == false) ? id : nil
    }

    override var uid: String? { loginItemBundleId }
    override var cacheKey: String { "KXAppLoginItemCacheKey" }
}

/// Port of KXAppLaunchItem: a launchd plist.
final class LIAppLaunchItem: LIBaseLoginItem {
    static let programArgumentsKey = "ProgramArguments"
    static let labelKey = "Label"

    var filePath: String
    var fileName: String
    var label = ""
    var domainType: LILaunchServiceDomainType

    init(launchFilePath path: String, type: LILoginItemType) {
        filePath = path
        fileName = UNPath.lastComponent(path)
        domainType = path.contains("/Library/LaunchDaemons") ? .system : .user
        super.init(appPath: nil, type: type)
        appName = nil
    }

    override var uid: String? { filePath.isEmpty ? nil : filePath }
    override var cacheKey: String { "KXAppLaunchItemCacheKey" }
}

/// Port of KXLocalApp.
final class LILocalApp {
    let bundlePath: String
    private(set) lazy var infoDict: [String: Any]? = {
        let infoPath = bundlePath + "/Contents/Info.plist"
        if FileManager.default.fileExists(atPath: infoPath), let dict = NSDictionary(contentsOfFile: infoPath) as? [String: Any] { return dict }
        return Bundle(path: bundlePath)?.infoDictionary
    }()

    init(bundlePath: String) { self.bundlePath = bundlePath }

    var bundleId: String? {
        let id = infoDict?[kCFBundleIdentifierKey as String] as? String
        return (id?.isEmpty == false) ? id : nil
    }

    var appName: String { UNPath.lastComponent(bundlePath) }
}

/// Port of KXLocalAppHelper: apps under /Applications, ~/Applications, ~/Downloads, ~/Desktop, ~/Documents
/// (read once per process, like the original singleton).
final class LILocalAppHelper {
    nonisolated(unsafe) static let shared = LILocalAppHelper()
    private let scanPaths = ["/Applications", UNPath.expand("~/Applications"), UNPath.expand("~/Downloads"),
                             UNPath.expand("~/Desktop"), UNPath.expand("~/Documents")]
    private(set) lazy var localApps: [LILocalApp] = {
        var results: [String] = []
        for path in scanPaths { scan(path, &results, depth: 0) }
        return results.map(LILocalApp.init(bundlePath:))
    }()

    private func scan(_ start: String, _ results: inout [String], depth: Int) {
        guard depth <= 3 else { return }
        var path = start
        var st = stat()
        guard lstat(path, &st) == 0 else { return }
        if (st.st_mode & S_IFMT) == S_IFLNK {
            guard let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: path) else { return }
            if scanPaths.contains(where: { destination.hasPrefix($0) }) { return }
            path = destination
        } else if (st.st_mode & S_IFMT) != S_IFDIR {
            return
        }
        if NSWorkspace.shared.isFilePackage(atPath: path) {
            if UNPath.ext(path).lowercased() == "app", fileValid(path) { results.append(path) }
        } else {
            for child in (try? FileManager.default.contentsOfDirectory(atPath: path)) ?? [] {
                scan(UNPath.join(path, child), &results, depth: depth + 1)
            }
        }
    }

    private func fileValid(_ filePath: String) -> Bool {
        guard FileManager.default.fileExists(atPath: filePath) else { return false }
        let home = NSHomeDirectory()
        if !filePath.hasPrefix(home) && !filePath.hasPrefix("/Applications/") { return false }
        if filePath.hasPrefix(home + "/.Trash/") || filePath.hasPrefix(home + "/Library/")
            || filePath.hasPrefix(home + "/Applications/CrossOver/") { return false }
        if filePath.range(of: "/build/", options: .caseInsensitive) != nil { return false }
        if filePath.range(of: "\\/Applications \\(Parallels\\)\\/", options: .regularExpression) != nil { return false }
        var parent = UNPath.deletingLast(filePath)
        while (parent as NSString).pathComponents.count > 2 {
            if !UNPath.ext(parent).isEmpty && NSWorkspace.shared.isFilePackage(atPath: parent) { return false }
            parent = UNPath.deletingLast(parent)
        }
        return UNPath.ext(filePath).lowercased() == "app"
    }
}

/// Port of KXLoginItemManager; the delegate methods of KXLoginItemManageViewController are folded in
/// (system launchd items go through McCoreFunction / KXPrivileged).
/// Stateless apart from constants, so it is safe to call from any queue.
final class LILoginItemManager: Sendable {
    static let shared = LILoginItemManager()

    /// FinalShell's bundle ID is just "st".
    private static let finalShellBundleId = "st"
    private let launchServiceDirectories = ["/Library/LaunchDaemons", "/Library/LaunchAgents", UNPath.expand("~/Library/LaunchAgents")]

    // MARK: App login items

    /// Helpers in <App>/Contents/Library/LoginItems. From macOS 13 only the app itself can register
    /// those (SMAppService), so nothing is listed there, as in the original.
    func getAppLoginItems() -> [LIAppLoginItem] {
        guard ProcessInfo.processInfo.operatingSystemVersion.majorVersion < 13 else { return [] }
        var result: [LIAppLoginItem] = []
        let fm = FileManager.default
        for app in LILocalAppHelper.shared.localApps {
            if needFilterLoginItem(app.bundleId) { continue }
            let dir = app.bundlePath + "/Contents/Library/LoginItems"
            guard fm.fileExists(atPath: dir) else { continue }
            for name in (try? fm.contentsOfDirectory(atPath: dir)) ?? [] where name.contains(".app") {
                let item = LIAppLoginItem(appPath: app.bundlePath, loginItemPath: dir + "/" + name, type: .appItem)
                guard let id = item.loginItemBundleId else { continue }
                item.isEnable = appLoginItemIsEnabled(bundleId: id)
                // A failed disable, or a helper that re-enables itself.
                if item.isEnable { item.isDisabledByUser = false }
                result.append(item)
            }
        }
        return result
    }

    func enableAppLoginItem(bundleId: String) {
        guard let plist = createPlistFile(bundleId: bundleId) else { return }
        runLaunchctl(["load", "-w", plist])
        try? FileManager.default.removeItem(atPath: plist)
    }

    func disableAppLoginItem(bundleId: String) {
        guard let plist = createPlistFile(bundleId: bundleId) else { return }
        runLaunchctl(["unload", "-w", plist])
        try? FileManager.default.removeItem(atPath: plist)
    }

    /// A launchd job built from LIloginItem_template.plist pointing at the helper app.
    private func createPlistFile(bundleId: String) -> String? {
        guard let appPath = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId)?.path,
              let template = Bundle.main.url(forResource: "LIloginItem_template", withExtension: "plist"),
              let dict = NSMutableDictionary(contentsOf: template),
              var arguments = dict["ProgramArguments"] as? [Any], !arguments.isEmpty else { return nil }
        arguments[0] = appPath
        dict["ProgramArguments"] = arguments
        dict["Label"] = bundleId
        dict["WorkingDirectory"] = UNPath.deletingLast(appPath)
        guard let caches = NSSearchPathForDirectoriesInDomains(.cachesDirectory, .userDomainMask, true).first else { return nil }
        let path = UNPath.join(caches, bundleId) + ".plist"
        return dict.write(toFile: path, atomically: true) ? path : nil
    }

    private func appLoginItemIsEnabled(bundleId: String) -> Bool {
        SMJobCopyDictionary(kSMDomainUserLaunchd, bundleId as CFString)?.takeRetainedValue() != nil
    }

    // MARK: System login items (System Settings > Login Items)

    private func sessionList() -> LSSharedFileList? {
        LSSharedFileListCreate(nil, kLSSharedFileListSessionLoginItems.takeUnretainedValue(), nil)?.takeRetainedValue()
    }

    private func snapshot(_ list: LSSharedFileList) -> [LSSharedFileListItem] {
        var seed: UInt32 = 0
        return LSSharedFileListCopySnapshot(list, &seed)?.takeRetainedValue() as? [LSSharedFileListItem] ?? []
    }

    func getSystemLoginItems() -> [LIBaseLoginItem] {
        guard let list = sessionList() else { return [] }
        var result: [LIBaseLoginItem] = []
        for item in snapshot(list) {
            guard let resolved = LSSharedFileListItemCopyResolvedURL(item, 0, nil)?.takeRetainedValue() else { continue }
            let loginItem = LIBaseLoginItem(appPath: (resolved as URL).path, type: .systemItem)
            loginItem.isEnable = true
            loginItem.isDisabledByUser = false
            result.append(loginItem)
        }
        return result
    }

    func addSystemLoginItem(appPath: String) {
        guard let list = sessionList() else { return }
        _ = LSSharedFileListInsertItemURL(list, kLSSharedFileListItemLast.takeUnretainedValue(), nil, nil,
                                          URL(fileURLWithPath: appPath) as CFURL, nil, nil)
    }

    func removeSystemLoginItem(appPath: String) {
        guard let list = sessionList() else { return }
        for item in snapshot(list) {
            guard let resolved = LSSharedFileListItemCopyResolvedURL(item, 0, nil)?.takeRetainedValue() else { continue }
            if (resolved as URL).path.hasPrefix(appPath) {
                LSSharedFileListItemRemove(list, item)
                break
            }
        }
    }

    // MARK: Launch services

    func getLaunchServiceItems() -> [LIAppLaunchItem] {
        let fm = FileManager.default
        var result: [LIAppLaunchItem] = []
        // `launchctl list` once per pass (user domain status).
        let userList = runLaunchctlOutput(["list"]) ?? ""
        for directory in launchServiceDirectories {
            for fileName in (try? fm.contentsOfDirectory(atPath: directory)) ?? [] {
                if needFilterFile(fileName) { continue }
                let filePath = UNPath.join(directory, fileName)
                // The plist may have been edited by hand.
                guard let dict = NSDictionary(contentsOfFile: filePath) as? [String: Any], !dict.isEmpty,
                      let label = dict[LIAppLaunchItem.labelKey] as? String, !label.isEmpty else { continue }
                let item = LIAppLaunchItem(launchFilePath: filePath, type: .service)
                item.label = label
                item.isEnable = serviceIsEnabled(item, userList: userList)
                if item.isEnable { item.isDisabledByUser = false }
                // Match with an app: bundle ID in the file name first, then the program inside an .app.
                if let app = appInfo(forFileName: fileName) {
                    item.appName = app.appName
                    item.appPath = app.bundlePath
                } else {
                    guard let args = dict[LIAppLaunchItem.programArgumentsKey] as? [Any], let program = args.first as? String,
                          !program.isEmpty else { continue }
                    if program.contains(".app/") || program.hasSuffix("app"), let range = program.range(of: ".app") {
                        let appPath = String(program[..<range.upperBound])
                        item.appPath = appPath
                        item.appName = UNPath.lastComponent(appPath)
                    }
                }
                result.append(item)
            }
        }
        return result
    }

    private func needFilterFile(_ fileName: String) -> Bool {
        let name = fileName.lowercased()
        return ["org.koix.cleaner.", "org.koix.cleaner.monitor", "com.teamviewer", "com.xk72.charles", "com.cisco.anyconnect"]
            .contains { name.contains($0) }
    }

    private func needFilterLoginItem(_ bundleId: String?) -> Bool {
        bundleId == KXConstants.mainBundleID || bundleId == KXConstants.monitorBundleID
    }

    private func appInfo(forFileName fileName: String) -> LILocalApp? {
        let lowerFile = fileName.lowercased()
        for app in LILocalAppHelper.shared.localApps {
            guard let id = app.bundleId, !id.isEmpty else { continue }
            if id == Self.finalShellBundleId {
                // Stricter match for the "st" bundle ID.
                if lowerFile.hasPrefix(Self.finalShellBundleId + ".") { return app }
            } else if UNPath.deletingExt(lowerFile).contains(id.lowercased()) {
                return app
            }
        }
        return nil
    }

    private func serviceIsEnabled(_ item: LIAppLaunchItem, userList: String) -> Bool {
        switch item.domainType {
        case .system: return McCoreFunction.shareCoreFuction().getLaunchSystemStatusWithlabel(item.label)
        case .user: return !item.label.isEmpty && userList.contains(item.label)
        }
    }

    func disableLaunchItem(_ item: LIAppLaunchItem) {
        switch item.domainType {
        case .system:
            McCoreFunction.shareCoreFuction().disableLaunchSystemWithFilePath(item.filePath, label: item.label)
        case .user:
            guard !item.label.isEmpty, !item.filePath.isEmpty else { return }
            runLaunchctl(["disable", "gui/\(getuid())/\(item.label)"])
            runLaunchctl(["unload", item.filePath])
        }
    }

    func enableLaunchItem(_ item: LIAppLaunchItem) {
        switch item.domainType {
        case .system:
            McCoreFunction.shareCoreFuction().enableLaunchSystemWithFilePath(item.filePath, label: item.label)
        case .user:
            guard !item.label.isEmpty, !item.filePath.isEmpty else { return }
            if runLaunchctl(["enable", "gui/\(getuid())/\(item.label)"]) == 0 {
                runLaunchctl(["load", item.filePath])
            }
        }
    }

    /// Several system-domain changes with one admin prompt (same checks as McCoreFunction's
    /// enable/disableLaunchSystemWithFilePath, which would prompt once per item).
    func applySystemChanges(_ changes: [(item: LIAppLaunchItem, enable: Bool)]) {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_")
        var lines: [String] = []
        for (item, enable) in changes {
            let path = item.filePath, label = item.label
            guard path.hasPrefix("/Library/LaunchDaemons/") || path.hasPrefix("/Library/LaunchAgents/"), !path.contains(".."),
                  !label.isEmpty, label.unicodeScalars.allSatisfy({ allowed.contains($0) }),
                  FileManager.default.fileExists(atPath: path) else { continue }
            let target = KXPrivileged.quote("system/" + label), plist = KXPrivileged.quote(path)
            lines.append(enable ? "/bin/launchctl enable \(target) && /bin/launchctl load \(plist)"
                                : "/bin/launchctl disable \(target) && /bin/launchctl unload \(plist)")
        }
        guard !lines.isEmpty else { return }
        lines.append("true")
        KXPrivileged.runShell(lines.joined(separator: "\n"),
                              prompt: KXText("需要管理员权限以更改系统启动项。", "Administrator permission is needed to change system launch items."))
    }

    @discardableResult
    private func runLaunchctl(_ arguments: [String]) -> Int32 {
        KXShellExcuteHelper.run("/bin/launchctl", arguments).status
    }

    private func runLaunchctlOutput(_ arguments: [String]) -> String? {
        KXShellExcuteHelper.run("/bin/launchctl", arguments).output
    }
}

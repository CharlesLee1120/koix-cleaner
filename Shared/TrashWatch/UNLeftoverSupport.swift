// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
// LSSharedFileList globals predate Swift concurrency annotations.
@preconcurrency import CoreServices
import Security

// Helpers used by the leftover scanner (UNLocalApp). Ports of KXSearchPath,
// KXPredefinedScaned, PkgUninstallManager/Provider/FileNode, KXUninstallXMLParseManager,
// KXASRecentProjectsXMLParse, KXTrashCodeSign, KXTrashAppIdentity, KXUninstallTrustLevel and
// KXCoreFunction's LoginItemManager. Shared by the Uninstaller module and the trash watcher.

// MARK: - Small path / string helpers

enum UNPath {
    static func expand(_ path: String) -> String { (path as NSString).expandingTildeInPath }
    static func join(_ a: String, _ b: String) -> String { (a as NSString).appendingPathComponent(b) }
    static func lastComponent(_ p: String) -> String { (p as NSString).lastPathComponent }
    static func deletingLast(_ p: String) -> String { (p as NSString).deletingLastPathComponent }
    static func ext(_ p: String) -> String { (p as NSString).pathExtension }
    static func deletingExt(_ p: String) -> String { (p as NSString).deletingPathExtension }
    static func resolved(_ p: String) -> String { ((p as NSString).standardizingPath as NSString).resolvingSymlinksInPath }

    /// Port of NSFileManager -diskSizeAtPath: (allocated blocks, symlinks not followed).
    static func diskSize(atPath path: String) -> UInt64 {
        var total: UInt64 = 0
        var queue = [path]
        let fm = FileManager.default
        while let full = queue.popLast() {
            autoreleasepool {
                var st = stat()
                guard lstat(full, &st) == 0 else { return }
                if (st.st_mode & S_IFMT) == S_IFDIR {
                    for child in (try? fm.contentsOfDirectory(atPath: full)) ?? [] {
                        queue.append(join(full, child))
                    }
                } else {
                    total += UInt64(max(st.st_blocks, 0)) * 512
                }
            }
        }
        return total
    }

    /// Port of -[NSString versionString]: first "\d+(\.\d+)*" match.
    static func versionString(_ s: String?) -> String? {
        guard let s, let range = s.range(of: "\\d+(\\.\\d+)*", options: .regularExpression) else { return nil }
        return String(s[range])
    }
}

/// Port of KXUninstallTrustLevel.h: only /Applications is a trusted location.
func UNUninstallPathIsTrusted(_ path: String?) -> Bool {
    guard let path, !path.isEmpty else { return false }
    return path.hasPrefix("/Applications/")
}

/// Merge key = trust level + bundle ID, so a forged copy in a user-writable folder
/// never merges into the real app's uninstall unit.
func UNUninstallMergeKey(_ bundleID: String, _ bundlePath: String?) -> String {
    "\(UNUninstallPathIsTrusted(bundlePath) ? "T" : "U"):\(bundleID)"
}

// MARK: - KXSearchPath

enum UNSearchPath {
    static var supportPaths: [String] { ["/Library/Application Support", UNPath.expand("~/Library/Application Support")] }
    static var cachesPaths: [String] {
        let t = NSTemporaryDirectory()
        let c = UNPath.join(UNPath.deletingLast(t), "C")
        return ["/Library/Caches", UNPath.expand("~/Library/Caches"), t, c]
    }
    static var preferencesPaths: [String] { ["/Library/Preferences", UNPath.expand("~/Library/Preferences")] }
    static var statePaths: [String] { [UNPath.expand("~/Library/Saved Application State")] }
    static var crashReportPaths: [String] {
        ["/Library/Application Support/CrashReporter", "/Library/Logs/DiagnosticReports",
         UNPath.expand("~/Library/Application Support/CrashReporter"), UNPath.expand("~/Library/Logs/DiagnosticReports")]
    }
    static var logPaths: [String] { ["/Library/Logs", UNPath.expand("~/Library/Logs")] }
    static var sandboxsPaths: [String] { [UNPath.expand("~/Library/Containers")] }
    static var daemonPaths: [String] {
        ["/Library/LaunchAgents", "/Library/LaunchDaemons", "/Library/StartupItems",
         UNPath.expand("~/Library/LaunchAgents"), UNPath.expand("~/Library/LaunchDaemons")]
    }
}

// MARK: - KXPredefinedScaned

/// Port of KXPredefinedScaned (brew "zap"/"uninstall" style rules). As in the original, no rule
/// file is ever loaded (`_curAppSettings` stays nil), so every scan returns an empty list; the
/// matching algorithm is kept for completeness.
final class UNPredefinedScanner {
    private enum Kind: String {
        case support, caches, prefs, state, crash, log, sandbox, other, launchctl, signal, kext, loginItem = "login_item"
    }
    private var settings: [String: Any]?
    private var sorted: [Kind: [String]] = [:]

    func setScanApp(_ appName: String) {
        sorted = sortPaths(settings)
    }

    func scanSupports() -> [String] { scan(.support) }
    func scanCaches() -> [String] { scan(.caches) }
    func scanPreferences() -> [String] { scan(.prefs) }
    func scanStates() -> [String] { scan(.state) }
    func scanCrashReporters() -> [String] { scan(.crash) }
    func scanLogs() -> [String] { scan(.log) }
    func scanSandboxs() -> [String] { scan(.sandbox) }
    func scanLaunchDaemons() -> [String] { scan(.launchctl) }
    func scanOthers() -> [String] { scan(.other) }
    func scanLoginItem() -> [String] { sorted[.loginItem] ?? [] }
    func scanKext() -> [String] { sorted[.kext] ?? [] }
    func scanSignal() -> [String] {
        Array(Set((sorted[.signal] ?? []).filter { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty }))
    }

    private func scan(_ kind: Kind) -> [String] {
        var set = Set<String>()
        for settingPath in sorted[kind] ?? [] {
            set.formUnion(match(settingPath, parent: "/"))
        }
        return Array(set)
    }

    /// Matches one path component per call, recursing for the rest (`*`, `#{..}`, `$(..)` are wildcards).
    private func match(_ settingPath: String, parent: String) -> [String] {
        let components = (settingPath as NSString).pathComponents
        guard let first = components.first else { return [] }
        let fm = FileManager.default
        let isVar = first.contains("#") || first.contains("*") || first.contains("$")
        if !isVar && components.count == 1 {
            return fm.fileExists(atPath: UNPath.join(parent, first)) ? [first] : []
        }
        var matches: [String]
        if isVar {
            let regex = regexFromSettingPath(first)
            let predicate = NSPredicate(format: "SELF MATCHES %@", regex)
            matches = ((try? fm.contentsOfDirectory(atPath: parent)) ?? []).filter { predicate.evaluate(with: $0) }
        } else {
            matches = [first]
        }
        if components.count == 1 { return matches }
        let remain = NSString.path(withComponents: Array(components.dropFirst()))
        var result: [String] = []
        for m in matches {
            for sub in match(remain, parent: UNPath.join(parent, m)) {
                result.append(UNPath.join(m, sub))
            }
        }
        return result
    }

    private func regexFromSettingPath(_ path: String) -> String {
        var s = path.replacingOccurrences(of: ".", with: "\\.")
        s = s.replacingOccurrences(of: "*", with: "\\S*")
        s = s.replacingOccurrences(of: "#\\{.*\\}", with: "\\\\S+", options: .regularExpression)
        s = s.replacingOccurrences(of: "\\$\\(.*\\)", with: "\\\\S+", options: .regularExpression)
        return s
    }

    private func sortPaths(_ settings: [String: Any]?) -> [Kind: [String]] {
        var result: [Kind: [String]] = [:]
        guard let settings else { return result }
        func strings(_ value: Any?) -> [String] {
            if let s = value as? String { return [s] }
            return value as? [String] ?? []
        }
        let zap = settings["zap"] as? [String: Any]
        let uninstall = settings["uninstall"] as? [String: Any]
        var paths: [String] = []
        if let zap {
            paths += strings(zap["trash"]) + strings(zap["rmdir"]) + strings(zap["delete"])
        }
        if uninstall != nil, let zap { // the original reads `zap` again here
            paths += strings(zap["trash"]) + strings(zap["rmdir"]) + strings(zap["delete"])
        }
        func isPath(_ p: String, in array: [String]) -> Bool {
            array.contains { p.lowercased().hasPrefix($0.lowercased()) }
        }
        for path in paths {
            let p = UNPath.expand(path)
            let kind: Kind
            if isPath(p, in: UNSearchPath.supportPaths) { kind = .support }
            else if isPath(p, in: UNSearchPath.cachesPaths) { kind = .caches }
            else if isPath(p, in: UNSearchPath.preferencesPaths) { kind = .prefs }
            else if isPath(p, in: UNSearchPath.statePaths) { kind = .state }
            else if isPath(p, in: UNSearchPath.crashReportPaths) { kind = .crash }
            else if isPath(p, in: UNSearchPath.logPaths) { kind = .log }
            else if isPath(p, in: UNSearchPath.sandboxsPaths) { kind = .sandbox }
            else { kind = .other }
            result[kind, default: []].append(p)
        }
        var launchctls = strings(zap?["launchctl"])
        launchctls += strings(uninstall?["launchctl"])
        for dir in UNSearchPath.daemonPaths {
            for file in launchctls {
                var p = UNPath.join(UNPath.expand(dir), file)
                if !p.hasSuffix(".plist") { p += ".plist" }
                result[.launchctl, default: []].append(p)
            }
        }
        for conf in [zap, uninstall].compactMap({ $0 }) {
            if let signal = conf["signal"] as? [String], signal.count == 2 { result[.signal, default: []].append(signal[1]) }
            if let quit = conf["quit"] as? String { result[.signal, default: []].append(quit) }
            if let kext = conf["kext"] as? String { result[.kext, default: []].append(kext) }
            if let login = conf["login_item"] as? String { result[.loginItem, default: []].append(login) }
        }
        return result
    }
}

// MARK: - Pkg uninstall (PkgUninstallManager / PkgUninstallProvider / PkgFileNode)

final class UNPkgFileNode {
    var path = ""
    var isExist = false
    var isDir = false
    var subNodes: [UNPkgFileNode] = []
    /// nil = not computed yet.
    var subItemTotalListFlag: Bool?
}

final class UNPkgUninstallManager {
    nonisolated(unsafe) static let shared = UNPkgUninstallManager()
    private static let lock = NSLock()
    private nonisolated(unsafe) static var notSystemPkgList: [String]?

    /// Only a few known apps are handled with pkgutil receipts (NTFS for Mac, BeeCut, Cisco AnyConnect).
    func provider(forAppBundleId appBundleId: String?) -> UNPkgUninstallProvider? {
        switch appBundleId {
        case "com.paragon-software.ntfs.fsapp":
            return UNPkgUninstallProvider(pkgBundleId: "com.paragon-software.pkg.ntfs", keyWord: "ntfs")
        case "com.apowersoft.BeeCut-mac":
            return UNPkgUninstallProvider(pkgBundleId: "MacBeeCut.apowersoft.com", keyWord: "BeeCut")
        case "com.cisco.anyconnect.gui":
            return UNPkgUninstallProvider(pkgBundleId: "com.cisco.pkg.anyconnect.vpn", keyWord: "cisco")
        default:
            return nil
        }
    }

    static var pkgList: [String]? {
        lock.lock(); defer { lock.unlock() }
        return notSystemPkgList
    }

    /// `pkgutil --pkgs`, once per full scan.
    static func searchAllPkgList() {
        guard let result = KXShellExcuteHelper.excuteCmd("pkgutil --pkgs") else { return }
        var notSystem: [String] = []
        var success = false
        for item in result.components(separatedBy: "\n") {
            if item.contains("com.apple") { success = true } else { notSystem.append(item) }
        }
        if success {
            lock.lock(); notSystemPkgList = notSystem; lock.unlock()
        }
    }

    static func clearAfterFinish() {
        lock.lock(); notSystemPkgList = nil; lock.unlock()
    }
}

final class UNPkgUninstallProvider {
    private enum Category { case bundle, support, preferencePane, fileSystem, plist, kext, other }

    let pkgBundleId: String
    private let keyWord: String?
    private let rootNode: UNPkgFileNode
    private var prefixPath: String?
    private var canDeletePaths: [String] = []
    private var categories: [Category: [String]] = [:]
    private let fm = FileManager.default

    private static var protectPaths: [String] {
        ["/", "/Library", "/Library/Filesystems", "/Library/Extensions", "/System", "/Applications", "/bin", "/cores",
         "/sbin", "/usr", "/Library/PreferencePanes", "/Library/LaunchAgents", "/Library/LaunchDaemons",
         "~/Library/LaunchAgents".stringByExpandingTildeInPathIgnoreSandbox,
         "~/Library/".stringByExpandingTildeInPathIgnoreSandbox,
         "~/.Trash".stringByExpandingTildeInPathIgnoreSandbox,
         "~/Library/PreferencePanes".stringByExpandingTildeInPathIgnoreSandbox]
    }

    init(pkgBundleId: String, keyWord: String?) {
        self.pkgBundleId = pkgBundleId
        self.keyWord = keyWord
        let root = UNPkgFileNode()
        root.path = "/"
        root.isDir = true
        root.isExist = true
        rootNode = root
    }

    private var pkgExistAtThisPC: Bool { UNPkgUninstallManager.pkgList?.contains(pkgBundleId) ?? false }

    /// Port of get_pkg_path.sh: "<volume><location>/" with duplicate slashes collapsed.
    private func pkgPrefix() -> String? {
        if let prefixPath { return prefixPath }
        guard let info = KXShellExcuteHelper.executeLaunchPath("/usr/sbin/pkgutil", arguments: ["--pkg-info", pkgBundleId]) else { return nil }
        func field(_ key: String) -> String {
            for line in info.components(separatedBy: "\n") where line.contains(key) {
                let parts = line.components(separatedBy: " ")
                return parts.count > 1 ? parts[1] : ""
            }
            return ""
        }
        let raw = field("volume:") + field("location:") + "/"
        let path = raw.replacingOccurrences(of: "/+", with: "/", options: .regularExpression)
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue { prefixPath = path }
        return prefixPath
    }

    private func pkgListing(_ arguments: [String]) -> [String]? {
        guard let prefix = pkgPrefix() else { return nil }
        let out = KXShellExcuteHelper.executeLaunchPath("/usr/sbin/pkgutil", arguments: arguments + [pkgBundleId]) ?? ""
        return out.components(separatedBy: "\n").filter { !$0.isEmpty }.map { UNPath.join(prefix, $0) }
    }

    private func buildPkgFileNodes() {
        guard pkgExistAtThisPC else { return }
        guard let dirs = pkgListing(["--only-dirs", "--files"]), !dirs.isEmpty else { return }
        let sortedDirs = dirs.sorted { $0.caseInsensitiveCompare($1) == .orderedAscending }
        guard var files = pkgListing(["--files"]), !files.isEmpty else { return }
        let dirSet = Set(dirs)
        files.removeAll { dirSet.contains($0) }
        for dir in sortedDirs {
            var isDir: ObjCBool = false
            let exists = fm.fileExists(atPath: dir, isDirectory: &isDir)
            if isDir.boolValue {
                let node = UNPkgFileNode()
                node.path = dir
                node.isDir = true
                node.isExist = exists
                insert(node)
            }
        }
        for file in files {
            let exists = fm.fileExists(atPath: file)
            let values = try? URL(fileURLWithPath: file).resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values?.isRegularFile == true || values?.isSymbolicLink == true else { continue }
            let node = UNPkgFileNode()
            node.path = file
            node.isDir = false
            node.isExist = exists
            insert(node)
        }
    }

    private func insert(_ node: UNPkgFileNode) {
        findSuperNode(of: node, at: rootNode).subNodes.append(node)
    }

    private func findSuperNode(of node: UNPkgFileNode, at parent: UNPkgFileNode) -> UNPkgFileNode {
        let parentDir = UNPath.deletingLast(node.path)
        for sub in parent.subNodes where sub.isDir {
            if node.path.contains(sub.path) && parentDir.contains(sub.path) {
                return findSuperNode(of: node, at: sub)
            }
        }
        return parent
    }

    private func calculateListAll(_ superNode: UNPkgFileNode) {
        var listedCount = 0
        var existCount = 0
        for item in superNode.subNodes where item.isExist {
            existCount += 1
            if !item.isDir {
                item.subItemTotalListFlag = true
                listedCount += 1
                continue
            }
            if item.subItemTotalListFlag == nil {
                calculateListAll(item)
                if item.subItemTotalListFlag == true { listedCount += 1 }
            }
        }
        if listedCount < existCount { superNode.subItemTotalListFlag = false }
        guard let subFiles = try? fm.contentsOfDirectory(atPath: superNode.path) else {
            superNode.subItemTotalListFlag = false
            return
        }
        superNode.subItemTotalListFlag = subFiles.count == listedCount
    }

    private func canDeleteNodes(_ node: UNPkgFileNode) -> [String] {
        guard node.isExist else { return [] }
        if !Self.protectPaths.contains(node.path), node.subItemTotalListFlag == true { return [node.path] }
        return node.subNodes.flatMap { canDeleteNodes($0) }
    }

    private func takePaths(like pattern: String) -> [String] {
        let predicate = NSPredicate(format: "SELF LIKE[c] %@", pattern)
        let matched = canDeletePaths.filter { predicate.evaluate(with: $0) }
        canDeletePaths.removeAll { matched.contains($0) }
        return matched
    }

    private func keyed(_ base: String, _ fallback: String) -> String {
        if let keyWord { return base.replacingOccurrences(of: "%@", with: keyWord) }
        return fallback
    }

    func searchAllItems() {
        buildPkgFileNodes()
        calculateListAll(rootNode)
        canDeletePaths = canDeleteNodes(rootNode)
        var dict: [Category: [String]] = [:]
        dict[.bundle] = takePaths(like: keyed("/Applications/*%@*.app", "/Applications/*.app"))
        dict[.support] = takePaths(like: keyed("/Library/Application Support/*%@*", "/Library/Application Support/*"))
            + takePaths(like: keyed("~/Library/Application Support/*%@*", "~/Library/Application Support/*").stringByExpandingTildeInPathIgnoreSandbox)
        dict[.preferencePane] = takePaths(like: keyed("/Library/PreferencePanes/*%@*", "/Library/PreferencePanes/*"))
            + takePaths(like: keyed("~/Library/PreferencePanes/*%@*", "~/Library/PreferencePanes/*").stringByExpandingTildeInPathIgnoreSandbox)
        dict[.kext] = takePaths(like: keyed("/Library/Extensions/*%@*", "/Library/Extensions/*.kext"))
        dict[.fileSystem] = takePaths(like: keyed("/Library/Filesystems/*%@*", "/Library/Filesystems/*"))
        var plists: [String] = []
        for dir in ["/Library/LaunchAgents", "/Library/LaunchDaemons", "/System/Library/LaunchAgents",
                    "/System/Library/LaunchDaemons", "~/Library/LaunchAgents".stringByExpandingTildeInPathIgnoreSandbox] {
            plists += takePaths(like: dir + "*.plist")
        }
        dict[.plist] = plists
        dict[.other] = canDeletePaths
        categories = dict
    }

    func searchBundles() -> [String] { categories[.bundle] ?? [] }
    func scanKext() -> [String] { categories[.kext] ?? [] }
    func searchFileSystem() -> [String] { categories[.fileSystem] ?? [] }
    func searchPreferencePane() -> [String] { categories[.preferencePane] ?? [] }
    func scanSupports() -> [String] { categories[.support] ?? [] }
    func scanLaunchDaemons() -> [String] { categories[.plist] ?? [] }
    func scanOthers() -> [String] { categories[.other] ?? [] }
}

// MARK: - uninstall.xml rules (KXUninstallXMLParseManager / KXUninstallItem)

final class UNUninstallRule {
    var bundleId: String?
    var applicationSupportName: String?
    var containerName: String?
    var cacheName: String?
    var preferenceName: String?
    var logName: String?
    var otherName: String?
    var crashReporterName: String?
    var launchServiceName: String?
}

final class UNUninstallXMLParseManager: NSObject, XMLParserDelegate {
    nonisolated(unsafe) static let shared = UNUninstallXMLParseManager()
    private let lock = NSLock()
    private var items: [UNUninstallRule] = []
    private var current: UNUninstallRule?
    private(set) var version: String?

    var uninstallItems: [UNUninstallRule] {
        lock.lock(); defer { lock.unlock() }
        return items
    }

    /// Loads UNUninstallRules.xml (a copy of the original uninstall.xml) from the app bundle.
    func startParseXML() {
        var parsed: [UNUninstallRule] = []
        if let url = Bundle.main.url(forResource: "UNUninstallRules", withExtension: "xml"), let parser = XMLParser(contentsOf: url) {
            items = []
            parser.delegate = self
            parser.parse()
            parsed = items
        }
        lock.lock(); items = parsed; lock.unlock()
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        switch elementName {
        case "uninstall": version = attributeDict["version"]
        case "bundle":
            current = UNUninstallRule()
            current?.bundleId = attributeDict["bundleId"]
        case "application_support": current?.applicationSupportName = attributeDict["name"]
        case "other": current?.otherName = attributeDict["name"]
        case "crashReporter": current?.crashReporterName = attributeDict["name"]
        case "launchService": current?.launchServiceName = attributeDict["name"]
        default: break
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        if elementName == "bundle", let current { items.append(current) }
    }
}

// MARK: - Android Studio recentProjects.xml (KXASRecentProjectsXMLParse)

final class UNASRecentProjectsXMLParser: NSObject, XMLParserDelegate {
    private var paths: [String] = []
    private var inRecentPaths = false
    private var hasError = false

    func parseXML(atPath path: String) -> [String]? {
        guard FileManager.default.fileExists(atPath: path),
              let data = FileManager.default.contents(atPath: path), !data.isEmpty else { return nil }
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.parse()
        return paths
    }

    func parserDidStartDocument(_ parser: XMLParser) { paths.removeAll() }
    func parser(_ parser: XMLParser, parseErrorOccurred parseError: Error) { hasError = true }
    func parser(_ parser: XMLParser, validationErrorOccurred validationError: Error) { hasError = true }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        if hasError { return }
        if elementName == "option", attributeDict["name"] == "recentPaths" {
            inRecentPaths = true
            return
        }
        if inRecentPaths, elementName == "option", let value = attributeDict["value"], let real = existFile(value) {
            paths.append(real)
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        if inRecentPaths, elementName == "list" { inRecentPaths = false }
    }

    private func isInsideHome(_ path: String, _ home: String) -> Bool {
        let resolvedHome = UNPath.resolved(home)
        let resolved = UNPath.resolved(path)
        guard !resolved.isEmpty, !resolvedHome.isEmpty else { return false }
        return resolved.hasPrefix(resolvedHome.hasSuffix("/") ? resolvedHome : resolvedHome + "/")
    }

    /// Only existing project folders inside the user's home are returned.
    private func existFile(_ value: String) -> String? {
        guard !value.isEmpty else { return nil }
        let home = UNPath.expand("~")
        let real = value.replacingOccurrences(of: "$USER_HOME$", with: home)
        guard isInsideHome(real, home) else { return nil }
        let resolved = UNPath.resolved(real)
        if FileManager.default.fileExists(atPath: resolved), isInsideHome(resolved, home) { return resolved }
        return nil
    }
}

// MARK: - KXTrashCodeSign

enum UNTrashCodeSign {
    /// Team ID only, no validity check (DEBUG is not exempt either).
    static func teamIDOfCode(atPath path: String) -> String? {
        guard !path.isEmpty else { return nil }
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, [], &staticCode) == errSecSuccess,
              let staticCode else { return nil }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let dict = info as? [String: Any],
              let team = dict[kSecCodeInfoTeamIdentifier as String] as? String, !team.isEmpty else { return nil }
        return team
    }
}

// MARK: - KXTrashAppIdentity / KXTrashInstalledMatch

final class UNTrashAppIdentity {
    var bundleID: String?
    var appName: String?
    var executableName: String?
    var showName: String?

    init(bundleID: String?, appName: String?, executableName: String?, showName: String?) {
        self.bundleID = bundleID
        self.appName = appName
        self.executableName = executableName
        self.showName = showName
    }
}

enum UNTrashInstalledMatch {
    static func normalized(_ s: String?) -> String {
        guard let s, !s.isEmpty else { return "" }
        return s.replacingOccurrences(of: " ", with: "").lowercased()
    }

    static func regexEscape(_ s: String?) -> String {
        guard var result = s, !result.isEmpty else { return s ?? "" }
        for ch in ["\\", "/", "|", "{", "}", "(", ")", "[", "]", "*", ".", "?", "+", "^", "$"] {
            result = result.replacingOccurrences(of: ch, with: "\\" + ch)
        }
        return result
    }

    static func companySegment(_ bundleID: String?) -> String? {
        guard let bundleID, !bundleID.isEmpty else { return nil }
        if bundleID == "com.jetbrains.apps.activator" { return "jetbrains" }
        let parts = bundleID.components(separatedBy: ".")
        guard parts.count == 3 else { return nil }
        let company = normalized(parts[1])
        return company.isEmpty ? nil : company
    }

    static func bundleIDPredicate(_ bundleID: String?) -> NSPredicate? {
        let match = normalized(bundleID)
        guard !match.isEmpty else { return nil }
        return NSPredicate(format: "SELF MATCHES %@", "\\b(\\w+\\.)?(\(regexEscape(match)))(\\..*){0,}\\b")
    }

    private static func name(_ claimed: UNTrashAppIdentity, matches installed: UNTrashAppIdentity) -> Bool {
        let a = [claimed.appName, claimed.executableName, claimed.showName].map(normalized).filter { !$0.isEmpty }
        let b = [installed.appName, installed.executableName, installed.showName].map(normalized).filter { !$0.isEmpty }
        return a.contains { b.contains($0) }
    }

    /// YES when the claimed identity hits any installed app by name, bundle ID pattern or company.
    static func claimed(_ claimed: UNTrashAppIdentity, matchesInstalled installed: [UNTrashAppIdentity]) -> Bool {
        guard !installed.isEmpty else { return false }
        let pred = bundleIDPredicate(claimed.bundleID)
        let company = companySegment(claimed.bundleID)
        for item in installed {
            if let pred {
                let id = normalized(item.bundleID)
                if !id.isEmpty, pred.evaluate(with: id) { return true }
            }
            if name(claimed, matches: item) { return true }
            if let company, let other = companySegment(item.bundleID), company == other { return true }
        }
        return false
    }
}

// MARK: - KXCoreFunction LoginItemManager (LSSharedFileList session login items)

/// `@unchecked Sendable`: read-only login item description passed between queues; not compiler-checked.
final class UNLoginItem: @unchecked Sendable {
    var displayName = ""
    /// Real app path of the login item.
    var bundlePath = ""
    /// Host app path when the login item lives inside another bundle.
    var hostBundlePath: String?
}

enum UNLoginItemManager {
    private static func sessionList() -> LSSharedFileList? {
        LSSharedFileListCreate(nil, kLSSharedFileListSessionLoginItems.takeUnretainedValue(), nil)?.takeRetainedValue()
    }

    private static func snapshot(_ list: LSSharedFileList) -> [LSSharedFileListItem] {
        var seed: UInt32 = 0
        return LSSharedFileListCopySnapshot(list, &seed)?.takeRetainedValue() as? [LSSharedFileListItem] ?? []
    }

    static func loginItem(at bundlePath: String) -> UNLoginItem? {
        guard !bundlePath.isEmpty else { return nil }
        return loginItem(at: bundlePath, in: getAllValidLoginItems())
    }

    static func loginItem(at bundlePath: String, in items: [UNLoginItem]?) -> UNLoginItem? {
        for item in items ?? [] {
            let url = item.bundlePath
            guard url.count >= 2 else { continue }
            if bundlePath == url || url.contains(bundlePath) {
                item.hostBundlePath = bundlePath
                return item
            }
        }
        return nil
    }

    /// Resolved without user interaction (remote folders would otherwise prompt).
    static func getAllValidLoginItems() -> [UNLoginItem]? {
        guard let list = sessionList() else { return nil }
        var result: [UNLoginItem] = []
        for item in snapshot(list) {
            let name = LSSharedFileListItemCopyDisplayName(item).takeRetainedValue() as String
            var error: Unmanaged<CFError>?
            guard let url = LSSharedFileListItemCopyResolvedURL(item, UInt32(kLSSharedFileListNoUserInteraction), &error)?.takeRetainedValue(),
                  error == nil else {
                error?.release()
                continue
            }
            let loginItem = UNLoginItem()
            loginItem.displayName = name
            loginItem.bundlePath = (url as URL).path
            result.append(loginItem)
        }
        return result
    }

    @discardableResult
    static func removeLoginItems(byName name: String) -> Bool {
        guard let list = sessionList() else { return false }
        for item in snapshot(list) where (LSSharedFileListItemCopyDisplayName(item).takeRetainedValue() as String) == name {
            LSSharedFileListItemRemove(list, item)
        }
        return true
    }
}

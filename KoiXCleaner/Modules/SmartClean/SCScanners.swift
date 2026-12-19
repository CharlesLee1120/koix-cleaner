// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

// Ports of libcleaner/KXSpecialClean (KXDirectoryScan, KXSoftScan, KXXcodeScan, KXMailScan,
// KXMailUtil, the language part of KXAppUnlessFile, KXCacheEnumerator), Util/InstallAppHelper,
// Util/KXAppSandboxHelper and libcleaner/KXScanCategory.

/// Port of KXBaseScan.
class SCBaseScan {
    weak var delegate: SCScanDelegate?

    func scanActionCompleted(_ actionItem: SCActionItem) {
        delegate?.scanActionCompleted(actionItem)
    }

    func makeFilterParse() -> SCFilterParse {
        let parse = SCFilterParse(filterDict: delegate?.xmlFilterDict() ?? [:])
        parse.delegate = delegate
        return parse
    }

    /// Result for `path`, titled after the app when the file name is a bundle identifier.
    func makeResultItem(_ path: String, cleanType: SCCleanType) -> SCResultItem {
        let fileName = (path as NSString).lastPathComponent
        let item: SCResultItem
        if let appPath = NSWorkspace.shared.urlForApplication(withBundleIdentifier: fileName)?.path {
            item = SCResultItem(path: appPath)
            item.path = path
        } else {
            item = SCResultItem(path: path)
        }
        item.cleanType = cleanType
        return item
    }

    @discardableResult
    func progress(_ value: Float, _ path: String?, _ item: SCResultItem?, _ action: SCActionItem) -> Bool {
        delegate?.scanProgressInfo(value, scanPath: path, resultItem: item, actionItem: action) ?? false
    }
}

// MARK: - KXDirectoryScan

final class SCDirectoryScan: SCBaseScan {
    func scanActionWithItem(_ actionItem: SCActionItem) {
        scan(actionItem)
        scanActionCompleted(actionItem)
    }

    /// Shared by KXDirectoryScan and KXSoftScan -scanLeftAppLog:.
    func scan(_ actionItem: SCActionItem) {
        let filterParse = makeFilterParse()
        let pathArray = filterParse.enumeratorAtFilePath(actionItem)
        for (i, result) in pathArray.enumerated() {
            if !filterParse.filterPathWithFilters(result) { continue }
            var resultPaths: [String] = []
            if actionItem.cleanType == .truncate {
                if let subPaths = SCCleanUtils.processDirTruncatePath(result) {
                    resultPaths.append(contentsOf: subPaths)
                } else {
                    resultPaths.append(result)
                }
            } else {
                resultPaths.append(result)
            }
            if resultPaths.isEmpty { continue }
            let resultItem = makeResultItem(result, cleanType: actionItem.cleanType)
            resultItem.addResultWithPathArray(resultPaths)
            if progress(Float(i + 1) / Float(pathArray.count), result, resultItem, actionItem) { break }
        }
    }
}

// MARK: - KXSoftScan

final class SCSoftScan: SCBaseScan {
    func scanSketchFileCache(_ actionItem: SCActionItem) {
        let pathItems = actionItem.pathItemArray
        for (i, pathItem) in pathItems.enumerated() {
            let result = pathItem.value ?? ""
            var resultItem: SCResultItem? = makeResultItem(result, cleanType: actionItem.cleanType)
            resultItem?.addResultWithPathByDeamonCalculateSize(result)
            if resultItem?.resultFileSize() == 0 { resultItem = nil }
            if progress(Float(i + 1) / Float(pathItems.count), result, resultItem, actionItem) { break }
        }
        scanActionCompleted(actionItem)
    }

    /// Caches of auto-adapted apps.
    func scanAdaptSoftCache(_ actionItem: SCActionItem) {
        scanPaths(SCCacheEnumerator.shared.getCacheWithActionItem(actionItem), actionItem, skipLeftovers: false)
        scanActionCompleted(actionItem)
    }

    func scanLeftAppCache(_ actionItem: SCActionItem) {
        scanPaths(SCCacheEnumerator.shared.getLeftAppCache(), actionItem, skipLeftovers: true)
        scanActionCompleted(actionItem)
    }

    func scanLeftAppLog(_ actionItem: SCActionItem, directoryScan: SCDirectoryScan) {
        directoryScan.scan(actionItem)
        scanActionCompleted(actionItem)
    }

    private func scanPaths(_ pathArray: [String], _ actionItem: SCActionItem, skipLeftovers: Bool) {
        for (i, result) in pathArray.enumerated() {
            var resultItem: SCResultItem? = makeResultItem(result, cleanType: .none)
            if skipLeftovers, let item = resultItem {
                if item.title?.contains("IntelliJIdea") == true || item.title?.contains("音乐") == true { continue }
                if item.path?.contains("com.apple.amp.itmstransporter") == true { continue }
            }
            resultItem?.cleanType = actionItem.cleanType
            resultItem?.addResultWithPath(result)
            if resultItem?.resultFileSize() == 0 { resultItem = nil }
            if progress(Float(i + 1) / Float(pathArray.count), result, resultItem, actionItem) { break }
        }
    }
}

// MARK: - KXXcodeScan

final class SCXcodeScan: SCBaseScan {
    func scanDerivedDataApp(_ actionItem: SCActionItem) {
        scan(actionItem, query: "kMDItemContentType=='com.apple.application-bundle'", marker: "/Library/Developer/Xcode/DerivedData/")
        scanActionCompleted(actionItem)
    }

    func scanArchives(_ actionItem: SCActionItem) {
        scan(actionItem, query: "kMDItemContentType=='com.apple.xcode.archive'", marker: "/Library/Developer/Xcode/Archives/")
        scanActionCompleted(actionItem)
    }

    /// Uses Spotlight (`mdfind -onlyin ~/Library/`) to find the bundles quickly.
    private func scan(_ actionItem: SCActionItem, query: String, marker: String) {
        let library = ("~/Library/" as NSString).expandingTildeInPath
        guard let output = KXShellExcuteHelper.executeLaunchPath("/usr/bin/mdfind", arguments: ["-onlyin", library, query]),
              !output.isEmpty else { return }
        let paths = output.components(separatedBy: "\n")
        for (i, result) in paths.enumerated() {
            if !result.contains(marker) { continue }
            var resultItem: SCResultItem? = makeResultItem(result, cleanType: actionItem.cleanType)
            resultItem?.addResultWithPath(result)
            if resultItem?.resultFileSize() == 0 { resultItem = nil }
            if progress(Float(i + 1) / Float(paths.count), result, resultItem, actionItem) { break }
        }
    }
}

// MARK: - KXMailScan / KXMailUtil

final class SCMailScan: SCBaseScan {
    /// Mail attachments are not selected by default; the user has to select them.
    func scanMailAttachments(_ actionItem: SCActionItem) {
        if let pathItem = actionItem.pathItemArray.first {
            let standardPath = ((pathItem.value ?? "") as NSString).standardizingPath
            let cleanType = actionItem.cleanType
            SCMailUtil.getMailAttachMentPathArray(standardPath) { [weak self] process, path, paths in
                guard let self else { return true }
                if paths.isEmpty {
                    return self.progress(Float(process), path, nil, actionItem)
                }
                for tempPath in paths {
                    let resultItem: SCResultItem
                    let fileName = (tempPath as NSString).lastPathComponent
                    if let appPath = NSWorkspace.shared.urlForApplication(withBundleIdentifier: fileName)?.path {
                        resultItem = SCResultItem(path: appPath)
                        resultItem.path = path
                    } else {
                        resultItem = SCResultItem(path: tempPath)
                    }
                    resultItem.cleanType = cleanType
                    resultItem.addResultWithPath(tempPath)
                    if self.progress(Float(process), tempPath, resultItem, actionItem) { return true }
                }
                return false
            }
        }
        scanActionCompleted(actionItem)
    }
}

enum SCMailUtil {
    /// mailPath is "~/Library/Mail"; reports the attachments of every mailbox. The callback's
    /// return value is ignored like the original (which only left the inner loop).
    @discardableResult
    static func getMailAttachMentPathArray(_ mailPath: String, report: (Double, String, [String]) -> Bool) -> [String]? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: mailPath) else { return nil }
        let plistPath = (mailPath as NSString).appendingPathComponent("/PersistenceInfo.plist")
        guard fm.fileExists(atPath: plistPath),
              let dict = NSDictionary(contentsOfFile: plistPath),
              let lastVersionName = dict["LastUsedVersionDirectoryName"] as? String else { return nil }
        let versionPath = (mailPath as NSString).appendingPathComponent(lastVersionName)
        guard fm.fileExists(atPath: versionPath), let boxes = mailBoxPaths(versionPath) else { return nil }
        var attachments: [String] = []
        var index = 0.0
        for mboxPath in boxes {
            let itemURL = URL(fileURLWithPath: mboxPath)
            var subResults: [String] = []
            if let enumerator = fm.enumerator(at: itemURL, includingPropertiesForKeys: [.nameKey, .isDirectoryKey], options: [],
                                              errorHandler: nil) {
                for case let url as URL in enumerator {
                    let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isHiddenKey])
                    if values?.isDirectory == true { continue }
                    if values?.isHidden == true { continue }
                    if url.pathComponents.contains("Attachments") {
                        subResults.append(url.path)
                        attachments.append(url.path)
                    }
                }
            }
            index += 1
            _ = report(index / Double(boxes.count), itemURL.path, subResults)
        }
        return attachments
    }

    private static func mailBoxPaths(_ versionPath: String) -> [String]? {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: versionPath) else { return nil }
        var result: [String] = []
        for name in names where name != "MailData" {
            let full = (versionPath as NSString).appendingPathComponent(name)
            guard let boxes = try? fm.contentsOfDirectory(atPath: full) else { continue }
            for box in boxes {
                let url = URL(fileURLWithPath: (full as NSString).appendingPathComponent(box))
                if url.pathExtension.caseInsensitiveCompare("mbox") == .orderedSame { result.append(url.path) }
            }
        }
        return result
    }
}

// MARK: - KXAppUnlessFile (unused languages)

final class SCAppUnlessFile: SCBaseScan {
    private let normIdentifier: String? = {
        guard let first = (UserDefaults.standard.array(forKey: "AppleLanguages") as? [String])?.first else { return nil }
        var norm = NSLocale.canonicalLocaleIdentifier(from: first)
        if let range = norm.range(of: "-") { norm = String(norm[..<range.lowerBound]) }
        return norm
    }()

    func scanAppUnlessLanguage(_ actionItem: SCActionItem) {
        scanLanguages(actionItem)
        scanActionCompleted(actionItem)
    }

    private func scanLanguages(_ actionItem: SCActionItem) {
        let languageFilter = makeFilterParse()
        let pathArray = languageFilter.enumeratorAtFilePath(actionItem)
        let fm = FileManager.default
        var languagesResult: [String: SCResultItem] = [:]
        let keepLanguages = SCDataCenter.object(forKey: "KXCleanerKeepLanguages") as? [String] ?? []
        let defaultKeepLanguages = SCDataCenter.object(forKey: "KXCleanerDefaultKeepLanguages") as? [String] ?? []
        let count = Float(pathArray.count)
        for (i, appPath) in pathArray.enumerated() {
            guard Bundle(path: appPath) != nil else { continue }
            // Apps with plug-ins are skipped (removing their languages broke Safari extensions).
            if fm.fileExists(atPath: (appPath as NSString).appendingPathComponent("Contents/PlugIns")) { continue }
            let options: FileManager.DirectoryEnumerationOptions = actionItem.cleanhiddenfile ? [.skipsHiddenFiles] : []
            var lprojFileDict: [String: [String]] = [:]
            var parentOrder: [String] = []
            if let enumerator = fm.enumerator(at: URL(fileURLWithPath: appPath),
                                              includingPropertiesForKeys: [.isAliasFileKey, .isExecutableKey, .isDirectoryKey, .nameKey],
                                              options: options, errorHandler: nil) {
                for case let url as URL in enumerator {
                    if SCCleanUtils.checkURLFileType(url, typeKey: .isAliasFileKey) { continue }
                    if SCCleanUtils.checkURLFileType(url, typeKey: .isDirectoryKey), url.lastPathComponent == "Resources" {
                        enumerator.skipDescendants()
                        let children = (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil,
                                                                    options: [.skipsSubdirectoryDescendants])) ?? []
                        for child in children where child.pathExtension == "lproj" {
                            let parent = url.path
                            if lprojFileDict[parent] == nil { parentOrder.append(parent) }
                            lprojFileDict[parent, default: []].append(child.path)
                            if progress(Float(i) / count, appPath, nil, actionItem) { return }
                        }
                    }
                    if progress(Float(i) / count, appPath, nil, actionItem) { return }
                }
            }
            if progress(Float(i) / count, appPath, nil, actionItem) { return }

            var appCacheDict: [String: SCResultItem] = [:]
            for key in parentOrder {
                guard let contentLanguages = lprojFileDict[key], contentLanguages.count > 1 else { continue }
                var j = 0
                for resourcesSubPath in contentLanguages {
                    let name = ((resourcesSubPath as NSString).lastPathComponent as NSString).deletingPathExtension
                    var languageID = NSLocale.canonicalLanguageIdentifier(from: name)
                    if languageID.isEmpty { continue }
                    if let range = languageID.range(of: "-") { languageID = String(languageID[..<range.lowerBound]) }
                    if normIdentifier == languageID || keepLanguages.contains(languageID) || defaultKeepLanguages.contains(languageID) {
                        continue
                    }
                    if !languageFilter.filterPathWithFilters(languageID) { continue }
                    guard let languageName = (NSLocale.system as NSLocale).displayName(forKey: .identifier, value: languageID),
                          !languageName.isEmpty else { continue }
                    let languageItem: SCResultItem
                    if let existing = languagesResult[languageName] {
                        languageItem = existing
                    } else {
                        languageItem = SCResultItem(languageKey: languageName)
                        languagesResult[languageName] = languageItem
                        languageItem.cleanType = actionItem.cleanType
                        languageItem.iconImage = NSImage(named: languageID) ?? NSImage(named: "languages")
                    }
                    let cacheKey = "\(appPath)_\(languageID)"
                    let resultItem: SCResultItem
                    if let cached = appCacheDict[cacheKey] {
                        resultItem = cached
                    } else {
                        resultItem = SCResultItem(path: appPath)
                        resultItem.languageKey = languageID
                        resultItem.cleanType = actionItem.cleanType
                    }
                    resultItem.addResultWithPath(resourcesSubPath)
                    resultItem.showHierarchyType = 4
                    languageItem.addSubResultItem(resultItem)
                    appCacheDict[cacheKey] = resultItem
                    j += 1
                    let value = (Float(i) + Float(j) / Float(contentLanguages.count)) / count
                    if progress(value, appPath, languageItem, actionItem) { return }
                }
            }
        }
    }
}

// MARK: - InstallAppHelper

enum SCInstallAppHelper {
    private static let whiteAppList = ["io.realm.realmbrowser", "com.zennaware.cornerstone3.mas", "com.sqlabs.sqlitemanager4"]

    /// bundle identifier → path of the apps in /Applications (one folder deep) and the input methods.
    static func getInstallBundleIds() -> [String: String] {
        var result: [String: String] = [:]
        let fm = FileManager.default
        guard let appsURL = fm.urls(for: .applicationDirectory, in: .localDomainMask).first,
              let installed = try? fm.contentsOfDirectory(at: appsURL, includingPropertiesForKeys: nil,
                                                          options: [.skipsSubdirectoryDescendants, .skipsPackageDescendants]),
              !installed.isEmpty else { return result }
        var apps: [URL] = []
        for url in installed where Bundle(url: url)?.bundleIdentifier == nil {
            var isDir: ObjCBool = false
            fm.fileExists(atPath: url.path, isDirectory: &isDir)
            guard isDir.boolValue,
                  let enumerator = fm.enumerator(at: URL(fileURLWithPath: url.path), includingPropertiesForKeys: [.isAliasFileKey],
                                                 options: [.skipsPackageDescendants], errorHandler: nil) else { continue }
            for case let child as URL in enumerator {
                if enumerator.level == 1 { enumerator.skipDescendants() }
                if child.pathExtension.lowercased() == "app" { apps.append(child) }
            }
        }
        apps.append(contentsOf: installed)
        for url in apps {
            let identifier = Bundle(url: url)?.bundleIdentifier ?? url.lastPathComponent
            if url.pathExtension.lowercased() != "app" { continue }
            if identifier == "org.koix.cleaner" || identifier == "org.koix.cleaner.lite" { continue }
            // Microsoft apps are skipped to protect user files (Edge and VS Code excepted).
            if !identifier.contains("com.microsoft.edgemac") && identifier.contains("com.microsoft") && identifier != "com.microsoft.VSCode" {
                continue
            }
            if whiteAppList.contains(identifier) { continue }
            result[identifier] = url.path
        }
        guard let inputURL = fm.urls(for: .inputMethodsDirectory, in: .localDomainMask).first else { return result }
        let inputs = (try? fm.contentsOfDirectory(at: inputURL, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        for url in inputs {
            guard let identifier = Bundle(url: url)?.bundleIdentifier else { continue }
            result[identifier] = url.path
        }
        return result
    }
}

// MARK: - KXAppSandboxHelper

final class SCAppSandboxHelper {
    nonisolated(unsafe) static let shared = SCAppSandboxHelper()
    private let lock = NSLock()

    private lazy var filePath: String = {
        let fm = FileManager.default
        let bundleId = Bundle.main.bundleIdentifier ?? KXConstants.mainBundleID
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(bundleId, isDirectory: true)
        if !fm.fileExists(atPath: support.path) {
            try? fm.createDirectory(at: support, withIntermediateDirectories: false)
        }
        return support.appendingPathComponent("dict2").path
    }()

    private func sandboxDict() -> [String: Bool] {
        (NSDictionary(contentsOfFile: filePath) as? [String: Bool]) ?? [:]
    }

    private func rewrite(_ dict: [String: Bool]) {
        try? FileManager.default.removeItem(atPath: filePath)
        (dict as NSDictionary).write(toFile: filePath, atomically: true)
    }

    func getAppSandboxInfo(bundleId: String?, appPath: String?) -> SCSandboxType {
        guard let bundleId else { return .not }
        lock.lock()
        defer { lock.unlock() }
        var dict = sandboxDict()
        let home = String.getUserHomePath()
        let fm = FileManager.default
        if fm.fileExists(atPath: "\(home)/Library/Containers/\(bundleId)") {
            dict[bundleId] = true
            rewrite(dict)
            return .yes
        }
        if fm.fileExists(atPath: "\(home)/Library/Caches/\(bundleId)") {
            dict[bundleId] = false
            rewrite(dict)
            return .not
        }
        if let value = dict[bundleId] { return value ? .yes : .not }
        return .notDetermine
    }
}

// MARK: - KXCacheEnumerator

/// Lists ~/Library/Caches, the container caches and the temp dir once per scan, then hands
/// each adapted app its own entries (removing them from the lists).
final class SCCacheEnumerator {
    nonisolated(unsafe) static let shared = SCCacheEnumerator()
    private let lock = NSLock()
    let installBundleDic: [String: String]
    private var libCacheArr: [String] = []
    private var containerCacheArr: [String] = []
    private var tempCacheArr: [String] = []

    private init() {
        installBundleDic = SCInstallAppHelper.getInstallBundleIds()
    }

    private func cacheActionItem(path: String, scanFilters: String?, type: String) -> SCActionItem {
        let action = SCActionItem()
        action.type = .file
        let pathItem = SCActionPathItem()
        pathItem.value = path
        pathItem.scanFilters = scanFilters
        pathItem.type = type
        action.addActionPathItem(pathItem)
        return action
    }

    private static func dropUnlikelyEntries(_ paths: [String]) -> [String] {
        paths.filter { path in
            let component = (path as NSString).lastPathComponent
            return component.contains(".") && !component.contains("Extension")
        }
    }

    func initialData() {
        let filters = SCXMLParseManager.shared.filterItemDict()
        let lib = SCFilterParse(filterDict: filters).enumeratorAtFilePath(
            cacheActionItem(path: "~/Library/Caches", scanFilters: filters["73"]?.value, type: SCXMLKey.abs))
        let container = SCFilterParse(filterDict: filters).enumeratorAtFilePath(
            cacheActionItem(path: "~/Library/Containers/(.+)/Data/Library/Caches", scanFilters: filters["74"]?.value, type: SCXMLKey.abs))
        let temp = SCFilterParse(filterDict: filters).enumeratorAtFilePath(
            cacheActionItem(path: SCXMLKey.temp, scanFilters: filters["75"]?.value, type: SCXMLKey.special))
        lock.lock()
        libCacheArr = Self.dropUnlikelyEntries(lib)
        containerCacheArr = Self.dropUnlikelyEntries(container)
        tempCacheArr = Self.dropUnlikelyEntries(temp)
        lock.unlock()
    }

    func getCacheWithActionItem(_ actionItem: SCActionItem) -> [String] {
        var paths: [String] = []
        if let bundleID = actionItem.bundleID {
            actionItem.appSearchName = Bundle(identifier: bundleID)?.infoDictionary?[kCFBundleNameKey as String] as? String
        } else {
            actionItem.appSearchName = nil
        }
        lock.lock()
        defer { lock.unlock() }
        paths.append(contentsOf: libraryCache(bundleId: actionItem.bundleID, appName: actionItem.appSearchName))
        paths.append(contentsOf: libraryCache(bundleId: actionItem.appstoreBundleID, appName: actionItem.appSearchName))
        if let path = take(&containerCacheArr, bundleId: actionItem.appstoreBundleID) { paths.append(path) }
        if let path = take(&containerCacheArr, bundleId: actionItem.bundleID) { paths.append(path) }
        if let path = take(&tempCacheArr, bundleId: actionItem.bundleID) { paths.append(path) }
        return paths
    }

    func getLeftAppCache() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return libCacheArr + containerCacheArr
    }

    private static func lettersOnly(_ s: String) -> String {
        s.replacingOccurrences(of: "[^a-z]", with: "", options: .regularExpression)
    }

    private static func containsChinese(_ s: String) -> Bool {
        s.utf16.contains { $0 >= 0x4E00 && $0 <= 0x9FA5 }
    }

    /// Caller holds the lock.
    private func libraryCache(bundleId: String?, appName rawAppName: String?) -> [String] {
        if libCacheArr.isEmpty { return [] }
        var appName = rawAppName?.lowercased()
        if let name = appName, !Self.containsChinese(name) { appName = Self.lettersOnly(name) }
        var result: [String] = []
        for path in libCacheArr {
            let lastComponent = (path as NSString).lastPathComponent
            var lastExtension: String
            if lastComponent.contains(".") {
                var picked: String?
                if let appName {
                    for part in lastComponent.components(separatedBy: ".") where part.lowercased().contains(appName) {
                        picked = part.lowercased()
                    }
                }
                lastExtension = Self.lettersOnly(picked ?? (lastComponent as NSString).pathExtension.lowercased())
                if !lastExtension.isEmpty && lastExtension == appName {
                    result.append(path)
                    continue
                }
            } else {
                lastExtension = (lastComponent as NSString).pathExtension.lowercased()
                if !lastExtension.isEmpty && lastExtension == appName {
                    result.append(path)
                    continue
                }
            }
            var bundleExtension = ((bundleId ?? "") as NSString).pathExtension.lowercased()
            if !bundleExtension.contains("163music") { bundleExtension = Self.lettersOnly(bundleExtension) }
            if let bundleId, lastComponent == bundleId {
                result.append(path)
                continue
            }
            if let bundleId, lastComponent.hasPrefix(bundleId + ".") {
                result.append(path)
                continue
            }
            if bundleId != nil && !lastExtension.isEmpty && lastExtension == bundleExtension {
                // 5ZSL2CJU2T.com.dingtalk.mac vs com.yinxiang.Mac: the prefixes must be related too.
                let pathPrefix = (lastComponent as NSString).deletingPathExtension.lowercased()
                let bundlePrefix = ((bundleId ?? "") as NSString).deletingPathExtension.lowercased()
                if pathPrefix.contains(bundlePrefix) || bundlePrefix.contains(pathPrefix) {
                    result.append(path)
                    continue
                }
            }
        }
        if !result.isEmpty { libCacheArr.removeAll { result.contains($0) } }
        return result
    }

    private func take(_ array: inout [String], bundleId: String?) -> String? {
        guard let bundleId, let index = array.firstIndex(where: { ($0 as NSString).lastPathComponent == bundleId }) else { return nil }
        let path = array[index]
        array.removeAll { $0 == path }
        return path
    }
}

// MARK: - KXScanCategory

/// Called on background queues, so conformers must be `Sendable`.
protocol SCScanCategoryDelegate: AnyObject, Sendable {
    func startScanCategory(_ categoryID: String?)
    func scanProgressInfo(_ value: Float, scanPath path: String?, resultItem item: SCResultItem?, actionItem: SCActionItem?)
    func scanCategoryDidEnd(_ categoryID: String?)
}

/// `@unchecked Sendable`: progress and result state is only touched on `actionDelegateQueue`; `isStopScan` is a plain cancel flag (as in the original).
final class SCScanCategory: SCScanDelegate, @unchecked Sendable {
    weak var delegate: SCScanCategoryDelegate?
    var m_filerDict: [String: SCFilterItem] = [:]

    private let directoryScan = SCDirectoryScan()
    private let softScan = SCSoftScan()
    private let xcodeScan = SCXcodeScan()
    private let mailScan = SCMailScan()
    private let appUnlessFile = SCAppUnlessFile()

    private let stopLock = NSLock()
    private var _isStopScan = false
    var isStopScan: Bool {
        get { stopLock.lock(); defer { stopLock.unlock() }; return _isStopScan }
        set { stopLock.lock(); _isStopScan = newValue; stopLock.unlock() }
    }

    private var curScanSubCategoryItem: SCCategorySubItem?
    private var curScanCategoryItem: SCCategoryItem?
    private var scanFlags: Float = 0
    private var scanCount = 0
    private var curFinishedScanActionItemCount = 0

    private let mainScanActionQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 8
        queue.qualityOfService = .userInitiated
        return queue
    }()
    /// Serial queue for every result/progress mutation.
    private let actionDelegateQueue = DispatchQueue(label: "org.koix.cleaner.smartclean.action.scan.queue")

    init() {
        for scanner in [directoryScan, softScan, xcodeScan, mailScan, appUnlessFile] as [SCBaseScan] {
            scanner.delegate = self
        }
    }

    private func scanActionItem(_ actionItem: SCActionItem) {
        actionItem.progressValue = 0
        scanProgressInfo(0, scanPath: nil, resultItem: nil, actionItem: actionItem)
        switch actionItem.type {
        case .file, .dir: directoryScan.scanActionWithItem(actionItem)
        case .leftCache: softScan.scanLeftAppCache(actionItem)
        case .leftLog: softScan.scanLeftAppLog(actionItem, directoryScan: directoryScan)
        case .language: appUnlessFile.scanAppUnlessLanguage(actionItem)
        case .mail: mailScan.scanMailAttachments(actionItem)
        case .soft: softScan.scanSketchFileCache(actionItem)
        case .softAppCache: softScan.scanAdaptSoftCache(actionItem)
        case .derivedApp: xcodeScan.scanDerivedDataApp(actionItem)
        case .archives: xcodeScan.scanArchives(actionItem)
        default:
            // Binary slimming, install packages, developer junk, broken preferences, app
            // leftovers and WeChat types are not used by the built-in rules.
            NSLog("smart clean: action type %ld is not supported", actionItem.type.rawValue)
        }
        actionItem.progressValue = 1
    }

    private func scanCategoryWithItem(_ categoryItem: SCCategoryItem) {
        categoryItem.progressValue = 0
        let subItems = categoryItem.m_categorySubItemArray
        let totalCount = subItems.reduce(0) { $0 + $1.m_actionItemArray.count }
        actionDelegateQueue.sync {
            scanCount = 0
            scanFlags = totalCount != 0 ? 1.0 / Float(totalCount) : 0
            curScanCategoryItem = categoryItem
        }
        for subItem in subItems {
            if isStopScan { break }
            actionDelegateQueue.sync {
                curScanSubCategoryItem = subItem
                curFinishedScanActionItemCount = 0
            }
            let startDelegate = delegate
            actionDelegateQueue.async { startDelegate?.startScanCategory(subItem.subCategoryID) }
            var operations: [Operation] = []
            for actionItem in subItem.m_actionItemArray {
                if isStopScan { break }
                operations.append(BlockOperation { [weak self] in
                    autoreleasepool { self?.scanActionItem(actionItem) }
                })
            }
            mainScanActionQueue.addOperations(operations, waitUntilFinished: true)
            subItem.progressValue = 1
            let endDelegate = delegate
            actionDelegateQueue.async { endDelegate?.scanCategoryDidEnd(subItem.subCategoryID) }
        }
        categoryItem.progressValue = 1
    }

    func startScanAllCategoryArray(_ itemArray: [SCCategoryItem]) {
        UserDefaults.standard.set(false, forKey: "KXCLEAN_DOWNLOAD_SELECT_ALL_ALERT_SHOWED")
        isStopScan = false
        DispatchQueue.global().async { self.performAllCategoryScan(itemArray) }
    }

    private func performAllCategoryScan(_ itemArray: [SCCategoryItem]) {
        SCScanFileSizeCacheManager.manager.start()
        for item in itemArray {
            let startDelegate = delegate
            actionDelegateQueue.async { startDelegate?.startScanCategory(item.categoryID) }
            if item.categoryID == "2" { SCCacheEnumerator.shared.initialData() }
            scanCategoryWithItem(item)
            let endDelegate = delegate
            actionDelegateQueue.async { endDelegate?.scanCategoryDidEnd(item.categoryID) }
            if isStopScan { break }
        }
        SCScanFileSizeCacheManager.manager.end()
    }

    // MARK: SCScanDelegate

    func xmlFilterDict() -> [String: SCFilterItem] { m_filerDict }

    func needStopScan() -> Bool { isStopScan }

    @discardableResult
    func scanProgressInfo(_ value: Float, scanPath path: String?, resultItem item: SCResultItem?, actionItem: SCActionItem?) -> Bool {
        guard let actionItem else {
            NSLog("error: action item nil")
            return isStopScan
        }
        let delegateSnapshot = delegate
        actionDelegateQueue.async { [weak self] in
            guard let self else { return }
            let categorySnapshot = self.curScanCategoryItem
            let subCategorySnapshot = self.curScanSubCategoryItem
            let progressValue = (value + Float(self.scanCount)) * self.scanFlags
            var resultItem = item
            if let candidate = resultItem, candidate.resultPath().isEmpty && candidate.subResults.isEmpty {
                resultItem = nil
            }
            if let resultItem {
                resultItem.cautionID = actionItem.cautionID
                if categorySnapshot?.m_categorySubItemArray.isEmpty ?? false {
                    categorySnapshot?.addResultItem(resultItem)
                } else if let sub = subCategorySnapshot {
                    if !sub.showAction {
                        sub.addResultItem(resultItem)
                        if sub.subCategoryID == "204021" { sub.sortResultItem() }
                        if sub.subCategoryID == "1003" { sub.refreshResultSize() }
                    } else {
                        resultItem.showHierarchyType = 4
                        actionItem.addResultItem(resultItem)
                    }
                }
            }
            actionItem.progressValue = value
            if let sub = subCategorySnapshot {
                let actions = sub.m_actionItemArray.count
                sub.progressValue = actions > 0 ? (Float(self.curFinishedScanActionItemCount) + value) / Float(actions) : 0
            }
            categorySnapshot?.progressValue = progressValue
            delegateSnapshot?.scanProgressInfo(progressValue, scanPath: path, resultItem: resultItem, actionItem: actionItem)
        }
        return isStopScan
    }

    func scanActionCompleted(_ actionItem: SCActionItem?) {
        guard let actionItem else { return }
        actionDelegateQueue.async { [weak self] in
            guard let self else { return }
            self.scanCount += 1
            self.curFinishedScanActionItemCount += 1
            actionItem.addResultCompleted()
        }
    }

    func currentScanCategoryKey() -> String? {
        actionDelegateQueue.sync { curScanCategoryItem?.categoryID }
    }
}

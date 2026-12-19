// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of libcleaner/KXFilterParse: expands an action's path rules into candidate paths
/// and evaluates the "(a+(b|c))" filter expressions.
///
/// The original linked the shared filter objects of the parsed XML together while several
/// scan threads used them at the same time. Each instance here works on its own copies of
/// the filters, so the links and logic levels are exactly the ones its own expressions
/// produce (the original could see links and levels left behind by another thread).
final class SCFilterParse {
    private let filterDict: [String: SCFilterItem]
    private var filterItemArray: [SCFilterItem] = []
    private var actionItem: SCActionItem?

    init(filterDict: [String: SCFilterItem]) {
        var copies: [String: SCFilterItem] = [:]
        for (key, item) in filterDict { copies[key] = item.copyItem() }
        self.filterDict = copies
    }

    // MARK: Filters

    private func parseFilters(_ filters: String?, filter filterArray: inout [SCFilterItem], logicLevel level: Int32) {
        guard let filters, !filterDict.isEmpty else { return }
        let ns = filters as NSString
        let rangeEnd = ns.range(of: ")")
        guard rangeEnd.location != NSNotFound else { return }
        var searchFilter: String
        if rangeEnd.location != ns.length - 1 {
            let head = ns.substring(to: rangeEnd.location + 1) as NSString
            let rangeStart = head.range(of: "(", options: .backwards)
            guard rangeStart.location != NSNotFound else { return }
            searchFilter = ns.substring(with: NSRange(location: rangeStart.location + 1,
                                                      length: rangeEnd.location - rangeStart.location - 1))
        } else {
            guard ns.length >= 2 else { return }
            searchFilter = ns.substring(with: NSRange(location: 1, length: ns.length - 2))
        }
        let level = level + 1
        let andLogic = searchFilter.contains("+")
        let parts = searchFilter.components(separatedBy: andLogic ? "+" : "|")
        var filterItem: SCFilterItem?
        var lastItem: SCFilterItem?
        for str in parts {
            let tempItem = filterDict[str]
            if let lastItem {
                if andLogic { lastItem.andFilterItem = tempItem } else { lastItem.orFilterItem = tempItem }
            } else {
                filterItem = tempItem
            }
            if let tempItem, tempItem.logicLevel == 0 { tempItem.logicLevel = level }
            lastItem = tempItem
        }
        if let filterItem { filterArray.append(filterItem) }
        if rangeEnd.location != ns.length - 1 {
            let newFilters = filters.replacingOccurrences(of: "(\(searchFilter))", with: parts.last ?? "")
            parseFilters(newFilters, filter: &filterArray, logicLevel: level)
        }
    }

    private func filterPathWithFilters(_ path: String, filter filterArray: [SCFilterItem]) -> Bool {
        if filterArray.isEmpty { return true }
        if filterArray.count == 1, let item = filterArray.last, item.orFilterItem == nil, item.andFilterItem == nil {
            return item.checkFilterWithPath(path)
        }
        var result = true
        var curLogicLevel: Int32 = 1
        var levelResults: [Int32: Bool] = [:]
        for filterItem in filterArray {
            var tempItem = filterItem
            var resetResult = true
            while tempItem.andFilterItem != nil || tempItem.orFilterItem != nil {
                let andLogic = tempItem.andFilterItem != nil
                guard let relationItem = tempItem.andFilterItem ?? tempItem.orFilterItem else { break }
                var curResult = false
                if relationItem.logicLevel != tempItem.logicLevel {
                    if curLogicLevel != tempItem.logicLevel {
                        guard let stored = levelResults[tempItem.logicLevel] else { break }
                        if resetResult {
                            result = stored
                            resetResult = false
                        }
                        curResult = levelResults[relationItem.logicLevel] ?? false
                    } else {
                        curResult = tempItem.checkFilterWithPath(path)
                    }
                } else {
                    if resetResult {
                        result = tempItem.checkFilterWithPath(path)
                        resetResult = false
                    }
                    curResult = relationItem.checkFilterWithPath(path)
                }
                result = andLogic ? (result && curResult) : (result || curResult)
                tempItem = relationItem
            }
            curLogicLevel += 1
            levelResults[filterItem.logicLevel] = result
        }
        return result
    }

    /// Result filters of the action passed to `enumeratorAtFilePath`.
    func filterPathWithFilters(_ path: String) -> Bool {
        filterPathWithFilters(path, filter: filterItemArray)
    }

    private func baseFilterWithPath(_ path: String, withItem pathItem: SCActionPathItem) -> Bool {
        let cleanemptyfolder = actionItem?.cleanemptyfolder ?? false
        let cleanhiddenfile = actionItem?.cleanhiddenfile ?? false
        if SCCleanUtils.isKoiXCleanerFile(path) { return false }
        if !cleanhiddenfile && SCCleanUtils.isHiddenItemForPath(path) { return false }
        if let fileName = pathItem.filename, !SCCleanUtils.assertRegex(fileName, matchStr: (path as NSString).lastPathComponent) {
            return false
        }
        if !cleanemptyfolder && SCCleanUtils.isEmptyDirectory(path, filterHiddenItem: cleanhiddenfile) { return false }
        return true
    }

    // MARK: Paths

    private enum PathValue {
        case one(String)
        case many([String])
    }

    private func pathArrayWithRegex(_ path: String) -> PathValue {
        let ns = path as NSString
        let range1 = ns.range(of: "(")
        let range2 = ns.range(of: ")")
        guard range1.location != NSNotFound, range2.location != NSNotFound, range2.location > range1.location else {
            return .one(path)
        }
        var result: [String] = []
        let str = ns.substring(with: NSRange(location: range1.location + range1.length,
                                             length: range2.location - range1.location - range2.length))
        let path1 = ns.substring(to: range1.location)
        let path2 = ns.substring(from: range2.location + 1)
        if SCCleanUtils.pathHasUnsafeSymlinkComponent(path1) { return .many(result) }
        let contents = (try? FileManager.default.contentsOfDirectory(atPath: path1)) ?? []
        for temp in contents {
            if !SCCleanUtils.assertRegex(str, matchStr: temp) && temp != str { continue }
            let matched = (path1 as NSString).appendingPathComponent(temp)
            if SCCleanUtils.pathHasUnsafeSymlinkComponent(matched) { continue }
            let tempPath = (matched as NSString).appendingPathComponent(path2)
            if SCCleanUtils.pathExistsWithoutFollowing(tempPath) && !SCCleanUtils.pathHasUnsafeSymlinkComponent(tempPath) {
                switch pathArrayWithRegex(tempPath) {
                case .one(let p): result.append(p)
                case .many(let list): result.append(contentsOf: list)
                }
            }
        }
        return .many(result)
    }

    private func pathWithActionPathItem(_ pathItem: SCActionPathItem) -> PathValue? {
        guard pathItem.type == SCXMLKey.abs || pathItem.type == SCXMLKey.special else { return nil }
        let pathValue = pathItem.value ?? ""
        if pathItem.type == SCXMLKey.special {
            if pathValue == SCXMLKey.temp {
                let temp = (NSTemporaryDirectory() as NSString).deletingLastPathComponent
                return .one((temp as NSString).appendingPathComponent("C"))
            } else if pathValue == SCXMLKey.fireFoxProfiles {
                let profilesPath = ("~/Library/Application Support/FireFox/" as NSString).expandingTildeInPath
                let content = (try? String(contentsOfFile: (profilesPath as NSString).appendingPathComponent("profiles.ini"),
                                           encoding: .utf8)) ?? ""
                var paths: [String] = []
                for line in content.components(separatedBy: "\n") {
                    let range = (line as NSString).range(of: "Path=", options: .caseInsensitive)
                    if range.length != 0 {
                        let value = (line as NSString).substring(from: range.location + range.length)
                        let defaultPath = (profilesPath as NSString).appendingPathComponent(value)
                        if FileManager.default.fileExists(atPath: defaultPath) { paths.append(defaultPath) }
                    }
                }
                if paths.count == 1 { return .one(paths[0]) }
                return .many(paths)
            }
            return nil
        }
        return pathArrayWithRegex((pathValue as NSString).standardizingPath)
    }

    private func enumeratorAtFilePath(_ path: String, pathItem: SCActionPathItem) -> [String]? {
        if path.isEmpty || !SCCleanUtils.pathExistsWithoutFollowing(path) || SCCleanUtils.pathHasUnsafeSymlinkComponent(path) {
            return nil
        }
        let level = pathItem.level
        var result: [String] = []
        if level == 0 || actionItem?.type == .dir {
            result.append(path)
            return result
        }
        let scanApp = ((pathItem.filename ?? "") as NSString).pathExtension.lowercased() == "app"
        if scanApp, let cached = SCCleanUtils.cacheResultWithPath(path) { return cached }
        let options: FileManager.DirectoryEnumerationOptions = scanApp ? [.skipsPackageDescendants] : []
        let venueKey = SCCleanUtils.containmentKeyForPath(path)
        let stopCheck: () -> Bool = { [weak self] in self?.delegate?.needStopScan() ?? false }
        let finished = SCCleanUtils.contentPathAtPath(path, options: options, level: level, propertiesKey: [.isAliasFileKey]) { url in
            let childPath = url.path
            if level == -1 {
                var isDir: ObjCBool = false
                if FileManager.default.fileExists(atPath: childPath, isDirectory: &isDir), isDir.boolValue, !scanApp {
                    return stopCheck()
                }
            }
            if childPath.isEmpty || SCCleanUtils.pathHasUnsafeSymlinkComponent(childPath)
                || !SCCleanUtils.path(childPath, staysUnderVenueKey: venueKey) {
                return stopCheck()
            }
            if scanApp {
                if (try? url.resourceValues(forKeys: [.isPackageKey]))?.isPackage == true,
                   (childPath as NSString).pathExtension.lowercased() == "app" {
                    result.append(childPath)
                }
            } else {
                result.append(childPath)
            }
            return stopCheck()
        }
        if scanApp && finished { SCCleanUtils.setScanCacheResult([path: result]) }
        return result
    }

    weak var delegate: SCScanDelegate?

    /// Candidate paths of the action after the per-path scan filters; also sets
    /// `scanFileNum` and parses the action's result filters.
    func enumeratorAtFilePath(_ item: SCActionItem) -> [String] {
        actionItem = item
        parseFilters(item.atomItem?.resultFilters, filter: &filterItemArray, logicLevel: 0)
        var scanFileNum = 0
        var retPaths: [String] = []
        for pathItem in item.pathItemArray {
            var scanFilterItems: [SCFilterItem] = []
            parseFilters(pathItem.scanFilters, filter: &scanFilterItems, logicLevel: 0)
            var scanPaths: [String] = []
            var resultPath = pathWithActionPathItem(pathItem)
            if pathItem.value == SCXMLKey.temp, let value1 = pathItem.value1 {
                switch resultPath {
                case .one(let p): resultPath = .one((p as NSString).appendingPathComponent(value1))
                default: resultPath = nil
                }
            }
            let candidates: [String?]
            switch resultPath {
            case .one(let p): candidates = [p]
            case .many(let list): candidates = list
            case nil: candidates = [nil]
            }
            for candidate in candidates {
                if let candidate, let array = enumeratorAtFilePath(candidate, pathItem: pathItem) {
                    scanPaths.append(contentsOf: array)
                    scanFileNum += array.count
                } else {
                    scanFileNum += 1
                }
            }
            for scanPath in scanPaths where baseFilterWithPath(scanPath, withItem: pathItem)
                && filterPathWithFilters(scanPath, filter: scanFilterItems) {
                retPaths.append(scanPath)
            }
            for filterItem in scanFilterItems {
                filterItem.orFilterItem = nil
                filterItem.andFilterItem = nil
            }
        }
        item.scanFileNum = scanFileNum
        return retPaths
    }
}

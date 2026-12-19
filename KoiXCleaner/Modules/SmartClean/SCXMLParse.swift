// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

// Cleaner rule XML parsing and the item tree built from it.

// MARK: - KXXMLParse

protocol SCXMLParseDelegate: AnyObject {
    func xmlParseErro(_ error: Error)
    func xmlParseDidStart()
    func xmlParseDidEndFilter(_ item: SCFilterItem)
    func xmlParseDidEndCaution(_ item: SCCautionItem)
    func xmlParseDidEndCategory(_ item: SCCategoryItem)
    func xmlParseDidEnd()
}

/// Parses the built-in rule file (garbage1_zh.xml / garbage1_en.xml) into category items.
final class SCXMLParse: NSObject, XMLParserDelegate {
    weak var delegate: SCXMLParseDelegate?
    private(set) var version: String?

    private let curSysVersion: String?
    private var parseKeyArray: [String] = []
    /// Installed apps (bundle id → path); adapted rules remove theirs, the rest get auto rules.
    private var installBundleIdDic: [String: String]
    private var curFilterItem: SCFilterItem?
    private var curCautionItem: SCCautionItem?
    private var curCategoryItem: SCCategoryItem?
    private var curCategorySubItem: SCCategorySubItem?
    private var curActionItem: SCActionItem?
    private var notAddActionID: String?
    private var onlyVersion = false

    override init() {
        let dict = NSDictionary(contentsOfFile: "/System/Library/CoreServices/SystemVersion.plist")
        curSysVersion = dict?["ProductVersion"] as? String
        installBundleIdDic = SCInstallAppHelper.getInstallBundleIds()
        super.init()
    }

    /// The non-App Store rule file for the current app language.
    /// Traditional Chinese uses the Simplified rules with their titles and tips converted.
    static func builtInRuleData() -> Data? {
        let name = KXLanguage.isChinese ? "garbage1_zh" : "garbage1_en"
        guard let url = Bundle.main.url(forResource: name, withExtension: "xml"),
              let data = try? Data(contentsOf: url) else { return nil }
        guard KXLanguage.isTraditionalChinese, let text = String(data: data, encoding: .utf8) else { return data }
        return Data(KXHant.convert(text).utf8)
    }

    func parseXMLWithData(_ dataPath: String?) -> Bool {
        // Downloaded rule updates are not supported; the built-in file is always used.
        guard let data = Self.builtInRuleData() else { return false }
        onlyVersion = true
        let versionParser = XMLParser(data: data)
        versionParser.delegate = self
        versionParser.parse()
        NSLog("KoiX Cleaner use current version = %@", version ?? "")
        if version == nil { return false }

        onlyVersion = false
        parseKeyArray.removeAll()
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.parse()
        if let error = parser.parserError { NSLog("Clean Parser XML Error : %@", "\(error)") }
        return parser.parserError == nil
    }

    // MARK: Item creation

    private func createCautionItem(_ attributes: [String: String]) {
        guard let id = attributes[SCXMLKey.id], let column = attributes[SCXMLKey.column] else { return }
        let item = SCCautionItem()
        item.cautionID = id
        item.column = column
        if let value = attributes[SCXMLKey.value] { item.value = value }
        if let bundle = attributes[SCXMLKey.bundle] { item.bundleID = bundle }
        if let appName = attributes[SCXMLKey.appName] { item.appName = appName }
        curCautionItem = item
    }

    private func createFilterItem(_ attributes: [String: String]) {
        guard let id = attributes[SCXMLKey.id], let column = attributes[SCXMLKey.column] else { return }
        let item = SCFilterItem()
        item.filterID = id
        item.column = column
        if let relation = attributes[SCXMLKey.relation] { item.relation = relation }
        if let value = attributes[SCXMLKey.value] { item.value = value }
        if let action = attributes[SCXMLKey.action] { item.action = action }
        curFilterItem = item
    }

    private static func xmlBool(_ value: String?) -> Bool {
        (value as NSString?)?.boolValue ?? false
    }

    private func createCategorySubItem(_ attributes: [String: String]) {
        guard let id = attributes[SCXMLKey.id] else { return }
        let sub = SCCategorySubItem()
        curCategorySubItem = sub
        if let os = attributes[SCXMLKey.os] { sub.os = os }
        if !sub.checkVersion(curSysVersion) { return }
        sub.subCategoryID = id
        if let recommend = attributes[SCXMLKey.recommend] {
            sub.recommend = Self.xmlBool(recommend)
            // "Clean with caution" uses the same attribute.
            sub.isCautious = sub.recommend
        }
        if let showAction = attributes[SCXMLKey.showAction] { sub.showAction = Self.xmlBool(showAction) }
        if let fastMode = attributes[SCXMLKey.fastMode] { sub.fastMode = Self.xmlBool(fastMode) }
        if let bundleId = attributes[SCXMLKey.bundleId] { sub.bundleId = bundleId }
        if let appStoreBundleId = attributes[SCXMLKey.appStoreBundleId] { sub.appStoreBundleId = appStoreBundleId }
        if attributes[SCXMLKey.defaultState] != nil {
            // The first level defaults to on.
            sub.defaultState = .on
        }
        // "Other app junk": insert the auto-adapted apps first.
        if id == "22222", let category = curCategoryItem {
            SCItemCreateHelper.createAllSoftAdaptCategorySubItem(installBundleIdDic, curCategoryItem: category)
        }
        let installed = sub.bundleId.map { installBundleIdDic[$0] != nil } ?? false
            || sub.appStoreBundleId.map { installBundleIdDic[$0] != nil } ?? false
        if sub.bundleId == nil || installed {
            curCategoryItem?.addSubCategoryItem(sub)
            if let bundleId = sub.bundleId { installBundleIdDic.removeValue(forKey: bundleId) }
            if let appStoreBundleId = sub.appStoreBundleId { installBundleIdDic.removeValue(forKey: appStoreBundleId) }
        }
    }

    private func createCategoryItem(_ attributes: [String: String]) {
        guard let id = attributes[SCXMLKey.id] else { return }
        let item = SCCategoryItem()
        item.categoryID = id
        curCategoryItem = item
    }

    private static let actionTypes: [String: SCActionType] = [
        SCXMLKey.file: .file, SCXMLKey.dir: .dir, SCXMLKey.language: .language, SCXMLKey.brokenPlist: .brokenPlist,
        SCXMLKey.brokenRegister: .brokenRegister, SCXMLKey.developer: .developer, SCXMLKey.appLeft: .appLeft,
        SCXMLKey.binary: .binary, SCXMLKey.otherBinary: .otherBinary, SCXMLKey.installPackage: .installPackage,
        SCXMLKey.mail: .mail, SCXMLKey.soft: .soft, SCXMLKey.derivedApp: .derivedApp, SCXMLKey.archives: .archives,
        SCXMLKey.appCache: .softAppCache, SCXMLKey.leftCache: .leftCache, SCXMLKey.leftLog: .leftLog,
        SCXMLKey.wechatAvatar: .wechatAvatar, SCXMLKey.wechatImage: .wechatImage, SCXMLKey.wechatImage90: .wechatImage90,
        SCXMLKey.wechatFile: .wechatFile, SCXMLKey.wechatVideo: .wechatVideo, SCXMLKey.wechatAudio: .wechatAudio,
    ]

    private static let cleanTypes: [String: SCCleanType] = [
        SCXMLKey.truncate: .truncate, SCXMLKey.moveTrash: .moveTrash, SCXMLKey.removeLanguage: .removeLanguage,
        SCXMLKey.cutBinary: .cutBinary, SCXMLKey.deleteBinary: .deleteBinary, SCXMLKey.deletePackage: .deletePackage,
        SCXMLKey.safariCookies: .safariCookies,
    ]

    private func createActionItem(_ attributes: [String: String]) {
        guard let type = attributes[SCXMLKey.type] else { return }
        let action = SCActionItem()
        curActionItem = action
        if let id = attributes[SCXMLKey.id] { action.actionID = id }
        if let os = attributes[SCXMLKey.os] { action.os = os }
        if !action.checkVersion(curSysVersion) { return }
        if let sandbox = attributes[SCXMLKey.sandbox] {
            if sandbox == "yes" { action.sandboxType = .yes }
            else if sandbox == "not" { action.sandboxType = .not }
            else if sandbox == "multi" { action.sandboxType = .multi }
        }
        if let actionType = Self.actionTypes[type] { action.type = actionType }
        if let value = attributes[SCXMLKey.cleanEmptyFolder] { action.cleanemptyfolder = Self.xmlBool(value) }
        if let value = attributes[SCXMLKey.cleanHiddenFile] { action.cleanhiddenfile = Self.xmlBool(value) }
        if let caution = attributes[SCXMLKey.caution] { action.cautionID = caution }
        if let recommend = attributes[SCXMLKey.recommend] { action.recommend = Self.xmlBool(recommend) }
        if let clean = attributes[SCXMLKey.clean] { action.cleanType = Self.cleanTypes[clean] ?? .remove }
        if let appPath = attributes[SCXMLKey.appPath] { action.appPath = appPath }
        if let bundle = attributes[SCXMLKey.bundle] { action.bundleID = bundle }
        if let appVersion = attributes[SCXMLKey.appVersion] { action.appVersion = appVersion }
        if let buildVersion = attributes[SCXMLKey.buildVersion] { action.buildVersion = buildVersion }

        if action.checkAppVersion() {
            curCategorySubItem?.addActionItem(action)
        } else if let actionID = action.actionID {
            if notAddActionID == actionID { curCategorySubItem?.addActionItem(action) }
            notAddActionID = actionID
        }
        action.bundleID = curCategorySubItem?.bundleId
        if let appStoreBundleId = curCategorySubItem?.appStoreBundleId { action.appstoreBundleID = appStoreBundleId }
    }

    private func fillActionAtomItem(_ attributes: [String: String]) {
        let atom = SCActionAtomItem()
        if let filters = attributes[SCXMLKey.filters] { atom.resultFilters = filters }
        curActionItem?.atomItem = atom
    }

    private func fillActionPathItem(_ attributes: [String: String]) {
        let pathItem = SCActionPathItem()
        if let level = attributes[SCXMLKey.level] { pathItem.level = (level as NSString).intValue }
        if let fileName = attributes[SCXMLKey.fileName] { pathItem.filename = fileName }
        if let type = attributes[SCXMLKey.type] { pathItem.type = type }
        if let value = attributes[SCXMLKey.value] { pathItem.value = value }
        if let value1 = attributes[SCXMLKey.value1] { pathItem.value1 = value1 }
        if let filters = attributes[SCXMLKey.filters] { pathItem.scanFilters = filters }
        curActionItem?.addActionPathItem(pathItem)
    }

    // MARK: XMLParserDelegate

    func parserDidStartDocument(_ parser: XMLParser) {
        if !onlyVersion { delegate?.xmlParseDidStart() }
    }

    func parser(_ parser: XMLParser, parseErrorOccurred parseError: Error) {
        if onlyVersion && (parseError as NSError).code == XMLParser.ErrorCode.delegateAbortedParseError.rawValue { return }
        delegate?.xmlParseErro(parseError)
    }

    func parser(_ parser: XMLParser, validationErrorOccurred validationError: Error) {
        delegate?.xmlParseErro(validationError)
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        parseKeyArray.append(elementName)
        let level = parseKeyArray.count
        if level > 1 {
            let section = parseKeyArray[1]
            if section == SCXMLKey.filters && elementName == SCXMLKey.filter { createFilterItem(attributeDict) }
            if section == SCXMLKey.cautions && elementName == SCXMLKey.caution { createCautionItem(attributeDict) }
            if section == SCXMLKey.category {
                switch level {
                case 2:
                    createCategoryItem(attributeDict)
                case 3 where elementName == SCXMLKey.item:
                    notAddActionID = nil
                    createCategorySubItem(attributeDict)
                case 4 where elementName == SCXMLKey.action:
                    createActionItem(attributeDict)
                case 5:
                    if elementName == SCXMLKey.atom { fillActionAtomItem(attributeDict) }
                    else if elementName == SCXMLKey.path { fillActionPathItem(attributeDict) }
                default:
                    break
                }
            }
        } else if elementName == SCXMLKey.garbage {
            version = attributeDict["version"]
            if onlyVersion {
                parser.abortParsing()
                parseKeyArray.removeAll()
            }
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let level = parseKeyArray.count
        if elementName == SCXMLKey.filter {
            if let item = curFilterItem { delegate?.xmlParseDidEndFilter(item) }
            curFilterItem = nil
        }
        if elementName == SCXMLKey.caution {
            if let item = curCautionItem { delegate?.xmlParseDidEndCaution(item) }
            curCautionItem = nil
        }
        if elementName == SCXMLKey.category {
            if let item = curCategoryItem {
                delegate?.xmlParseDidEndCategory(item)
                item.refreshStateValue()
            }
            curCategoryItem = nil
        }
        if level == 3 && elementName == SCXMLKey.item { curCategorySubItem = nil }
        if level == 4 && elementName == SCXMLKey.action { curActionItem = nil }
        if !parseKeyArray.isEmpty { parseKeyArray.removeLast() }
    }

    /// CDATA titles and tips arrive here (there is no foundCDATA handler).
    func parser(_ parser: XMLParser, foundCharacters string: String) {
        let level = parseKeyArray.count
        let last = parseKeyArray.last
        if level == 3 {
            if last == SCXMLKey.title { curCategoryItem?.title = string }
            else if last == SCXMLKey.tips { curCategoryItem?.tips = string }
        } else if level == 4 {
            if last == SCXMLKey.title { curCategorySubItem?.title = string }
            else if last == SCXMLKey.tips, curCategorySubItem?.tips == nil { curCategorySubItem?.tips = string }
        } else if level == 5 {
            if last == SCXMLKey.title { curActionItem?.title = string }
        }
    }

    func parserDidEndDocument(_ parser: XMLParser) {
        if !onlyVersion { delegate?.xmlParseDidEnd() }
    }
}

// MARK: - KXXMLParseManager

final class SCXMLParseManager: SCXMLParseDelegate {
    nonisolated(unsafe) static let shared = SCXMLParseManager()

    private let lock = NSRecursiveLock()
    private var filterDict: [String: SCFilterItem] = [:]
    private var categoryDict: [String: SCCategoryItem] = [:]
    private var cautionDict: [String: SCCautionItem] = [:]
    private var parseEnd = false

    /// Rule updates were stored here; an unsigned leftover is removed before parsing.
    private var knowledgePath: String {
        let folder = KXLanguage.isChinese ? "KnowledgeCh" : "KnowledgeEn"
        return ("~/Library/Application Support/org.koix.cleaner/\(folder)/2" as NSString).expandingTildeInPath
    }

    private func safeRemoveKnowledgeFileIfNeeded() {
        let path = knowledgePath
        var st = stat()
        guard lstat(path, &st) == 0 else { return }
        guard (st.st_mode & S_IFMT) == S_IFREG else {
            NSLog("KoiX Cleaner skip knowledge delete, not a regular file: %@", path)
            return
        }
        let supportRoot = ("~/Library/Application Support/org.koix.cleaner" as NSString).expandingTildeInPath
        let bound = supportRoot.hasSuffix("/") ? supportRoot : supportRoot + "/"
        guard path == supportRoot || path.hasPrefix(bound) else {
            NSLog("KoiX Cleaner skip knowledge delete, outside support dir: %@", path)
            return
        }
        do {
            try FileManager.default.removeItem(atPath: path)
            NSLog("KoiX Cleaner removed unsigned knowledge file: %@", path)
        } catch {
            NSLog("KoiX Cleaner knowledge delete failed: %@ error = %@", path, "\(error)")
        }
    }

    func setParseEndNO() {
        lock.lock()
        parseEnd = false
        lock.unlock()
    }

    @discardableResult
    func startParaseXML(_ refresh: Bool) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if !refresh && parseEnd { return true }
        safeRemoveKnowledgeFileIfNeeded()
        NSLog("KoiX Cleaner use built-in xml")
        let parse = SCXMLParse()
        parse.delegate = self
        let ok = parse.parseXMLWithData(nil)
        SCCleanPathAllowlist.rebuild(fromCategoryDict: ok ? categoryDict : [:])
        return ok
    }

    func filterItemDict() -> [String: SCFilterItem] {
        lock.lock()
        defer { lock.unlock() }
        return filterDict
    }

    func categoryItemDict() -> [String: SCCategoryItem] {
        lock.lock()
        defer { lock.unlock() }
        return categoryDict
    }

    func cautionItemDict() -> [String: SCCautionItem] {
        lock.lock()
        defer { lock.unlock() }
        return cautionDict
    }

    func checkWarnItemAtPath(_ resultItem: SCResultItem?, bundleID bundle: inout String?, appName name: inout String?) -> Bool {
        guard let resultItem, let cautionID = resultItem.cautionID else { return false }
        let cautions = cautionItemDict()
        for id in cautionID.components(separatedBy: "|") {
            if cautions[id]?.fliterCleanItem(resultItem.path, bundleID: &bundle, appName: &name) == true { return true }
        }
        return false
    }

    func titleWithCategoryID(_ categoryID: String) -> String? {
        categoryItemDict()[categoryID]?.title
    }

    // MARK: SCXMLParseDelegate

    func xmlParseErro(_ error: Error) {
        NSLog("KoiX Cleaner xml parse error = %@", "\(error)")
        safeRemoveKnowledgeFileIfNeeded()
    }

    func xmlParseDidStart() {
        lock.lock()
        parseEnd = false
        filterDict.removeAll()
        categoryDict.removeAll()
        cautionDict.removeAll()
        lock.unlock()
    }

    func xmlParseDidEndCaution(_ item: SCCautionItem) {
        guard let id = item.cautionID else { return }
        lock.lock()
        cautionDict[id] = item
        lock.unlock()
    }

    func xmlParseDidEndFilter(_ item: SCFilterItem) {
        guard let id = item.filterID else { return }
        lock.lock()
        filterDict[id] = item
        lock.unlock()
    }

    func xmlParseDidEndCategory(_ item: SCCategoryItem) {
        guard let id = item.categoryID else { return }
        lock.lock()
        categoryDict[id] = item
        lock.unlock()
    }

    func xmlParseDidEnd() {
        lock.lock()
        parseEnd = true
        let dict = categoryDict
        lock.unlock()
        SCCleanPathAllowlist.rebuild(fromCategoryDict: dict)
    }
}

// MARK: - KXItemCreateHelper

/// Builds cache/log rules for installed apps that the rule file does not know.
enum SCItemCreateHelper {
    private enum ActionKind { case cache, logs }

    static func createAllSoftAdaptCategorySubItem(_ installBundleIdDic: [String: String], curCategoryItem categoryItem: SCCategoryItem) {
        if installBundleIdDic.isEmpty { return }
        // The id must identify the app so the user's selection can be remembered.
        let keys = installBundleIdDic.keys.sorted()
        for bundleId in keys where !bundleId.contains("com.apple") {
            if let sub = processInfoToCreateSubItem(bundleId, installBundleIdDic) { categoryItem.addSubCategoryItem(sub) }
        }
        for bundleId in keys where bundleId.contains("com.apple") && !bundleId.contains("com.apple.logic") {
            if let sub = processInfoToCreateSubItem(bundleId, installBundleIdDic) { categoryItem.addSubCategoryItem(sub) }
        }
    }

    private static let browsers: Set<String> = ["com.apple.Safari", "com.google.Chrome", "com.operasoftware.Opera",
                                                "org.mozilla.firefox", "com.tencent.QQBrowser", "com.quark.desktop"]

    private static func processInfoToCreateSubItem(_ bundleId: String, _ installBundleDic: [String: String]) -> SCCategorySubItem? {
        if browsers.contains(bundleId) { return nil }
        let bundle = Bundle(identifier: bundleId)
        let appSearchName = bundle?.infoDictionary?[kCFBundleNameKey as String] as? String
        var displayName = bundle?.localizedInfoDictionary?[kCFBundleNameKey as String] as? String
        if displayName == nil { displayName = appSearchName }
        guard let displayName, !displayName.isEmpty else { return nil }
        return createSoftAdaptCategorySubItem(id: bundleId, displayName: displayName, searchName: appSearchName,
                                              bundleId: bundleId, appPath: installBundleDic[bundleId])
    }

    static func createSoftAdaptCategorySubItem(id subCateId: String, displayName: String, searchName: String?,
                                               bundleId: String, appPath: String?) -> SCCategorySubItem {
        let sub = SCCategorySubItem()
        sub.subCategoryID = subCateId
        sub.bundleId = subCateId
        sub.title = displayName
        sub.tips = String(format: KXL("清理%@缓存文件及日志文件", "Cleaner"), displayName)
        sub.fastMode = true
        sub.showAction = true
        if ["com.google.android.studio", "com.jetbrains.intellij", "com.jetbrains.PhpStorm"].contains(bundleId) {
            sub.recommend = false
            sub.fastMode = false
        }
        let cache = createActionItem("\(subCateId)1", displayName: displayName, kind: .cache, bundleId: bundleId, appPath: appPath)
        // Sketch caches of adapted apps are not cleaned by default.
        if bundleId.contains("com.bohemiancoding.sketch") { cache.recommend = false }
        sub.addActionItem(cache)
        sub.addActionItem(createActionItem("\(subCateId)2", displayName: displayName, kind: .logs, bundleId: bundleId, appPath: appPath))
        return sub
    }

    private static func createActionItem(_ actionId: String, displayName: String, kind: ActionKind,
                                         bundleId: String, appPath: String?) -> SCActionItem {
        let action = SCActionItem()
        action.actionID = actionId
        let sandboxType = SCAppSandboxHelper.shared.getAppSandboxInfo(bundleId: bundleId, appPath: appPath)
        switch kind {
        case .cache:
            action.type = .softAppCache
            action.bundleID = bundleId
            action.appPath = appPath
            action.sandboxType = sandboxType
            action.title = String(format: KXL("%@缓存", "Cleaner"), displayName)
        case .logs:
            action.type = .file
            action.title = String(format: KXL("%@日志", "Cleaner"), displayName)
            let sandboxLogs = "~/Library/Containers/\(bundleId)/Data/Library/Logs/"
            let logs = "~/Library/Logs/\(bundleId)/"
            switch sandboxType {
            case .yes: action.addActionPathItem(pathItem(sandboxLogs))
            case .not: action.addActionPathItem(pathItem(logs))
            default:
                action.addActionPathItem(pathItem(sandboxLogs))
                action.addActionPathItem(pathItem(logs))
            }
        }
        return action
    }

    private static func pathItem(_ path: String) -> SCActionPathItem {
        let item = SCActionPathItem()
        item.type = SCXMLKey.abs
        item.value = path
        item.level = 1
        return item
    }
}

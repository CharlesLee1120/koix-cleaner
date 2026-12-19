// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Port of LMBaseScan.
class FMBaseScan {
    private let cancelLock = NSLock()
    private var _cancel = false

    var cancel: Bool {
        get { cancelLock.lock(); defer { cancelLock.unlock() }; return _cancel }
        set { cancelLock.lock(); _cancel = newValue; cancelLock.unlock() }
    }

    func start() {
        cancel = false
    }

    /// Keeps the folders created more (`before`) or less than 90 days ago that are non-empty.
    func filterPathArray(_ pathArray: [String], parentDir: String?, continueExec: ((String) -> Bool)?,
                         before: Bool) -> [String] {
        var result: [String] = []
        for name in pathArray {
            if cancel { break }
            autoreleasepool {
                var path = name
                if let parentDir {
                    path = (parentDir as NSString).appendingPathComponent(path)
                }
                if let continueExec, !continueExec(path) { return }
                var isDirectory = false
                if FMFileHelper.isEmptyDirectory(path, filterHiddenItem: true, isDirectory: &isDirectory) || !isDirectory {
                    return
                }
                let attributes = try? FileManager.default.attributesOfItem(atPath: path)
                let createTime = (attributes?[.creationDate] as? Date)?.timeIntervalSince1970 ?? 0
                let interval = Date().timeIntervalSince1970 - createTime
                if before {
                    if interval > 90 * 24 * 60 * 60 { result.append(path) }
                } else {
                    if interval <= 90 * 24 * 60 * 60 { result.append(path) }
                }
            }
        }
        return result
    }

    func callbackResultArray(_ resultArray: [String], appType: FMAppCategoryItemType, type: FMScanType,
                             before: Bool, completion: ((FMResultItem) -> Void)?) {
        for result in resultArray {
            let resultItem = FMResultItem()
            resultItem.path = result
            resultItem.appType = appType
            resultItem.fileType = type
            if let last = result.components(separatedBy: "/").last {
                resultItem.title = last
            }
            resultItem.selecteState = before ? .on : .off
            if resultItem.fileSize != 0 {
                completion?(resultItem)
            }
            if cancel { break }
        }
    }

    /// Folders found by Spotlight under `path` (the query is the quoted part of `shellString`)
    /// whose path contains `keyWord`.
    func getPath(_ path: String, shellString: String, keyword keyWord: String) -> [String]? {
        let path = path.replacingOccurrences(of: "~", with: String.getUserHomePath())
        guard let start = shellString.range(of: "'"),
              let end = shellString.range(of: "'", options: .backwards),
              end.lowerBound > start.lowerBound else { return nil }
        let query = String(shellString[start.upperBound..<end.lowerBound])
        guard let retPath = QMShellExcuteHelper.executeLaunchPath("/usr/bin/mdfind", arguments: ["-onlyin", path, query]),
              !retPath.isEmpty else { return nil }
        var result: [String] = []
        for resultPath in retPath.components(separatedBy: "\n") {
            if resultPath.contains(keyWord) {
                result.append(resultPath)
            }
            if cancel { break }
        }
        return result
    }

    /// Sub folders of `path` at `destinationLevel` (levels start at 1), descending only into
    /// folders accepted by `isMatching`.
    func enumerateSubdirectories(atPath path: String, destinationLevel: Int,
                                 isMatching: ((String, Int) -> Bool)?) -> [String] {
        let fileManager = FileManager.default
        guard let enumerator = fileManager.enumerator(atPath: path) else { return [] }
        var subdirectories: [String] = []
        while let subPath = enumerator.nextObject() as? String {
            let fullPath = (path as NSString).appendingPathComponent(subPath)
            var isDir: ObjCBool = false
            fileManager.fileExists(atPath: fullPath, isDirectory: &isDir)
            if !isDir.boolValue { continue }
            let currentLevel = enumerator.level
            if let isMatching, isMatching(fullPath, currentLevel) {
                if currentLevel == destinationLevel {
                    subdirectories.append(fullPath)
                    enumerator.skipDescendants()
                }
            } else {
                enumerator.skipDescendants()
            }
            if cancel { break }
        }
        return subdirectories
    }

    /// Non-hidden sub folders of each path, up to `maxDepth`, accepted by `filterBlock`.
    func findSubdirectories(fromPaths pathArray: [String], maxDepth: Int,
                            filterBlock: ((String, Int) -> Bool)?) -> [String] {
        var subdirectories: [String] = []
        let fileManager = FileManager.default
        for path in pathArray {
            if cancel { break }
            autoreleasepool {
                let expandedPath = (path as NSString).expandingTildeInPath
                guard let enumerator = fileManager.enumerator(atPath: expandedPath) else { return }
                while let subPath = enumerator.nextObject() as? String {
                    if cancel { break }
                    let currentDepth = enumerator.level
                    if currentDepth > maxDepth {
                        enumerator.skipDescendants()
                        continue
                    }
                    let fullPath = (expandedPath as NSString).appendingPathComponent(subPath)
                    var isDir: ObjCBool = false
                    if fileManager.fileExists(atPath: fullPath, isDirectory: &isDir), isDir.boolValue {
                        if !(subPath as NSString).lastPathComponent.hasPrefix(".") {
                            if filterBlock == nil || filterBlock!(fullPath, currentDepth) {
                                subdirectories.append(fullPath)
                            }
                        } else {
                            enumerator.skipDescendants()
                            continue
                        }
                        if currentDepth == maxDepth {
                            enumerator.skipDescendants()
                            continue
                        }
                    }
                }
            }
        }
        return subdirectories
    }
}

// MARK: - WeChat

protocol FMWeChatScanDelegate: AnyObject {
    func weChatScan(type: FMScanType, resultItem: FMResultItem)
}

/// Port of LMWeChatScan.
final class FMWeChatScan: FMBaseScan {
    static let weChatScanPath = "~/Library/Containers/com.tencent.xinWeChat/Data/Library/Application Support/com.tencent.xinWeChat/"
    static let weChat4ScanPath = "~/Library/Containers/com.tencent.xinWeChat/Data/Documents/xwechat_files"

    weak var delegate: FMWeChatScanDelegate?

    func startScanWeChat() {
        start()
        scanWeChat(.image, before: true)
        scanWeChat(.image, before: false)
        scanWeChat(.file, before: true)
        scanWeChat(.file, before: false)
        scanWeChat(.video, before: true)
        scanWeChat(.video, before: false)

        // WeChat 4
        scanWeChat4(.image, before: true)
        scanWeChat4(.image, before: false)
        scanWeChat4(.file, before: true)
        scanWeChat4(.file, before: false)
        scanWeChat4(.video, before: true)
        scanWeChat4(.video, before: false)
    }

    func scanWeChat(_ type: FMScanType, before: Bool) {
        let keyWord: String
        let shellString: String
        switch type {
        case .image:
            keyWord = "Image"
            shellString = "mdfind -onlyin \"%@\" 'kMDItemContentType == \"public.folder\" && kMDItemDisplayName=\"Image\"'"
        case .file:
            keyWord = "File"
            shellString = "mdfind -onlyin \"%@\" 'kMDItemContentType == \"public.folder\" && kMDItemDisplayName=\"File\"'"
        case .video:
            keyWord = "Video"
            shellString = "mdfind -onlyin \"%@\" 'kMDItemContentType == \"public.folder\" && kMDItemDisplayName=\"Video\"'"
        }
        guard let pathArray = getPath(Self.weChatScanPath, shellString: shellString, keyword: keyWord),
              !pathArray.isEmpty else { return }
        let resultArr = filterPathArray(pathArray, parentDir: nil, continueExec: { $0.contains("/Message/MessageTemp") },
                                        before: before)
        callbackResultArray(resultArr, appType: .weChat, type: type, before: before) { [weak self] item in
            guard let self, !self.cancel else { return }
            self.delegate?.weChatScan(type: type, resultItem: item)
        }
    }

    func scanWeChat4(_ type: FMScanType, before: Bool) {
        let keyWord: String
        let shellString: String
        let pathContainString: String
        switch type {
        case .image:
            keyWord = "attach"
            shellString = "mdfind -onlyin \"%@\" 'kMDItemContentType == \"public.folder\" && kMDItemDisplayName=\"attach\"'"
            pathContainString = "/msg/attach"
        case .file:
            keyWord = "file"
            shellString = "mdfind -onlyin \"%@\" 'kMDItemContentType == \"public.folder\" && kMDItemDisplayName=\"file\"'"
            pathContainString = "/msg/file"
        case .video:
            keyWord = "video"
            shellString = "mdfind -onlyin \"%@\" 'kMDItemContentType == \"public.folder\" && kMDItemDisplayName=\"video\"'"
            pathContainString = "/msg/video"
        }
        guard var pathArray = getPath(Self.weChat4ScanPath, shellString: shellString, keyword: keyWord),
              !pathArray.isEmpty else { return }
        // one level further down (two for images)
        let targetDepth = type == .image ? 2 : 1
        pathArray = findSubdirectories(fromPaths: pathArray, maxDepth: targetDepth) { _, depth in depth == targetDepth }
        let resultArr = filterPathArray(pathArray, parentDir: nil, continueExec: { $0.contains(pathContainString) },
                                        before: before)
        callbackResultArray(resultArr, appType: .weChat, type: type, before: before) { [weak self] item in
            guard let self, !self.cancel else { return }
            self.delegate?.weChatScan(type: type, resultItem: item)
        }
    }
}

// MARK: - WeCom

protocol FMWorkWeChatScanDelegate: AnyObject {
    func workWeChatScan(type: FMScanType, resultItem: FMResultItem)
}

/// Port of LMWorkWeChatScan.
final class FMWorkWeChatScan: FMBaseScan {
    static let workWeChatScanPath = "~/Library/Containers/com.tencent.WeWorkMac/Data/Documents/Profiles"

    weak var delegate: FMWorkWeChatScanDelegate?

    func startScanWorkWeChat() {
        start()
        scanWorkWeChat(.image, before: true)
        scanWorkWeChat(.image, before: false)
        scanWorkWeChat(.file, before: true)
        scanWorkWeChat(.file, before: false)
        scanWorkWeChat(.video, before: true)
        scanWorkWeChat(.video, before: false)
    }

    func scanWorkWeChat(_ type: FMScanType, before: Bool) {
        let keyWord: String
        let shellString: String
        switch type {
        case .image:
            keyWord = "Image"
            shellString = "mdfind -onlyin \"%@\" 'kMDItemContentType == \"public.folder\" && kMDItemDisplayName=\"Images\"'"
        case .file:
            keyWord = "File"
            shellString = "mdfind -onlyin \"%@\" 'kMDItemContentType == \"public.folder\" && kMDItemDisplayName=\"Files\"'"
        case .video:
            keyWord = "Video"
            shellString = "mdfind -onlyin \"%@\" 'kMDItemContentType == \"public.folder\" && kMDItemDisplayName=\"Videos\"'"
        }
        guard let pathArray = getPath(Self.workWeChatScanPath, shellString: shellString, keyword: keyWord),
              !pathArray.isEmpty else { return }
        var resultArr: [String] = []
        for path in pathArray {
            if !path.contains("/Caches/Files") && !path.contains("/Caches/Images") && !path.contains("/Caches/Videos") {
                continue
            }
            let subArr = (try? FileManager.default.contentsOfDirectory(atPath: path)) ?? []
            resultArr += filterPathArray(subArr, parentDir: path, continueExec: { _ in true }, before: before)
        }
        callbackResultArray(resultArr, appType: .weCom, type: type, before: before) { [weak self] item in
            guard let self, !self.cancel else { return }
            self.delegate?.workWeChatScan(type: type, resultItem: item)
        }
    }
}

// MARK: - QQ

protocol FMQQScanDelegate: AnyObject {
    func qqScan(type: FMScanType, resultItem: FMResultItem)
}

/// Port of LMQQScan.
final class FMQQScan: FMBaseScan {
    static let qqScanPath = "~/Library/Containers/com.tencent.qq/Data/Library/Caches"
    static let qqScanNewPath = "~/Library/Containers/com.tencent.qq/Data/Library/Application Support/QQ"

    weak var delegate: FMQQScanDelegate?

    func startScanQQ() {
        start()
        scanQQ(.image, before: true)
        scanQQ(.image, before: false)
        scanQQ(.file, before: true)
        scanQQ(.file, before: false)
        scanQQ(.video, before: true)
        scanQQ(.video, before: false)

        scanNewQQ(.image, before: true)
        scanNewQQ(.image, before: false)
        scanNewQQ(.file, before: true)
        scanNewQQ(.file, before: false)
        scanNewQQ(.video, before: true)
        scanNewQQ(.video, before: false)
    }

    func scanQQ(_ type: FMScanType, before: Bool) {
        let originPath = Self.qqScanPath.replacingOccurrences(of: "~", with: String.getUserHomePath()) as NSString
        let pathArray: [String]
        switch type {
        case .image: pathArray = [originPath.appendingPathComponent("Images")]
        case .file: pathArray = [originPath.appendingPathComponent("Files")]
        case .video: pathArray = [originPath.appendingPathComponent("Videos")]
        }
        var resultArr: [String] = []
        for path in pathArray {
            if !path.contains("/Caches/Images") && !path.contains("/Caches/Videos") && !path.contains("/Caches/Files") {
                continue
            }
            let subArr = (try? FileManager.default.contentsOfDirectory(atPath: path)) ?? []
            resultArr += filterPathArray(subArr, parentDir: path, continueExec: { _ in true }, before: before)
        }
        callbackResultArray(resultArr, appType: .qq, type: type, before: before) { [weak self] item in
            guard let self, !self.cancel else { return }
            self.delegate?.qqScan(type: type, resultItem: item)
        }
    }

    func scanNewQQ(_ type: FMScanType, before: Bool) {
        let originPath = Self.qqScanNewPath.replacingOccurrences(of: "~", with: String.getUserHomePath())
        // 1. user folders (nt_qq_*), depth 1
        let userDirectories = enumerateSubdirectories(atPath: originPath, destinationLevel: 1) { fullPath, level in
            let lastFileName = (fullPath as NSString).pathComponents.last ?? ""
            return level == 1 ? lastFileName.hasPrefix("nt_qq_") : false
        }
        let targetDirectories: [String]
        switch type {
        case .image: targetDirectories = findPicDirectories(atUserDirectories: userDirectories)
        case .file: targetDirectories = findFileDirectories(atUserDirectories: userDirectories)
        case .video: targetDirectories = findVideoDirectories(atUserDirectories: userDirectories)
        }
        let resultArr = filterPathArray(targetDirectories, parentDir: nil, continueExec: { _ in true }, before: before)
        callbackResultArray(resultArr, appType: .qq, type: type, before: before) { [weak self] item in
            guard let self, !self.cancel else { return }
            self.delegate?.qqScan(type: type, resultItem: item)
        }
    }

    private func subPaths(_ path: String) -> [String] {
        let contents = (try? FileManager.default.contentsOfDirectory(atPath: path)) ?? []
        return contents.map { (path as NSString).appendingPathComponent($0) }
    }

    private func findPicDirectories(atUserDirectories userDirectories: [String]) -> [String] {
        userDirectories.flatMap { subPaths(($0 as NSString).appendingPathComponent("nt_data/Pic")) }
    }

    private func findFileDirectories(atUserDirectories userDirectories: [String]) -> [String] {
        userDirectories.map { ($0 as NSString).appendingPathComponent("nt_data/File") }
    }

    private func findVideoDirectories(atUserDirectories userDirectories: [String]) -> [String] {
        userDirectories.flatMap { subPaths(($0 as NSString).appendingPathComponent("nt_data/Video")) }
    }
}

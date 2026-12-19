// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import CryptoKit
import zlib

// 1. Enumerate the chosen folders (packages are compared as a whole).
// 2. Group files (>= 200 KiB) and leaf folders by exact size.
// 3. Folders: compare contents recursively. Files: MD5 of the first 10 MiB; files over
//    10 MiB that share it are then told apart by a CRC32 of the rest, exactly like the original.

let DFBundlePrefix = "F:"
let DFIndexFileProgress: Float = 0.2
let DFCalculateProgress: Float = 0.6
let DFMaxSearchProgress: Float = DFIndexFileProgress + DFCalculateProgress
let DFFolderCalculateProgress: Float = 0.1

/// Port of McDuplicateFilesDelegate.
protocol DFDuplicateFilesDelegate: AnyObject {
    /// Returns true to interrupt the scan.
    @discardableResult func progressRate(_ value: Float, progressStr path: String?) -> Bool
    func duplicateFileSearchEnd()
    func addDuplicateFileRecord(_ pathArray: [String], totalSize size: UInt64)
    func cancelScan() -> Bool
}

/// Port of KXFileItem.
/// `@unchecked Sendable`: file records are created on the scan queue and only read after hand-off; not compiler-checked.
final class DFFileItem: @unchecked Sendable {
    var fileSize: UInt64 = 0
    var isDir = false
    var filePath = ""
    weak var parentItem: DFFileItem?
    var equalItem: Set<String>?
    var hashStr: String?
    private(set) var childrenItemArray: [DFFileItem] = []

    func addChildrenItem(_ item: DFFileItem) { childrenItemArray.append(item) }
}

/// Port of KXFileScanManagerDelegate.
/// Called on background queues, so conformers must be `Sendable`.
protocol DFFileScanManagerDelegate: AnyObject, Sendable {
    /// Returns true when the scan should stop.
    func scanFileItemProgress(_ item: DFFileItem?, progress value: CGFloat, scanPath path: String?) -> Bool
    func scanFileItemDidEnd(_ userCancel: Bool)
}

/// Port of FileCheckCanRemove (KXDuplicateHelp).
func DFFileCheckCanRemove(_ path: String) -> Bool {
    let fm = FileManager.default
    var isDir: ObjCBool = false
    guard fm.fileExists(atPath: path, isDirectory: &isDir) else { return false }
    // Skip read-only folders.
    if isDir.boolValue && !fm.isWritableFile(atPath: path) { return false }
    return fm.isDeletableFile(atPath: path)
}

/// Port of FileMD5HashWithData: lowercase hex MD5.
func DFMD5Hash(_ data: Data) -> String {
    Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

/// Port of KXDuplicateFileScanManager.
final class DFFileScanManager {
    private let excludeArray: [String]

    init() {
        excludeArray = ["~/Library/".stringByExpandingTildeInPathIgnoreSandbox, "/Library", "/System",
                        "/Applications", "/bin", "/cores", "/sbin", "/usr", "~/.Trash/",
                        "~/.Trash/".stringByExpandingTildeInPathIgnoreSandbox]
    }

    func protectedFolderArray() -> [String] { excludeArray }

    static func systemProtectPath() -> [String] {
        ["~/Library/".stringByExpandingTildeInPathIgnoreSandbox, "/Library", "/System", "/Applications", "/bin",
         "/cores", "/sbin", "/usr", "~/.Trash/", "~/.Trash/".stringByExpandingTildeInPathIgnoreSandbox]
    }

    private static let protectExtensionArray = ["framework", "dll", "jar", "bin"]

    func listPathContent(_ paths: [String], delegate managerDelegate: DFFileScanManagerDelegate) {
        // Skip a path when another selected path contains it.
        let pathArray = paths.filter { path in
            !paths.contains { compare in
                compare != path && compare.count < path.count
                    && (path as NSString).deletingLastPathComponent.hasPrefix(compare)
            }
        }
        let excludeArray = self.excludeArray
        let picturePrefix = "~/Pictures/".stringByExpandingTildeInPathIgnoreSandbox

        DispatchQueue.global().async {
            var resultPathArray: [String] = []
            var cancelScan = false
            let keys: [URLResourceKey] = [.isAliasFileKey, .isDirectoryKey, .isPackageKey, .isHiddenKey]

            for (j, path) in pathArray.enumerated() {
                let enumerator = FileManager.default.enumerator(at: URL(fileURLWithPath: path), includingPropertiesForKeys: keys,
                                                                options: [], errorHandler: nil)
                resultPathArray.append(path)
                var i = 0
                while let contentURL = enumerator?.nextObject() as? URL {
                    let stop: Bool = autoreleasepool {
                        let values = try? contentURL.resourceValues(forKeys: Set(keys))
                        // Aliases.
                        if values?.isAliasFile == true { return false }
                        let isDir = values?.isDirectory ?? false
                        let isPackage = values?.isPackage ?? false
                        let resultPath = contentURL.path
                        if resultPath.isEmpty { return false }
                        // System folders (iCloud excepted): do not descend.
                        for excludePath in excludeArray
                        where resultPath.hasPrefix(excludePath) && !KXiCloudPathHelper.isICloudSubPath(path) {
                            enumerator?.skipDescendants()
                        }
                        // Packages are compared as a whole, except photo libraries under ~/Pictures.
                        if isPackage && !resultPath.hasPrefix(picturePrefix) {
                            enumerator?.skipDescendants()
                        }
                        if Self.protectExtensionArray.contains((resultPath as NSString).pathExtension) {
                            enumerator?.skipDescendants()
                            return false
                        }
                        if values?.isHidden == true {
                            if isDir {
                                enumerator?.skipDescendants()
                            } else if (resultPath as NSString).lastPathComponent == ".DS_Store" {
                                return false
                            }
                        }
                        resultPathArray.append(resultPath)
                        // Simulated progress.
                        var itemProcess = 0.0
                        if i <= 10000 {
                            if arc4random_uniform(1000) == 1 {
                                itemProcess = 0.15 * (1 - pow(0.99999, Double(i))) * (Double(j + 1) / Double(pathArray.count))
                            }
                        } else if arc4random_uniform(1000) == 1 {
                            itemProcess = 0.15 + 0.05 * (1 - pow(0.99999, Double(i - 10000))) * (Double(j + 1) / Double(pathArray.count))
                        }
                        if itemProcess > 0 {
                            cancelScan = managerDelegate.scanFileItemProgress(nil, progress: CGFloat(itemProcess), scanPath: contentURL.path)
                        }
                        i += 1
                        return cancelScan
                    }
                    if stop {
                        managerDelegate.scanFileItemDidEnd(true)
                        return
                    }
                }
            }

            var cacheDict: [String: DFFileItem] = [:]
            var resultArray: [DFFileItem] = []
            var n = 0
            let total = Float(max(resultPathArray.count, 1))
            for resultPath in resultPathArray {
                let stop: Bool = autoreleasepool {
                    var fileStat = stat()
                    guard lstat(resultPath, &fileStat) == 0 else { return false }
                    let fileItem = DFFileItem()
                    fileItem.filePath = resultPath
                    fileItem.parentItem = cacheDict[(resultPath as NSString).deletingLastPathComponent]
                    fileItem.parentItem?.addChildrenItem(fileItem)
                    if (fileStat.st_mode & S_IFDIR) == 0 {
                        let size = UInt64(max(fileStat.st_size, 0))
                        fileItem.isDir = false
                        fileItem.fileSize = size
                        // Add the size to every parent folder.
                        var parent = fileItem.parentItem
                        while let p = parent {
                            p.fileSize += size
                            parent = p.parentItem
                        }
                        resultArray.append(fileItem)
                        n += 1
                        let progress = DFIndexFileProgress + Float(n) / total * DFCalculateProgress
                        return managerDelegate.scanFileItemProgress(fileItem, progress: CGFloat(progress), scanPath: resultPath)
                    }
                    fileItem.isDir = true
                    cacheDict[resultPath] = fileItem
                    return false
                }
                if stop {
                    managerDelegate.scanFileItemDidEnd(true)
                    return
                }
            }

            for fileItem in cacheDict.values {
                let progress = DFIndexFileProgress + Float(n) / total * DFCalculateProgress
                cancelScan = managerDelegate.scanFileItemProgress(fileItem, progress: CGFloat(progress), scanPath: fileItem.filePath)
                if cancelScan { break }
                n += 1
            }
            withExtendedLifetime((cacheDict, resultArray)) {
                managerDelegate.scanFileItemDidEnd(cancelScan)
            }
        }
    }

    /// Port of `+calculateSize:delegate:` (package size, at most ~30k entries).
    static func calculateSize(_ path: String, delegate showDelegate: DFDuplicateFilesDelegate?) -> UInt64 {
        guard FileManager.default.fileExists(atPath: path) else { return 0 }
        var fileStat = stat()
        guard lstat(path, &fileStat) == 0 else { return 0 }
        if (fileStat.st_mode & S_IFDIR) != 0 {
            return sizeAtPath(path, delegate: showDelegate)
        }
        return UInt64(max(fileStat.st_size, 0))
    }

    private static func sizeAtPath(_ filePath: String, delegate showDelegate: DFDuplicateFilesDelegate?) -> UInt64 {
        var totalSize: UInt64 = 0
        var limitCount = 0
        var searchPaths = [filePath]
        while !searchPaths.isEmpty && limitCount < 10240 * 3 {
            limitCount += 1
            let shouldStop: Bool = autoreleasepool {
                let fullPath = searchPaths.removeFirst()
                var st = stat()
                if lstat(fullPath, &st) == 0 {
                    if (st.st_mode & S_IFDIR) != 0 {
                        let children = (try? FileManager.default.contentsOfDirectory(atPath: fullPath)) ?? []
                        for child in children {
                            searchPaths.insert((fullPath as NSString).appendingPathComponent(child), at: 0)
                        }
                    } else {
                        totalSize += UInt64(max(st.st_size, 0))
                    }
                }
                return showDelegate == nil || showDelegate!.cancelScan()
            }
            if shouldStop { break }
        }
        return totalSize
    }
}

/// Port of KXDuplicateFiles: finds duplicates among the items the scan manager reports.
/// `@unchecked Sendable`: driven from one scan queue; the parallel MD5 step holds `md5Lock`.
final class DFDuplicateFiles: DFFileScanManagerDelegate, @unchecked Sendable {
    private static let defaultFilterSize: UInt64 = 200 * 1024
    private static let chunkSize = 1024 * 1024

    private var matchesFileSize: [String: [DFFileItem]] = [:]
    private var matchesDirSize: [String: [DFFileItem]] = [:]
    private var duplicateDirArray: [DFFileItem] = []
    private weak var showDelegate: DFDuplicateFilesDelegate?
    private var excludeArray: [String] = []
    private let md5Lock = NSLock()

    private var lastFolderCompareTime: CFAbsoluteTime = 0
    private var lastFileCompareTime: CFAbsoluteTime = 0
    private var compareDotNum = 0
    private var scanFileCount = 0
    private var stoppedFlag = false

    private var stopped: Bool {
        if stoppedFlag { return true }
        guard let showDelegate else { return true }
        return showDelegate.cancelScan()
    }

    func start(_ scanDelegate: DFDuplicateFilesDelegate, path: [String], excludeArray array: [String]?) {
        scanFileCount = 0
        stoppedFlag = true
        showDelegate = scanDelegate
        excludeArray = array ?? []
        duplicateDirArray = []
        matchesFileSize = [:]
        matchesDirSize = [:]
        DFFileScanManager().listPathContent(path, delegate: self)
    }

    func stopScan() { stoppedFlag = true }

    // MARK: DFFileScanManagerDelegate

    func scanFileItemProgress(_ item: DFFileItem?, progress value: CGFloat, scanPath path: String?) -> Bool {
        if let showDelegate {
            stoppedFlag = showDelegate.progressRate(Float(value) * DFMaxSearchProgress, progressStr: path)
        } else {
            stoppedFlag = true
        }
        guard let item else { return stoppedFlag }
        scanFileCount += 1

        // Packages are sized by hand (bounded).
        if item.isDir {
            let isPackage = (try? URL(fileURLWithPath: item.filePath).resourceValues(forKeys: [.isPackageKey]))?.isPackage ?? false
            if isPackage {
                item.fileSize = DFFileScanManager.calculateSize(item.filePath, delegate: showDelegate)
            }
        }
        if item.fileSize < Self.defaultFilterSize { return stoppedFlag }

        // Skip anything inside a .svn / .git working copy.
        var tempItem: DFFileItem? = item
        while let current = tempItem, current.parentItem != nil {
            for name in [".svn", ".git"] {
                var isDir: ObjCBool = false
                let itemPath = (current.filePath as NSString).appendingPathComponent(name)
                if FileManager.default.fileExists(atPath: itemPath, isDirectory: &isDir) && isDir.boolValue {
                    return stoppedFlag
                }
            }
            tempItem = current.parentItem
        }

        if !excludeArray.isEmpty && excludeArray.contains((item.filePath as NSString).pathExtension) {
            return stoppedFlag
        }

        // Group by size (folders get the "F:" prefix).
        var sizeKey = "\(item.fileSize)"
        if item.isDir {
            // Only folders without big sub folders.
            if !checkFileItemDirLevel(item) { return stoppedFlag }
            sizeKey = DFBundlePrefix + sizeKey
            var array = matchesDirSize[sizeKey] ?? []
            if !array.contains(where: { $0 === item }) { array.append(item) }
            matchesDirSize[sizeKey] = array
        } else {
            var array = matchesFileSize[sizeKey] ?? []
            if !array.contains(where: { $0 === item }) { array.append(item) }
            matchesFileSize[sizeKey] = array
        }
        return stoppedFlag
    }

    func scanFileItemDidEnd(_ userCancel: Bool) {
        searchDuplicateFiles()
    }

    private func checkFileItemDirLevel(_ item: DFFileItem) -> Bool {
        !item.childrenItemArray.contains { $0.isDir && $0.fileSize >= Self.defaultFilterSize }
    }

    private func sendResultToDelegate(_ resultDic: [String: [DFFileItem]], fileSize: UInt64) {
        for sameHashArray in resultDic.values {
            let paths = sameHashArray.map { $0.filePath }
            if paths.count <= 1 { continue }
            showDelegate?.addDuplicateFileRecord(paths, totalSize: fileSize)
        }
    }

    private func dotString() -> String {
        switch compareDotNum % 3 {
        case 0: return "."
        case 1: return ".."
        default: return "..."
        }
    }

    // MARK: hashing

    /// Port of `-insertHashDictionary:process:`.
    private func insertHashDictionary(_ fileList: [DFFileItem], process: Float) {
        guard fileList.count >= 2 else { return }
        // Filled from concurrentPerform below; every mutation holds md5Lock.
        nonisolated(unsafe) var resultDict: [String: [DFFileItem]] = [:]
        let chunkSize = Self.chunkSize

        // MD5 of the first 10 MiB, in parallel.
        DispatchQueue.concurrentPerform(iterations: fileList.count) { index in
            autoreleasepool {
                let fileItem = fileList[index]
                if fileItem.hashStr != nil { return }
                let handle = FileHandle(forReadingAtPath: fileItem.filePath)
                var headData = Data(capacity: Int(min(fileItem.fileSize, UInt64(10 * chunkSize))))
                var offset: UInt64 = 0
                while true {
                    guard let handle, let readData = try? handle.read(upToCount: chunkSize), !readData.isEmpty else { break }
                    headData.append(readData)
                    offset += UInt64(readData.count)
                    try? handle.seek(toOffset: offset)
                    if offset >= UInt64(10 * chunkSize) { break }
                }
                try? handle?.close()
                if headData.isEmpty { return }
                if self.showDelegate == nil {
                    self.stoppedFlag = true
                    return
                }
                if self.stopped { return }
                let md5Str = DFMD5Hash(headData)
                if fileItem.fileSize > UInt64(10 * chunkSize) {
                    // Big files: group by head hash, CRC of the rest comes next.
                    self.md5Lock.lock()
                    resultDict[md5Str, default: []].append(fileItem)
                    self.md5Lock.unlock()
                } else {
                    fileItem.hashStr = md5Str
                }
            }
        }

        // CRC32 for big files sharing a head hash.
        for (md5Str, sameHashArray) in resultDict where sameHashArray.count > 1 {
            for fileItem in sameHashArray {
                let finished: Bool = autoreleasepool {
                    let fileHandle = FileHandle(forReadingAtPath: fileItem.filePath)
                    var crc = crc32(0, nil, 0)
                    var offset: UInt64 = 0
                    try? fileHandle?.seek(toOffset: UInt64(10 * chunkSize))
                    var data = (try? fileHandle?.read(upToCount: chunkSize)) ?? Data()
                    while !data.isEmpty {
                        crc = data.withUnsafeBytes { buffer in
                            crc32(crc, buffer.bindMemory(to: Bytef.self).baseAddress, uInt(buffer.count))
                        }
                        // Same offsets as the original (it continues from `offset`, not from 10 MiB).
                        offset += UInt64(data.count)
                        try? fileHandle?.seek(toOffset: offset)
                        data = (try? fileHandle?.read(upToCount: chunkSize)) ?? Data()
                        if showDelegate == nil {
                            stoppedFlag = true
                            return false
                        }
                        let now = CFAbsoluteTimeGetCurrent()
                        if now - lastFileCompareTime >= 0.3 {
                            let processString = KXLF("KXDuplicateFiles_insertHashDictionary_NSString_1", "Duplicate",
                                                     DFSizeHelper.getFileSizeStringBySize(Double(fileItem.fileSize)), dotString())
                            showDelegate?.progressRate(process, progressStr: processString)
                            lastFileCompareTime = now
                            compareDotNum += 1
                        }
                        if stopped { return false }
                    }
                    fileItem.hashStr = "\(md5Str)_\(crc)"
                    try? fileHandle?.close()
                    return !stopped
                }
                if !finished { return }
            }
        }
    }

    /// Port of `-hashCompare:dirType:process:`.
    @discardableResult
    private func hashCompare(_ pathArray: [DFFileItem], dirType: Bool, process: Float) -> [DFFileItem] {
        var hashPathArray = pathArray
        if !dirType {
            // Skip files inside a folder already reported as duplicate.
            hashPathArray = pathArray.filter { item in
                var parent = item.parentItem
                while let p = parent {
                    if duplicateDirArray.contains(where: { $0 === p }) { return false }
                    parent = p.parentItem
                }
                return true
            }
        }
        insertHashDictionary(hashPathArray, process: process)
        return hashPathArray
    }

    /// Port of `-addDuplicateFileToResult:fileSize:`.
    private func addDuplicateFileToResult(_ resultArray: [DFFileItem], fileSize: String) {
        if resultArray.isEmpty { return }
        var resultDic: [String: [DFFileItem]] = [:]
        for item in resultArray {
            guard let hash = item.hashStr else { continue }
            resultDic[hash, default: []].append(item)
        }
        sendResultToDelegate(resultDic, fileSize: UInt64(Int64(fileSize) ?? 0))
    }

    /// Port of `-dirContentsEqualAtItem:item2:layer:process:`.
    private func dirContentsEqual(_ item1: DFFileItem?, _ item2: DFFileItem?, layer: Int, process: Float) -> Bool {
        if stopped { return false }
        guard let item1, let item2 else { return false }
        if item1 === item2 { return false }
        if layer > 20 { return false }
        if item1.fileSize != item2.fileSize { return false }
        if item1.equalItem?.contains(item2.filePath) == true { return true }
        guard item1.isDir && item2.isDir, item1.childrenItemArray.count == item2.childrenItemArray.count else { return false }

        func split(_ item: DFFileItem) -> (dirs: [DFFileItem], files: [DFFileItem]) {
            var dirs: [DFFileItem] = []
            var files: [DFFileItem] = []
            for child in item.childrenItemArray {
                if child.isDir {
                    dirs.append(child)
                } else if !excludeArray.contains((child.filePath as NSString).pathExtension) {
                    files.append(child)
                }
            }
            return (dirs, files)
        }
        let (dirArray1, itemArray1) = split(item1)
        if itemArray1.count < item1.childrenItemArray.count - dirArray1.count { return false }
        let split2 = split(item2)
        let dirArray2 = split2.dirs
        var itemArray2 = split2.files
        if itemArray2.count < item2.childrenItemArray.count - dirArray2.count { return false }
        if dirArray1.count != dirArray2.count { return false }

        // Every file needs a same-size, same-hash partner.
        for innerItem1 in itemArray1 {
            var hasDuplicate = false
            var i = 0
            while i < itemArray2.count {
                let innerItem2 = itemArray2[i]
                if innerItem1.fileSize == innerItem2.fileSize {
                    hashCompare([innerItem1, innerItem2], dirType: true, process: process)
                    if let h1 = innerItem1.hashStr, h1 == innerItem2.hashStr {
                        hasDuplicate = true
                        itemArray2.remove(at: i)
                        break
                    }
                }
                if stopped { return false }
                i += 1
            }
            if !hasDuplicate { return false }
        }

        // Then sub folders.
        var removeDir: [DFFileItem] = []
        for innerItem1 in dirArray1 {
            var result = false
            for innerItem2 in dirArray2 where !removeDir.contains(where: { $0 === innerItem2 }) {
                result = dirContentsEqual(innerItem1, innerItem2, layer: layer + 1, process: process)
                if result {
                    removeDir.append(innerItem2)
                    break
                }
            }
            if !result { return false }
        }
        return true
    }

    /// Port of `-bundleCompare:fileSize:process:`.
    private func bundleCompare(_ pathArray: [DFFileItem], fileSize: String, process: Float) {
        var tempMatchesDirDict: [String: [DFFileItem]] = [:]
        var compareArray = pathArray
        var compareItemArray: [DFFileItem] = []
        let uintFileSize = UInt64(Int64(fileSize) ?? 0)
        let needShowProcess = uintFileSize &* UInt64(pathArray.count) > 1024 * 1024 * 100

        for fileItem in pathArray {
            if compareItemArray.contains(where: { $0 === fileItem }) { continue }
            compareItemArray.append(fileItem)

            // Unsigned index with wrap-around, like the original NSUInteger loop.
            var j: UInt = 0
            while j < UInt(compareArray.count) {
                defer { j &+= 1 }
                let compareItem = compareArray[Int(j)]
                if fileItem === compareItem { continue }
                var item1: DFFileItem? = fileItem
                var item2: DFFileItem? = compareItem
                var matched1: DFFileItem?
                var matched2: DFFileItem?

                if needShowProcess {
                    let now = CFAbsoluteTimeGetCurrent()
                    if now - lastFolderCompareTime >= 0.3 {
                        let processString = KXLF("KXDuplicateFiles_bundleCompare_NSString_1", "Duplicate",
                                                 DFSizeHelper.getFileSizeStringBySize(Double(fileItem.fileSize)),
                                                 UInt(pathArray.count), dotString())
                        showDelegate?.progressRate(process, progressStr: processString)
                        lastFolderCompareTime = now
                        compareDotNum += 1
                    }
                }

                // Walk up while the parents are equal too.
                while let a = item1, let b = item2, dirContentsEqual(a, b, layer: 0, process: process) {
                    matched1 = a
                    matched2 = b
                    a.equalItem = (a.equalItem ?? []).union([b.filePath])
                    b.equalItem = (b.equalItem ?? []).union([a.filePath])
                    item1 = a.parentItem
                    item2 = b.parentItem
                }
                if matched1 != nil && matched2 != nil {
                    let key = fileItem.filePath
                    var array = tempMatchesDirDict[key] ?? []
                    if !array.contains(where: { $0 === fileItem }) { array.append(fileItem) }
                    if !array.contains(where: { $0 === compareItem }) { array.append(compareItem) }
                    tempMatchesDirDict[key] = array
                    if let index = compareArray.firstIndex(where: { $0 === fileItem }) {
                        compareArray.remove(at: index)
                        j &-= 1
                    }
                    if let index = compareArray.firstIndex(where: { $0 === compareItem }) {
                        compareArray.remove(at: index)
                        j &-= 1
                    }
                    compareItemArray.append(compareItem)
                }
                if stopped { return }
            }
        }

        sendResultToDelegate(tempMatchesDirDict, fileSize: uintFileSize)
        for items in tempMatchesDirDict.values {
            duplicateDirArray.append(contentsOf: items)
        }
    }

    /// Port of `-searchDuplicateFiles`.
    private func searchDuplicateFiles() {
        let fileKeys = Array(matchesFileSize.keys)
        let dirKeys = Array(matchesDirSize.keys)
        let keyCount = fileKeys.count
        let keyDirCount = dirKeys.count

        // Folders first.
        for (i, key) in dirKeys.enumerated() {
            if stopped { break }
            guard let array = matchesDirSize[key], array.count >= 2 else { continue }
            guard let showDelegate else {
                stoppedFlag = true
                return
            }
            let rate = Float(i + 1) / Float(keyCount + keyDirCount) * DFFolderCalculateProgress
            let sizeKey = String(key.dropFirst(DFBundlePrefix.count))
            let longSizeKey = Int64(sizeKey) ?? 0
            var progressStr: String?
            if longSizeKey * Int64(array.count) > 1024 * 1024 * 100 {
                progressStr = KXLF("KXDuplicateFiles_searchDuplicateFiles_NSString_1", "Duplicate",
                                   DFSizeHelper.getFileSizeStringBySize(Double(longSizeKey * Int64(array.count))))
            }
            let process = DFMaxSearchProgress + rate
            stoppedFlag = showDelegate.progressRate(process, progressStr: progressStr)
            bundleCompare(array, fileSize: sizeKey, process: process)
        }

        // Then files.
        for (i, key) in fileKeys.enumerated() {
            if stopped { break }
            guard let array = matchesFileSize[key], array.count >= 2 else { continue }
            guard let showDelegate else {
                stoppedFlag = true
                return
            }
            let rate = Float(i + 1 + keyDirCount) / Float(keyCount + keyDirCount)
                * (1.0 - DFMaxSearchProgress - DFFolderCalculateProgress)
            let process = DFMaxSearchProgress + rate + DFFolderCalculateProgress
            stoppedFlag = showDelegate.progressRate(process, progressStr: "")
            let resultArray = hashCompare(array, dirType: false, process: process)
            addDuplicateFileToResult(resultArray, fileSize: key)
        }

        showDelegate?.duplicateFileSearchEnd()
        duplicateDirArray = []
        matchesFileSize = [:]
        matchesDirSize = [:]
    }
}

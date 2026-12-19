// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

// Spotlight (mdfind) lists
// files larger than 50 MiB under the home folder, then each candidate is checked and kept
// when it is at least 50 MB and the user can delete it.

/// Port of KXBigFileItem (file found by the scan manager).
final class BFBigFileItem {
    var fileSize: UInt64 = 0
    var isDir = false
    var filePath = ""
    weak var parentItem: BFBigFileItem?
    private(set) var childrenItemArray: [BFBigFileItem] = []

    func addChildrenItem(_ item: BFBigFileItem) { childrenItemArray.append(item) }
}

/// Port of KXBigFileScanManagerDelegate.
/// Called on background queues, so conformers must be `Sendable`.
protocol BFBigFileScanManagerDelegate: AnyObject, Sendable {
    /// Returns true when the scan should stop.
    func scanFileItemProgress(_ item: BFBigFileItem?, progress value: CGFloat, scanPath path: String?) -> Bool
    func scanFileItemDidEnd(_ userCancel: Bool)
}

/// Port of KXBigFileScanManager.
final class BFBigFileScanManager {
    static let maxSearchProgress: CGFloat = 1.0

    private let excludeArray: [String]

    init() {
        let home = String.getUserHomePath()
        excludeArray = ["\(home)/Library/", "\(home)/.Trash/", "/Library/"]
    }

    func protectedFolderArray() -> [String] { excludeArray }

    static func systemProtectPath() -> [String] {
        [("~/Library/" as NSString).expandingTildeInPath, "/Library", "/System", "/Applications", "/bin", "/cores",
         "/sbin", "/usr", "~/.Trash/", ("~/.Trash/" as NSString).expandingTildeInPath]
    }

    func listPathContent(_ paths: [String], excludeArray extensions: [String], delegate: BFBigFileScanManagerDelegate?) {
        // Drop paths contained in another selected path.
        var uniquePaths: [String] = []
        for path in paths {
            let contained = paths.contains { compare in
                compare != path && compare.count < path.count
                    && (path as NSString).deletingLastPathComponent.hasPrefix(compare)
            }
            if !contained { uniquePaths.append(path) }
        }
        let pathArray = uniquePaths
        let excludeFolders = excludeArray
        DispatchQueue.global().async { [weak delegate] in
            var resultPathArray: [String] = []
            var cancelScan = false
            let home = String.getUserHomePath()
            for path in pathArray {
                let output = KXShellExcuteHelper.executeLaunchPath("/usr/bin/mdfind",
                                                                   arguments: ["-onlyin", path, "kMDItemFSSize > 52428800"])
                let mdfindArr = (output ?? "").components(separatedBy: "\n")
                resultPathArray.append(path)
                for contentPath in mdfindArr {
                    autoreleasepool {
                        guard !contentPath.isEmpty, contentPath != home else { return }
                        // System folders.
                        if excludeFolders.contains(where: { contentPath.contains($0) }) { return }
                        // Excluded extensions.
                        if !extensions.isEmpty, extensions.contains((contentPath as NSString).pathExtension) { return }
                        let url = URL(fileURLWithPath: contentPath)
                        let values = try? url.resourceValues(forKeys: [.isAliasFileKey, .isDirectoryKey, .isPackageKey, .isHiddenKey])
                        // Aliases and hidden items.
                        if values?.isAliasFile == true { return }
                        if values?.isHidden == true { return }
                        if values?.isDirectory != true || values?.isPackage == true {
                            resultPathArray.append(contentPath)
                        }
                        if let delegate {
                            cancelScan = delegate.scanFileItemProgress(nil, progress: 0, scanPath: contentPath)
                        }
                    }
                    if cancelScan { break }
                }
                if cancelScan { break }
            }

            // mdfind may return a package and its files: drop direct children of other results.
            let resultSet = Set(resultPathArray)
            var duplicates = Set<String>()
            for cmpPath in resultPathArray where resultSet.contains((cmpPath as NSString).deletingLastPathComponent) {
                duplicates.insert(cmpPath)
            }
            if !duplicates.isEmpty {
                resultPathArray.removeAll { duplicates.contains($0) }
            }

            if cancelScan {
                delegate?.scanFileItemDidEnd(true)
                return
            }
            _ = delegate?.scanFileItemProgress(nil, progress: 0.5 * Self.maxSearchProgress, scanPath: nil)

            var n = 0
            let total = max(resultPathArray.count, 1)
            for resultPath in resultPathArray {
                var fileStat = stat()
                guard lstat(resultPath, &fileStat) == 0 else { continue }
                let item = BFBigFileItem()
                item.filePath = resultPath
                if (fileStat.st_mode & S_IFDIR) == 0 {
                    item.isDir = false
                    item.fileSize = UInt64(max(fileStat.st_size, 0))
                    n += 1
                } else {
                    item.isDir = true
                }
                if let delegate {
                    let progress = (0.5 + CGFloat(n) / CGFloat(total) * 0.5) * Self.maxSearchProgress
                    cancelScan = delegate.scanFileItemProgress(item, progress: progress, scanPath: item.filePath)
                    if cancelScan { break }
                }
            }
            delegate?.scanFileItemDidEnd(cancelScan)
        }
    }

    /// Port of `+caluactionSize:` (KXFileAttributesTool, non disk mode): Spotlight physical
    /// size first, then a 10 s bounded enumeration.
    static func caluactionSize(_ path: String) -> UInt64 {
        guard FileManager.default.fileExists(atPath: path) else { return 0 }
        var fileStat = stat()
        guard lstat(path, &fileStat) == 0 else { return 0 }
        if (fileStat.st_mode & S_IFMT) != S_IFDIR { return UInt64(max(fileStat.st_size, 0)) }
        if let item = NSMetadataItem(url: URL(fileURLWithPath: path)),
           let size = (item.value(forAttribute: "kMDItemPhysicalSize") as? NSNumber)?.uint64Value, size > 0 {
            return size
        }
        let deadline = Date().addingTimeInterval(10)
        var total: UInt64 = 0
        guard let enumerator = FileManager.default.enumerator(at: URL(fileURLWithPath: path), includingPropertiesForKeys: nil,
                                                              options: [], errorHandler: nil) else { return 0 }
        for case let url as URL in enumerator {
            var st = stat()
            guard lstat(url.path, &st) == 0 else { continue }
            total += UInt64(max(st.st_size, 0))
            if Date() > deadline { break }
        }
        return total
    }
}

/// Port of KXLargeOldScannerDelegate.
protocol BFLargeOldScannerDelegate: AnyObject {
    /// Returns true when the scan should stop.
    @discardableResult func progressRate(_ value: Float, path: String?) -> Bool
    func largeOldFileSearchEnd()
}

/// Port of KXLargeOldItem.
final class BFLargeOldItem {
    let filePath: String
    let fileSize: UInt64
    let isDir: Bool
    let lastAccessTime: TimeInterval

    init?(fileItem: BFBigFileItem) {
        var output = stat()
        guard lstat(fileItem.filePath, &output) == 0 else { return nil }
        filePath = fileItem.filePath
        fileSize = fileItem.fileSize
        isDir = fileItem.isDir
        lastAccessTime = TimeInterval(output.st_mtimespec.tv_sec)
    }
}

/// Port of KXLargeOldScanner.
/// `@unchecked Sendable`: called back from the scan queue; its state is a cancel flag and the results handed to the manager.
final class BFLargeOldScanner: BFBigFileScanManagerDelegate, @unchecked Sendable {
    private static let defaultLargeSize: UInt64 = 50 * 1000 * 1000

    private weak var delegate: BFLargeOldScannerDelegate?
    private let lock = NSLock()
    private var contentArray: [BFLargeOldItem] = []
    private var scanManager: BFBigFileScanManager?
    private let excludeExtensionArray = ["photolibrary", "photoslibrary", "app", "framework"]
    private var isStop = false

    func start(_ scanDelegate: BFLargeOldScannerDelegate, path: String, excludeArray: [String]?) {
        isStop = false
        delegate = scanDelegate
        lock.lock(); contentArray = []; lock.unlock()
        let manager = BFBigFileScanManager()
        scanManager = manager
        manager.listPathContent([path], excludeArray: excludeExtensionArray, delegate: self)
    }

    func stopScan() { isStop = true }

    /// Port of `-resultWithType:fileSize:` (the original returns everything that was found).
    func result() -> [BFLargeOldItem] {
        lock.lock(); defer { lock.unlock() }
        return contentArray
    }

    private func checkCanRemove(_ path: String) -> Bool {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: path, isDirectory: &isDir) else { return false }
        // Skip read-only folders.
        if isDir.boolValue && !fm.isWritableFile(atPath: path) { return false }
        return fm.isDeletableFile(atPath: path)
    }

    func scanFileItemProgress(_ item: BFBigFileItem?, progress value: CGFloat, scanPath path: String?) -> Bool {
        delegate?.progressRate(Float(value), path: path)
        guard let item else { return isStop }
        guard checkCanRemove(item.filePath) else { return isStop }
        if item.isDir {
            if excludeExtensionArray.contains((item.filePath as NSString).pathExtension) { return false }
            let isPackage = (try? URL(fileURLWithPath: item.filePath).resourceValues(forKeys: [.isPackageKey]))?.isPackage ?? false
            if isPackage {
                item.fileSize = BFBigFileScanManager.caluactionSize(item.filePath)
            }
        }
        if item.fileSize >= Self.defaultLargeSize, let largeOldItem = BFLargeOldItem(fileItem: item) {
            lock.lock(); contentArray.append(largeOldItem); lock.unlock()
        }
        return isStop
    }

    func scanFileItemDidEnd(_ userCancel: Bool) {
        guard let delegate else { return }
        delegate.progressRate(1, path: nil)
        delegate.largeOldFileSearchEnd()
    }
}

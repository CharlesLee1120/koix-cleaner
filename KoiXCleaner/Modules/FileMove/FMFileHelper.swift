// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Shared across GCD queues by design (as in the original); not checked by the compiler.
final class FMFileHelper: @unchecked Sendable {
    typealias MoveProgressHandler = @Sendable (Int64) -> Void

    static let defaultHelper = FMFileHelper()

    private let queue = DispatchQueue(label: "org.koix.cleaner.fileMoveHelper")
    private var timer: Timer?
    private var targetFileSize: Int64 = 0
    private var targetFilePath: String?
    private var moveProgressHandler: MoveProgressHandler?

    /// A non-conflicting name such as xx(1).xx.
    static func legalFilePath(_ originFilePath: String) -> String {
        var i = 1
        var resultPath = originFilePath // .../KoiX Cleaner_文件搬家/1.mp4
        let origin = originFilePath as NSString
        while fileExists(atPath: resultPath) {
            let lastPathComponent = origin.lastPathComponent as NSString // 1.mp4
            let pathExtension = origin.pathExtension // mp4
            let fileName: String
            if !pathExtension.isEmpty {
                fileName = "\(lastPathComponent.deletingPathExtension)(\(i)).\(pathExtension)" // 1(1).mp4
            } else {
                fileName = "\(lastPathComponent.deletingPathExtension)(\(i))" // 1(1)
            }
            resultPath = (origin.deletingLastPathComponent as NSString).appendingPathComponent(fileName)
            i += 1
        }
        return resultPath
    }

    static func fileExists(atPath path: String) -> Bool {
        FileManager.default.fileExists(atPath: path)
    }

    static func fileExists(atPath path: String, isDirectory: inout Bool) -> Bool {
        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: path, isDirectory: &isDir)
        isDirectory = isDir.boolValue
        return exists
    }

    private static func directory(atPath path: String) -> String {
        (path as NSString).deletingLastPathComponent
    }

    /// Number of files under `path` (recursive, hidden files included), via /usr/bin/find.
    static func fileCount(atPath path: String) -> Int {
        guard let list = KXShellExcuteHelper.executeLaunchPath("/usr/bin/find", arguments: [path, "-type", "f"]),
              !list.isEmpty else { return 0 }
        return list.components(separatedBy: "\n").filter { !$0.isEmpty }.count
    }

    /// Whether `path` is a directory with no (non-hidden, if `filterHiddenItem`) files at any depth.
    static func isEmptyDirectory(_ path: String, filterHiddenItem: Bool, isDirectory: inout Bool) -> Bool {
        guard fileExists(atPath: path, isDirectory: &isDirectory) else { return false }
        guard isDirectory else { return false }
        var dirArray = [path]
        while !dirArray.isEmpty {
            let dirPath = dirArray.removeFirst()
            let paths = (try? FileManager.default.contentsOfDirectory(atPath: dirPath)) ?? []
            for name in paths {
                let tempPath = (dirPath as NSString).appendingPathComponent(name)
                var isTempDirectory = false
                if fileExists(atPath: tempPath, isDirectory: &isTempDirectory) && isTempDirectory {
                    dirArray.append(tempPath)
                } else if filterHiddenItem && isHiddenItem(tempPath) {
                    // hidden file, ignored
                } else {
                    return false
                }
            }
        }
        return true
    }

    static func size(forFilePath filePath: String) -> Int64 {
        var isDirectory = false
        guard fileExists(atPath: filePath, isDirectory: &isDirectory) else { return 0 }
        return size(forFilePath: filePath, isDirectory: isDirectory)
    }

    static func size(forFilePath filePath: String, isDirectory: Bool) -> Int64 {
        if isDirectory {
            return Int64(clamping: calculateSize(filePath, diskMode: true))
        }
        let attributes = try? FileManager.default.attributesOfItem(atPath: filePath)
        return (attributes?[.size] as? NSNumber)?.int64Value ?? 0
    }

    // MARK: - KXFileAttributesTool

    /// Port of +[KXFileAttributesTool isHiddenItemForPath:].
    static func isHiddenItem(_ path: String) -> Bool {
        if (path as NSString).lastPathComponent.hasPrefix(".") { return true }
        var st = stat()
        guard stat(path, &st) == 0 else { return false }
        return (st.st_flags & UInt32(UF_HIDDEN)) != 0
    }

    /// Port of +[KXFileAttributesTool caluactionSize:diskMode:]: Spotlight size for folders,
    /// falling back to a (10 s bounded) enumeration; allocated blocks in disk mode.
    static func calculateSize(_ path: String, diskMode: Bool) -> UInt64 {
        guard !path.isEmpty, FileManager.default.fileExists(atPath: path) else { return 0 }
        var st = stat()
        guard lstat(path, &st) == 0 else { return 0 }
        if (st.st_mode & S_IFMT) == S_IFDIR {
            var size: UInt64 = 0
            if let item = NSMetadataItem(url: URL(fileURLWithPath: path)),
               let value = item.value(forAttribute: "kMDItemPhysicalSize") as? NSNumber {
                size = value.uint64Value
            }
            if size == 0 {
                size = fastFolderSize(path, diskMode: diskMode)
            }
            return size
        }
        if diskMode && st.st_blocks != 0 {
            return UInt64(st.st_blocks) * 512
        }
        return UInt64(max(st.st_size, 0))
    }

    private static func fastFolderSize(_ path: String, diskMode: Bool) -> UInt64 {
        let deadline = Date().addingTimeInterval(10)
        guard let enumerator = FileManager.default.enumerator(at: URL(fileURLWithPath: path),
                                                              includingPropertiesForKeys: nil,
                                                              options: [], errorHandler: nil) else { return 0 }
        var total: UInt64 = 0
        var count = 0
        for case let url as URL in enumerator {
            var st = stat()
            if lstat(url.path, &st) != 0 { continue }
            let kind = st.st_mode & S_IFMT
            if kind == S_IFLNK || kind == S_IFDIR {
                if !diskMode { total += UInt64(max(st.st_size, 0)) }
                continue
            }
            total += diskMode ? UInt64(st.st_blocks) * 512 : UInt64(max(st.st_size, 0))
            count += 1
            if count % 100 == 0, Date() > deadline { break }
        }
        return total
    }

    // MARK: - Move

    /// Moves a file or folder, reporting the copied size about once a second.
    /// As in the original, a DEBUG build copies instead of moving so tests can be repeated.
    @discardableResult
    func moveItem(atPath path: String, toPath: String, error outError: inout Error?,
                  moveProgressHandler: MoveProgressHandler?) -> Bool {
        var isDirectory = false
        guard FMFileHelper.fileExists(atPath: path, isDirectory: &isDirectory) else {
            outError = NSError(domain: NSCocoaErrorDomain, code: NSFileNoSuchFileError)
            return false
        }
        let toDirPath = FMFileHelper.directory(atPath: toPath)
        if !FMFileHelper.fileExists(atPath: toDirPath) {
            do {
                try FileManager.default.createDirectory(atPath: toDirPath, withIntermediateDirectories: true)
            } catch {
                outError = error
                return false
            }
        }
        var destination = toPath
        if FMFileHelper.fileExists(atPath: destination) {
            destination = FMFileHelper.legalFilePath(destination)
        }

        queue.async { [destination, isDirectory] in
            self.targetFilePath = destination
            self.moveProgressHandler = moveProgressHandler
            self.targetFileSize = FMFileHelper.size(forFilePath: path, isDirectory: isDirectory)
        }
        DispatchQueue.main.async {
            self.timer?.invalidate()
            let timer = Timer(timeInterval: 1, repeats: true) { _ in self.checkFileSize() }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
            timer.fire()
        }

        var isSuccess = true
        do {
            #if DEBUG
            try FileManager.default.copyItem(atPath: path, toPath: destination)
            #else
            try FileManager.default.moveItem(atPath: path, toPath: destination)
            #endif
        } catch {
            outError = error
            isSuccess = false
        }

        queue.async {
            self.targetFileSize = 0
            self.targetFilePath = nil
            self.moveProgressHandler = nil
        }
        DispatchQueue.main.async {
            self.timer?.invalidate()
            self.timer = nil
        }
        return isSuccess
    }

    private func checkFileSize() {
        queue.async {
            guard let target = self.targetFilePath else { return }
            let size = FMFileHelper.size(forFilePath: target)
            self.moveProgressHandler?(size)
        }
    }
}

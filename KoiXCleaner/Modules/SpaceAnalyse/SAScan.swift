// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import Darwin

// MARK: - KXThemeManager

enum SAThemeManager {
    /// Port of `+cureentTheme`: YES (dark) / NO (light).
    @MainActor static func cureentTheme() -> Bool {
        NSApp.effectiveAppearance.kxIsDark
    }

    /// Port of `+isHiddenItemForPath:`.
    static func isHiddenItemForPath(_ path: String) -> Bool {
        if (path as NSString).lastPathComponent.hasPrefix(".") { return true }
        let values = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.isHiddenKey])
        return values?.isHidden ?? false
    }
}

/// Port of the size text used across the module (1000-based, two decimals).
func SAChangeSizeStr(_ text: Int64) -> String {
    if text < 1_000_000 {
        return String(format: "%0.2fKB", Float(Double(text) / 1000.0))
    } else if text < 1_000_000_000 {
        return String(format: "%0.2fMB", Float(Double(text) / 1_000_000.0))
    }
    return String(format: "%0.2fGB", Float(Double(text) / 1_000_000_000.0))
}

/// Reveal `path` in Finder (port of `selectFile:inFileViewerRootedAtPath:`).
func SARevealInFinder(_ path: String?) {
    guard let path, !path.isEmpty else { return }
    NSWorkspace.shared.selectFile(path, inFileViewerRootedAtPath: (path as NSString).deletingLastPathComponent)
}

// MARK: - NSFileManager+iCloudHelper (private port)

enum SAICloud {
    static func isICloudFile(_ path: String) -> Bool {
        guard !path.isEmpty else { return false }
        let values = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.isUbiquitousItemKey])
        return values?.isUbiquitousItem ?? false
    }

    static func isICloudFileDownloaded(_ path: String) -> Bool {
        if !isICloudFile(path) { return true }
        guard let values = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]),
              let status = values.ubiquitousItemDownloadingStatus else { return false }
        return status == .current
    }

    /// Port of `kx_safeFileSizeAtPath:` for iCloud items (no download is triggered).
    static func safeFileSize(_ path: String) -> Int64 {
        guard FileManager.default.fileExists(atPath: path) else { return 0 }
        if isICloudFile(path) {
            let values = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.fileSizeKey])
            return Int64(values?.fileSize ?? 0)
        }
        let attrs = try? FileManager.default.attributesOfItem(atPath: path)
        return (attrs?[.size] as? NSNumber)?.int64Value ?? 0
    }
}

// MARK: - KXItem

final class SAItem {
    var childItems: [SAItem] = []
    weak var parentDirectory: SAItem?
    var fileName = ""
    var fullPath = ""
    var sizeInBytes: Int64 = 0
    var isDirectory = false
    /// Folders with these extensions are treated as files.
    var specialFileExtensions: Set<String> = []

    init() {}

    init(fullPath: String) {
        self.fullPath = fullPath
    }

    @discardableResult
    func calculateSizeInBytesRecursively() -> Int64 {
        guard isDirectory else { return sizeInBytes }
        var total: Int64 = 0
        for item in childItems {
            total += item.isDirectory ? item.calculateSizeInBytesRecursively() : item.sizeInBytes
        }
        sizeInBytes = total
        let ext = (fullPath as NSString).pathExtension.lowercased()
        if !ext.isEmpty && specialFileExtensions.contains(ext) {
            childItems = []
            isDirectory = false
        }
        return total
    }

    func compareChild() {
        guard isDirectory, !childItems.isEmpty else { return }
        childItems.sort { $0.sizeInBytes > $1.sizeInBytes }
        for item in childItems where item.isDirectory {
            item.compareChild()
        }
    }
}

// MARK: - KXFileScanTask

private let saCmnReturnedAttrs = attrgroup_t(truncatingIfNeeded: 0x8000_0000 as UInt32)
private let saCmnError = attrgroup_t(truncatingIfNeeded: 0x2000_0000 as UInt32)
private let saCmnName = attrgroup_t(truncatingIfNeeded: 0x0000_0001 as UInt32)
private let saCmnObjType = attrgroup_t(truncatingIfNeeded: 0x0000_0008 as UInt32)
private let saFileAllocSize = attrgroup_t(truncatingIfNeeded: 0x0000_0004 as UInt32)

final class SAFileScanTask {
    let dirItem: SAItem
    var skipICloudFiles = false
    var specialFileExtensions: Set<String> = []
    /// Port of `fileScanTaskFinishOneFile:`.
    var finishOneFile: ((Int64) -> Void)?

    private let cancelLock = NSLock()
    private var cancelled = false
    private var isCancel: Bool {
        cancelLock.lock(); defer { cancelLock.unlock() }
        return cancelled
    }

    init(rootDirItem: SAItem) {
        dirItem = rootDirItem
    }

    func cancel() {
        cancelLock.lock()
        cancelled = true
        cancelLock.unlock()
    }

    private func shouldSkipICloudFile(_ path: String) -> Bool {
        guard skipICloudFiles else { return false }
        if SAICloud.isICloudFile(path) {
            return !SAICloud.isICloudFileDownloaded(path)
        }
        return false
    }

    func startTask(_ block: (SAItem) -> Void) {
        autoreleasepool { _startTask(block) }
    }

    private func _startTask(_ block: (SAItem) -> Void) {
        let parentItem = dirItem
        let parentFullPath = parentItem.fullPath
        parentItem.specialFileExtensions = specialFileExtensions
        if parentFullPath.hasSuffix("com.apple.metadata.mdworker") { return }

        var attrList = attrlist()
        attrList.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        attrList.commonattr = saCmnReturnedAttrs | saCmnError | saCmnName | saCmnObjType
        attrList.fileattr = saFileAllocSize

        let dirfd = parentFullPath.withCString { open($0, O_RDONLY, 0) }
        guard dirfd >= 0 else { return }
        defer { close(dirfd) }

        let bufferSize = 10000
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: bufferSize, alignment: 8)
        defer { buffer.deallocate() }
        let parentNS = parentFullPath as NSString

        while !isCancel {
            let retcount = getattrlistbulk(dirfd, &attrList, buffer, bufferSize, 0)
            if retcount <= 0 { break }
            var entryStart = UnsafeRawPointer(buffer)
            for _ in 0..<Int(retcount) {
                let fileItem = SAItem()
                fileItem.parentDirectory = parentItem
                fileItem.specialFileExtensions = specialFileExtensions

                var field = entryStart
                let length = field.loadUnaligned(as: UInt32.self)
                entryStart += Int(length)
                field += MemoryLayout<UInt32>.size
                let returned = field.loadUnaligned(as: attribute_set_t.self)
                field += MemoryLayout<attribute_set_t>.size

                var error: UInt32 = 0
                if returned.commonattr & saCmnError != 0 {
                    error = field.loadUnaligned(as: UInt32.self)
                    field += MemoryLayout<UInt32>.size
                }
                if returned.commonattr & saCmnName != 0 {
                    let nameInfo = field.loadUnaligned(as: attrreference_t.self)
                    let namePtr = (field + Int(nameInfo.attr_dataoffset)).assumingMemoryBound(to: CChar.self)
                    let name = String(cString: namePtr)
                    field += MemoryLayout<attrreference_t>.size
                    fileItem.fileName = name
                    fileItem.fullPath = parentNS.appendingPathComponent(name)
                }
                if error != 0 { continue }

                // Skip iCloud files that are not downloaded, so no sync is triggered.
                if shouldSkipICloudFile(fileItem.fullPath) { continue }

                if returned.commonattr & saCmnObjType != 0 {
                    let objType = field.loadUnaligned(as: fsobj_type_t.self)
                    field += MemoryLayout<fsobj_type_t>.size
                    fileItem.isDirectory = objType == fsobj_type_t(VDIR.rawValue)
                }
                if !fileItem.isDirectory && returned.fileattr & saFileAllocSize != 0 {
                    if SAICloud.isICloudFile(fileItem.fullPath) {
                        // iCloud file: read the size safely, without triggering a download.
                        fileItem.sizeInBytes = SAICloud.safeFileSize(fileItem.fullPath)
                    } else {
                        fileItem.sizeInBytes = Int64(field.loadUnaligned(as: off_t.self))
                    }
                    field += MemoryLayout<off_t>.size
                } else {
                    let ext = (fileItem.fullPath as NSString).pathExtension.lowercased()
                    if !ext.isEmpty && specialFileExtensions.contains(ext) {
                        let metadata = NSMetadataItem(url: URL(fileURLWithPath: fileItem.fullPath))
                        let size = (metadata?.value(forAttribute: NSMetadataItemFSSizeKey) as? NSNumber)?.uint64Value ?? 0
                        fileItem.sizeInBytes = Int64(clamping: size)
                        if fileItem.sizeInBytes > 0 {
                            fileItem.isDirectory = false
                        }
                    }
                }

                parentItem.childItems.append(fileItem)
                if !fileItem.isDirectory && fileItem.fullPath != "/System/Volumes" {
                    finishOneFile?(fileItem.sizeInBytes)
                }
                if fileItem.isDirectory && fileItem.fullPath != "/System/Volumes" && fileItem.fullPath != "/Volumes"
                    && !fileItem.fullPath.contains("/private/tmp/msu-") {
                    block(fileItem)
                }
            }
        }
    }
}

// MARK: - KXFileScanManager

protocol SAFileScanManagerDelegate: AnyObject {
    func progressRate(_ value: Float, progressStr path: String)
    func end()
}

/// Shared across GCD queues by design (as in the original); not checked by the compiler.
final class SAFileScanManager: @unchecked Sendable {
    weak var delegate: SAFileScanManagerDelegate?
    var topItem: SAItem?
    var skipICloudFiles = true
    var specialFileExtensions: Set<String> = ["simruntime", "app", "bundle"]

    private let lock = NSLock()
    private var runningTasks: [SAFileScanTask] = []
    private var taskStack: [SAFileScanTask] = []
    private let scanGroup = DispatchGroup()
    private let concurrentQueue = DispatchQueue(label: "org.koix.cleaner.fileScan", attributes: .concurrent)
    private var timer: Timer?
    private var searchPath = ""
    private var maxConcurrentCount = ProcessInfo.processInfo.processorCount
    private var usedDiskSize: Int64 = 0
    private var hadScanDiskSize: Int64 = 0
    private var cancelled = false

    var isCancel: Bool {
        get { lock.lock(); defer { lock.unlock() }; return cancelled }
        set { lock.lock(); cancelled = newValue; lock.unlock() }
    }

    init() {
        usedDiskSize = SAFileScanManager.allBytes() - SAFileScanManager.allUsableBytes()
    }

    deinit {
        timer?.invalidate()
    }

    static func allUsableBytes() -> Int64 {
        let values = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage ?? 0
    }

    static func allBytes() -> Int64 {
        let values = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeTotalCapacityKey])
        return Int64(values?.volumeTotalCapacity ?? 0)
    }

    private func fileScanTaskFinish(_ size: Int64) {
        lock.lock()
        hadScanDiskSize += size
        lock.unlock()
    }

    private func onTrashScan() {
        lock.lock()
        if usedDiskSize <= hadScanDiskSize { usedDiskSize = hadScanDiskSize }
        let path = searchPath
        let used = usedDiskSize
        let scanned = hadScanDiskSize
        lock.unlock()
        let rate: Float = used != 0 ? Float(Double(scanned) / Double(used)) : 0
        delegate?.progressRate(rate, progressStr: path)
    }

    /// Must run on the main thread.
    private func startProgressTimer() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in self?.onTrashScan() }
        RunLoop.current.add(t, forMode: .common)
        timer = t
        t.fire()
    }

    private func stopProgressTimer() {
        KXMainSync { [weak self] in
            self?.timer?.invalidate()
            self?.timer = nil
        }
    }

    private func initData(_ path: String) {
        lock.lock()
        searchPath = ""
        hadScanDiskSize = 0
        taskStack = []
        runningTasks = []
        cancelled = false
        lock.unlock()
        if maxConcurrentCount == 0 { maxConcurrentCount = 2 }
        DispatchQueue.main.async { [weak self] in self?.startProgressTimer() }
        let item = SAItem(fullPath: path)
        item.isDirectory = true
        topItem = item
        let task = SAFileScanTask(rootDirItem: item)
        lock.lock()
        taskStack.append(task)
        lock.unlock()
    }

    func startWithRootPath(_ path: String) {
        initData(path)
        for _ in 0..<max(maxConcurrentCount, 1) {
            concurrentQueue.async(group: scanGroup) { [self] in loop() }
        }
        scanGroup.notify(queue: concurrentQueue) { [self] in
            stopProgressTimer()
            // The end callback stays on the scan queue: the controller computes the
            // whole tree's sizes on the calling thread.
            lock.lock()
            let path = searchPath
            lock.unlock()
            let strongDelegate = delegate
            strongDelegate?.progressRate(1, progressStr: path)
            strongDelegate?.progressRate(1, progressStr: path)
            strongDelegate?.end()
        }
    }

    func cancel() {
        stopProgressTimer()
        DispatchQueue.global().async { [self] in
            lock.lock()
            cancelled = true
            for task in runningTasks { task.cancel() }
            taskStack.removeAll()
            lock.unlock()
        }
    }

    private func loop() {
        while true {
            let shouldBreak: Bool = autoreleasepool {
                lock.lock()
                if cancelled {
                    lock.unlock()
                    return true
                }
                if taskStack.isEmpty && runningTasks.isEmpty {
                    lock.unlock()
                    return true
                }
                guard let task = taskStack.popLast() else {
                    lock.unlock()
                    usleep(1000)
                    return false
                }
                task.skipICloudFiles = skipICloudFiles
                task.specialFileExtensions = specialFileExtensions
                task.finishOneFile = { [weak self] size in self?.fileScanTaskFinish(size) }
                searchPath = task.dirItem.fullPath
                runningTasks.append(task)
                lock.unlock()

                var added: [SAFileScanTask] = []
                task.startTask { item in
                    added.append(SAFileScanTask(rootDirItem: item))
                }

                lock.lock()
                if !cancelled && !added.isEmpty {
                    taskStack.append(contentsOf: added)
                }
                runningTasks.removeAll { $0 === task }
                lock.unlock()
                return false
            }
            if shouldBreak { break }
        }
    }
}

/// Run on the main thread and wait (immediately if already there).
private func KXMainSync(_ block: () -> Void) {
    if Thread.isMainThread { block() } else { DispatchQueue.main.sync(execute: block) }
}

// MARK: - KXSpaceModel / KXSpaceModelManager

final class SASpaceModel {
    var topItem: SAItem?
    var currentItem: SAItem?
    var currentItems: [SAItem] = []
    var currentChildItms: [SAItem] = []
    var remindItems: [SAItem] = []
}

/// Shared across GCD queues by design (as in the original); not checked by the compiler.
final class SASpaceModelManager: @unchecked Sendable {
    static let shared = SASpaceModelManager()
    static let needCleanNotification = Notification.Name("org.koix.cleaner.spaceResultNeedClean")

    var itemModel = SASpaceModel()
    var itemModelOne = SASpaceModel()
    var itemModelTwo = SASpaceModel()
    var itemModelThree = SASpaceModel()

    private init() {
        NotificationCenter.default.addObserver(forName: SASpaceModelManager.needCleanNotification, object: nil,
                                               queue: nil) { [weak self] _ in self?.needClean() }
    }

    func itemModelNeedInit() {
        itemModel = SASpaceModel()
        itemModelOne = SASpaceModel()
        itemModelTwo = SASpaceModel()
        itemModelThree = SASpaceModel()
    }

    /// Releases the scan tree shortly after the result page goes away.
    private func needClean() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            self?.itemModelNeedInit()
        }
    }
}

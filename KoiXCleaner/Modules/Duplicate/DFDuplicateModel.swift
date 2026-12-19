// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of SizeHelper (1000-based, two decimals).
enum DFSizeHelper {
    static func getFileSizeStringBySize(_ fileSize: Double) -> String {
        let k = 1000.0
        if fileSize < 0 { return "unknown size" }
        if fileSize < k * k { return String(format: "%.2f KB", fileSize / k) }
        if fileSize < k * k * k { return String(format: "%.2f MB", fileSize / (k * k)) }
        if fileSize < k * k * k * k { return String(format: "%.2f GB", fileSize / (k * k * k)) }
        return "too large size"
    }
}

/// Port of KXDuplicateFile (one copy).
/// `@unchecked Sendable`: created by the scanner and handed to the main thread / the remove queue one owner at a time; not compiler-checked.
final class DFDuplicateFile: NSObject, @unchecked Sendable {
    var filePath = ""
    var modifyTime: TimeInterval = 0
    var createTime: TimeInterval = 0
    var fileSize: UInt64 = 0
    var selected = false
    var canRemove = false
    /// On an external disk.
    var externalStorage = false
}

/// Port of KXDuplicateBatch (a group of identical copies).
final class DFDuplicateBatch: NSObject {
    var fileName = ""
    var iconImage: NSImage?
    /// Size of one copy.
    var fileSize: UInt64 = 0
    var fileType: KXFileTypeEnum = .other
    /// Used for select all / none; set by clicks, not computed.
    var selectState: NSControl.StateValue = .off
    var canRemove = false
    private(set) var subItems: [DFDuplicateFile] = []

    func addSubItem(_ item: DFDuplicateFile) { subItems.append(item) }

    func removeSubItems(_ items: [DFDuplicateFile]) {
        subItems.removeAll { item in items.contains { $0 === item } }
    }
}

/// Port of KXDuplicateItemManagerDelegate.
protocol DFItemManagerDelegate: AnyObject {
    func cleanDuplicateItemBegin()
    func cleanDuplicateItem(_ path: String, currentIndex index: Int, totalItemCounts total: Int)
    func cleanDuplicateItemEnd(_ cleanSize: UInt64)
}

/// Port of KXDuplicateItemManager: scan results, smart selection and removal to the Trash.
/// `@unchecked Sendable`: `resultItemArray` is guarded by `lock`; the clean flags are plain flags (as in the original).
final class DFItemManager: @unchecked Sendable {
    weak var delegate: DFItemManagerDelegate?
    private(set) var isCleaning = false
    private var isCleaningCanceled = false
    private let lock = NSLock()
    private var resultItemArray: [DFDuplicateBatch] = []

    /// External disks start with /Volumes.
    private static let externalStoragePathPrefix = "/volumes"

    func removeAllResult() {
        lock.lock(); resultItemArray.removeAll(); lock.unlock()
    }

    private func attributes(_ path: String) -> [FileAttributeKey: Any] {
        (try? FileManager.default.attributesOfItem(atPath: path)) ?? [:]
    }

    func addDuplicateItem(_ pathArray: [String], fileSize size: UInt64) {
        guard let filePath = pathArray.first else { return }
        let item = DFDuplicateBatch()
        item.fileName = FileManager.default.displayName(atPath: filePath)
        item.fileSize = size
        item.fileType = KXFileClassification.fileExtensionType(filePath)
        let icon = NSWorkspace.shared.icon(forFile: filePath)
        icon.size = NSSize(width: 32, height: 32)
        item.iconImage = icon
        item.canRemove = false
        for path in pathArray {
            let subItem = DFDuplicateFile()
            subItem.filePath = path
            subItem.fileSize = size
            let attr = attributes(path)
            subItem.modifyTime = (attr[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
            subItem.createTime = (attr[.creationDate] as? Date)?.timeIntervalSince1970 ?? 0
            subItem.canRemove = DFFileCheckCanRemove(path)
            if subItem.canRemove { item.canRemove = true }
            subItem.externalStorage = path.lowercased().hasPrefix(Self.externalStoragePathPrefix)
            item.addSubItem(subItem)
        }
        lock.lock(); resultItemArray.append(item); lock.unlock()
    }

    /// Groups whose type is inside `type`, biggest total first.
    func duplicateArrayWithType(_ type: KXFileTypeEnum) -> [DFDuplicateBatch] {
        lock.lock()
        let items = resultItemArray
        lock.unlock()
        var retArray: [DFDuplicateBatch] = []
        for item in items where type.isSuperset(of: item.fileType) {
            let itemSize = item.fileSize &* UInt64(item.subItems.count)
            var insertIndex = 0
            for item2 in retArray {
                if item2.fileSize &* UInt64(item2.subItems.count) > itemSize {
                    insertIndex += 1
                } else {
                    break
                }
            }
            retArray.insert(item, at: insertIndex)
        }
        return retArray
    }

    func duplicateResultSize() -> UInt64 {
        lock.lock(); defer { lock.unlock() }
        return resultItemArray.reduce(UInt64(0)) { $0 + $1.fileSize * UInt64($1.subItems.count) }
    }

    // MARK: smart selection

    private static func compareDuplicateFileTime(_ subItems: [DFDuplicateFile], time compareTime: TimeInterval,
                                                 modify: Bool) -> [DFDuplicateFile] {
        subItems.filter { (modify ? $0.modifyTime : $0.createTime) >= compareTime }
    }

    private static func assertRegex(_ regexString: String, matchStr str: String) -> Bool {
        NSPredicate(format: "SELF MATCHES %@", regexString).evaluate(with: str)
    }

    /// Port of `+autoSelectedResult:`: keeps one copy per group (the one without a copy-like
    /// name, else the newest one) and selects the others.
    @discardableResult
    static func autoSelectedResult(_ itemArray: [DFDuplicateBatch]) -> Int {
        var retSelectedCount = 0
        for dupBatch in itemArray {
            let subItems = dupBatch.subItems
            if subItems.isEmpty { continue }
            subItems.forEach { $0.selected = false }

            // Names with "Copy", "副本" or a " 2" style suffix.
            var copyFilesArray: [DFDuplicateFile] = []
            for dupFile in subItems {
                let fileName = ((dupFile.filePath as NSString).lastPathComponent as NSString).deletingPathExtension
                if assertRegex(".+\\s[0-9]\\d*", matchStr: fileName) || fileName.hasSuffix("的副本")
                    || fileName.hasSuffix(" Copy") || fileName.hasSuffix(" copy") {
                    copyFilesArray.append(dupFile)
                }
            }
            let isCopy: (DFDuplicateFile) -> Bool = { file in copyFilesArray.contains { $0 === file } }

            var unSelectedArray: [DFDuplicateFile] = []
            if copyFilesArray.count == subItems.count - 1 {
                // Only one name is not a copy: keep it.
                unSelectedArray = subItems.filter { !isCopy($0) }
            } else {
                // Otherwise keep the newest among the non-copies (or among all when all are copies).
                let leaveArray = copyFilesArray.count == subItems.count ? copyFilesArray : subItems.filter { !isCopy($0) }
                var newestModifyTime: TimeInterval = -1
                var newestCreateTime: TimeInterval = -1
                for subItem in leaveArray {
                    if newestModifyTime < subItem.modifyTime || newestModifyTime < 0 { newestModifyTime = subItem.modifyTime }
                    if newestCreateTime < subItem.createTime || newestCreateTime < 0 { newestCreateTime = subItem.createTime }
                }
                let newestModifyArray = compareDuplicateFileTime(leaveArray, time: newestModifyTime, modify: true)
                let newestCreateArray = compareDuplicateFileTime(leaveArray, time: newestCreateTime, modify: false)
                var fitObj = newestModifyArray.first { file in newestCreateArray.contains { $0 === file } }
                if fitObj == nil {
                    // No overlap: among the newest modified, the one with the oldest creation time.
                    for loopFile in newestModifyArray where fitObj == nil || fitObj!.createTime > loopFile.createTime {
                        fitObj = loopFile
                    }
                }
                if let fitObj { unSelectedArray = [fitObj] }
            }
            if unSelectedArray.isEmpty { unSelectedArray = [subItems[0]] }
            for file in subItems where !unSelectedArray.contains(where: { $0 === file }) {
                file.selected = true
            }
            retSelectedCount += unSelectedArray.count
        }
        return retSelectedCount
    }

    // MARK: remove

    func cancelCleaning() { isCleaningCanceled = true }

    /// Port of `-removeDuplicateItem:toTrash:`. Selected copies always go to the Trash.
    func removeDuplicateItem(_ itemArray: [DFDuplicateBatch]) {
        isCleaningCanceled = false
        isCleaning = true
        delegate?.cleanDuplicateItemBegin()

        var needRemoveArray: [DFDuplicateFile] = []
        var removeBatches: [DFDuplicateBatch] = []
        for item in itemArray {
            let selected = item.subItems.filter { $0.selected }
            if selected.isEmpty { continue }
            // When (almost) every copy goes, drop the whole group.
            if selected.count >= item.subItems.count - 1 {
                removeBatches.append(item)
            } else {
                item.removeSubItems(selected)
            }
            needRemoveArray.append(contentsOf: selected)
        }
        lock.lock()
        resultItemArray.removeAll { batch in removeBatches.contains { $0 === batch } }
        lock.unlock()

        let removeQueue = DispatchQueue(label: "remove.duplicate.item")
        let group = DispatchGroup()
        // Only touched on the serial removeQueue, then read in group.notify after it drains.
        nonisolated(unsafe) var removeSize: UInt64 = 0
        let total = needRemoveArray.count
        for (index, needRemoveItem) in needRemoveArray.enumerated() {
            removeQueue.async(group: group) { [weak self] in
                guard let self, !self.isCleaningCanceled else { return }
                let path = needRemoveItem.filePath
                guard FileManager.default.fileExists(atPath: path) else { return }
                do {
                    try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)
                } catch {
                    NSLog("Duplicate: move to Trash failed %@: %@", path, error.localizedDescription)
                }
                removeSize += needRemoveItem.fileSize
                self.delegate?.cleanDuplicateItem(path, currentIndex: index, totalItemCounts: total)
            }
        }
        group.notify(queue: .main) { [weak self] in
            self?.isCleaning = false
            self?.delegate?.cleanDuplicateItemEnd(removeSize)
        }
    }
}

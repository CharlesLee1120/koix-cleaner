// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

// Keeps the scan result, groups it by size range
// (or kind / access time), and moves the selected files to the Trash.

/// Port of KXAccessTimeEnum.
enum BFAccessTime: Int {
    case any = 0, week, twoWeek, month, twoMonth, threeMonth, sixMonth, year, twoYear
}

/// Port of KXResultOrderEnum.
enum BFResultOrder {
    case size, accessTime, fileName, kind, filePath
}

/// Port of KXLargeOldResultItem.
/// `@unchecked Sendable`: results are created by the scanner and handed to the main thread / the remove queue one owner at a time; not compiler-checked.
final class BFLargeOldResultItem: NSObject, @unchecked Sendable {
    var filePath = ""
    var fileSize: UInt64 = 0
    var iconImage: NSImage?
    var lastAccessTime: TimeInterval = 0
    var isSelected = false
    var fileType: KXFileTypeEnum = .other
}

/// Port of KXLargeOldResultRoot.
final class BFLargeOldResultRoot: NSObject {
    var minSize: UInt64 = 0
    var maxSize: UInt64 = 0
    var totalSize: UInt64 = 0
    var accessTimeEnum: BFAccessTime = .any
    var typeName = ""
    private(set) var subItemArray: [BFLargeOldResultItem] = []

    func addSubItem(_ item: BFLargeOldResultItem) { subItemArray.append(item) }

    func sortedSubItem(_ orderType: BFResultOrder) {
        subItemArray.sort { obj1, obj2 in
            if orderType == .accessTime { return obj1.lastAccessTime < obj2.lastAccessTime }
            return obj1.fileSize > obj2.fileSize
        }
    }
}

/// Port of KXLargeOldManager (singleton released by `destroyManager()` when the window closes).
/// `@unchecked Sendable`: `resultArray` is guarded by `lock`; `isStop` is a plain cancel flag (as in the original).
final class BFLargeOldManager: @unchecked Sendable {
    private nonisolated(unsafe) static var instance: BFLargeOldManager?
    private static let instanceLock = NSLock()

    static func sharedManager() -> BFLargeOldManager {
        instanceLock.lock(); defer { instanceLock.unlock() }
        if let instance { return instance }
        let created = BFLargeOldManager()
        instance = created
        return created
    }

    static func destroyManager() {
        instanceLock.lock(); defer { instanceLock.unlock() }
        instance = nil
    }

    private static let k50MB: UInt64 = 50 * 1000 * 1000
    private static let k100MB: UInt64 = 2 * k50MB
    private static let k500MB: UInt64 = 5 * k100MB
    private static let k1GB: UInt64 = 10 * k100MB

    private let lock = NSLock()
    private var resultArray: [BFLargeOldResultItem] = []
    private let sizeArray: [UInt64] = [k50MB, k100MB, k500MB, k1GB]
    private let accessItemArray: [(label: String, value: BFAccessTime)]
    private let typeOrderArray: [String]
    private var isStop = false

    private init() {
        let t = "BigFile"
        accessItemArray = [
            (KXL("KXLargeOldManager_init_1553075107_1", t), .any),
            (KXL("KXLargeOldManager_init_1553075107_2", t), .week),
            (KXL("KXLargeOldManager_init_1553075107_3", t), .twoWeek),
            (KXL("KXLargeOldManager_init_1553075107_4", t), .month),
            (KXL("KXLargeOldManager_init_1553075107_5", t), .twoMonth),
            (KXL("KXLargeOldManager_init_1553075107_6", t), .threeMonth),
            (KXL("KXLargeOldManager_init_1553075107_7", t), .sixMonth),
            (KXL("KXLargeOldManager_init_1553075107_8", t), .year),
            (KXL("KXLargeOldManager_init_1553075107_9", t), .twoYear),
        ]
        typeOrderArray = (10...15).map { KXL("KXLargeOldManager_init_1553075107_\($0)", t) }
    }

    func sizeArrayValues() -> [UInt64] { sizeArray }

    func accessTimeArray() -> [(label: String, value: Int)] {
        var ret = accessItemArray.map { (label: $0.label, value: $0.value.rawValue) }
        ret[0] = (KXL("KXLargeOldManager_accessTimeArray_1553075107_1", "BigFile"), 0)
        return ret
    }

    private func fileSizeName(maxSize: UInt64, minSize: UInt64) -> String {
        let minSizeStr = String.stringFromDiskSize(minSize)
        if maxSize != UInt64.max {
            return KXLF("KXLargeOldManager__fileSizeName_NSString_1", "BigFile", minSizeStr, String.stringFromDiskSize(maxSize))
        }
        return KXLF("KXLargeOldManager__fileSizeName_NSString_2", "BigFile", minSizeStr)
    }

    private func accessTimeEnum(_ item: BFLargeOldResultItem) -> BFAccessTime {
        let calendar = Calendar.current
        let from = calendar.startOfDay(for: Date(timeIntervalSince1970: item.lastAccessTime))
        let to = calendar.startOfDay(for: Date())
        let c = calendar.dateComponents([.year, .month, .weekOfMonth], from: from, to: to)
        let year = c.year ?? 0, month = c.month ?? 0, week = c.weekOfMonth ?? 0
        if year >= 2 { return .twoYear }
        if year == 1 { return .year }
        if month >= 6 { return .sixMonth }
        if month >= 3 { return .threeMonth }
        if month == 2 { return .twoMonth }
        if month == 1 { return .month }
        if week >= 2 { return .twoWeek }
        if week == 1 { return .week }
        return .any
    }

    private func fileExtensionName(_ filePath: String) -> String {
        let type = KXFileClassification.fileExtensionType(filePath)
        let t = "BigFile"
        if type == .music { return KXL("KXLargeOldManager__fileExtensionName_1553075107_1", t) }
        if type == .video { return KXL("KXLargeOldManager__fileExtensionName_1553075107_2", t) }
        if type == .document { return KXL("KXLargeOldManager__fileExtensionName_1553075107_3", t) }
        if type == .picture { return KXL("KXLargeOldManager__fileExtensionName_1553075107_4", t) }
        return KXL("KXLargeOldManager__fileExtensionName_1553075107_5", t)
    }

    func addLargeOldItem(_ path: String, fileSize size: UInt64, accessTime: TimeInterval) {
        let item = BFLargeOldResultItem()
        item.filePath = path
        item.fileSize = size
        item.lastAccessTime = accessTime
        let image = NSWorkspace.shared.icon(forFile: path)
        image.size = NSSize(width: 32, height: 32)
        item.iconImage = image
        item.fileType = KXFileClassification.fileExtensionType(path)
        lock.lock(); resultArray.append(item); lock.unlock()
    }

    func resultItemMinAccessTime() -> TimeInterval {
        var ret: TimeInterval = 0
        for item in resultItemArray() {
            ret = ret == 0 ? item.lastAccessTime : min(ret, item.lastAccessTime)
        }
        return ret
    }

    /// Port of `-resultWithFilter:order:block:`. The block receives (display array, all items)
    /// on a background queue. Display entries are `BFLargeOldResultRoot` (or items when ungrouped).
    func resultWithFilter(_ type: KXFileTypeEnum, order orderType: BFResultOrder,
                          block: @escaping @Sendable (_ array: [AnyObject], _ allArray: [BFLargeOldResultItem]) -> Void) {
        let items = resultItemArray()
        DispatchQueue.global().async { [weak self] in
            guard let self else { return }
            var currentResultArray: [BFLargeOldResultItem] = []
            var resultDict: [String: BFLargeOldResultRoot] = [:]
            for item in items where !item.fileType.intersection(type).isEmpty {
                var key: String?
                var minSize: UInt64 = 0
                var maxSize: UInt64 = 0
                var accessTime: BFAccessTime = .any
                switch orderType {
                case .size:
                    for (i, temp) in self.sizeArray.enumerated() {
                        let next = i + 1 < self.sizeArray.count ? self.sizeArray[i + 1] : UInt64.max
                        if item.fileSize >= temp && item.fileSize < next {
                            minSize = temp
                            maxSize = next
                            break
                        }
                    }
                    key = self.fileSizeName(maxSize: maxSize, minSize: minSize)
                case .kind:
                    key = self.fileExtensionName(item.filePath)
                case .accessTime:
                    let timeEnum = self.accessTimeEnum(item)
                    if let entry = self.accessItemArray.first(where: { $0.value == timeEnum }) {
                        key = entry.label
                        accessTime = timeEnum
                    }
                default:
                    break
                }
                if let key {
                    let root: BFLargeOldResultRoot
                    if let existing = resultDict[key] {
                        root = existing
                    } else {
                        root = BFLargeOldResultRoot()
                        root.minSize = minSize
                        root.maxSize = maxSize
                        root.accessTimeEnum = accessTime
                        root.typeName = key
                        resultDict[key] = root
                    }
                    root.totalSize += item.fileSize
                    root.addSubItem(item)
                }
                currentResultArray.append(item)
            }

            var retArray: [AnyObject]
            if !resultDict.isEmpty {
                var roots = Array(resultDict.values)
                roots.sort { obj1, obj2 in
                    switch orderType {
                    case .size: return obj1.minSize > obj2.minSize
                    case .accessTime: return obj1.accessTimeEnum.rawValue > obj2.accessTimeEnum.rawValue
                    case .kind:
                        let i1 = self.typeOrderArray.firstIndex(of: obj1.typeName) ?? Int.max
                        let i2 = self.typeOrderArray.firstIndex(of: obj2.typeName) ?? Int.max
                        return i1 < i2
                    default: return false
                    }
                }
                roots.forEach { $0.sortedSubItem(orderType) }
                retArray = roots
            } else {
                let sorted = currentResultArray.sorted { obj1, obj2 in
                    if orderType == .fileName {
                        let n1 = FileManager.default.displayName(atPath: obj1.filePath)
                        let n2 = FileManager.default.displayName(atPath: obj2.filePath)
                        return n1.localizedCaseInsensitiveCompare(n2) == .orderedAscending
                    }
                    return obj1.filePath.localizedCaseInsensitiveCompare(obj2.filePath) == .orderedAscending
                }
                retArray = sorted
            }
            block(retArray, items)
        }
    }

    // MARK: remove

    func needRemoveItem() -> [BFLargeOldResultItem] {
        resultItemArray().filter { $0.isSelected }
    }

    func resultItemArray() -> [BFLargeOldResultItem] {
        lock.lock(); defer { lock.unlock() }
        return resultArray
    }

    func removeAllResult() {
        lock.lock(); resultArray.removeAll(); lock.unlock()
    }

    /// Port of `-removeResultItem:toTrash:block:`. Always moves to the Trash (the original's
    /// Finder AppleScript path); `block` runs on the main queue with (progress, path).
    /// Blocks until every file has been handled.
    @discardableResult
    /// `block` is called on the main queue.
    func removeResultItem(_ itemArray: [BFLargeOldResultItem], block: @escaping @MainActor @Sendable (Float, String) -> Void) -> UInt64 {
        isStop = false
        let removePathArray = itemArray.map { $0.filePath }
        let removeSize = itemArray.reduce(UInt64(0)) { $0 + $1.fileSize }
        lock.lock()
        resultArray.removeAll { item in itemArray.contains { $0 === item } }
        lock.unlock()

        let totalCount = removePathArray.count
        let group = DispatchGroup()
        let queue = DispatchQueue(label: "org.koix.cleaner.bigfile.remove")
        for (index, path) in removePathArray.enumerated() {
            queue.async(group: group) { [weak self] in
                if self?.isStop == true { return }
                guard FileManager.default.fileExists(atPath: path) else { return }
                do {
                    try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)
                } catch {
                    NSLog("BigFile: move to Trash failed %@: %@", path, error.localizedDescription)
                }
                let progress = Float(index) / Float(max(totalCount, 1))
                DispatchQueue.main.async { block(progress, path) }
            }
        }
        group.wait()
        return removeSize
    }

    func stopRemove() { isStop = true }
}

// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import ImageIO
import SQLite3

/// Strings table of the module.
let PCTable = "PhotoClean"

/// Port of DefineHeader.h dictionary keys (also the JSON keys of the result cache).
enum PCKey {
    static let sourcePath = "SOURCE_PATH"
    static let children = "children"
    static let targetPath = "targetpath"
    static let similarity = "similarity"
    static let sectionHeader = "section_header"
    static let preferPath = "prefer_path"
}

/// Shorthand for the module's strings table.
func PCL(_ key: String) -> String { KXL(key, PCTable) }

/// `~/Pictures` as the original built it (`[NSString getUserHomePath]/Pictures`).
var PCPicturesPath: String { String.getUserHomePath() + "/Pictures" }

/// True for files inside a Photos library under ~/Pictures (the original's
/// `[path containsString:~/Pictures] && [path containsString:@"photoslibrary"]`).
func PCIsSystemPhotoPath(_ path: String) -> Bool {
    path.contains(PCPicturesPath) && path.contains("photoslibrary")
}

// MARK: - KXPhotoItem

/// Port of KXPhotoItem.
/// `@unchecked Sendable`: created by the scan and handed between the main thread and the work queue one owner at a time; not compiler-checked.
final class PCPhotoItem: @unchecked Sendable {
    var path = ""
    var isSelected = false {
        didSet { isSelectedDidChangeBlock?(self) }
    }
    var isDeleted = false
    var isPrefer = false
    var canRemove = false
    /// The image lives on an external (read-only) volume.
    var externalStorage = false
    var previewImage: NSImage? {
        didSet { previewImageDidChangeBlock?(self) }
    }
    var imageSize: Int64 = 0

    var isSelectedDidChangeBlock: ((PCPhotoItem) -> Void)?
    var previewImageDidChangeBlock: ((PCPhotoItem) -> Void)?

    private static let previewLoadingQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.name = "Preview Loading Queue"
        return queue
    }()

    static func cancelAllPreviewLoadingOperationQueue() {
        previewLoadingQueue.cancelAllOperations()
    }

    /// Port of -mutableCopyWithZone: (no change blocks).
    func mutableCopy() -> PCPhotoItem {
        let item = PCPhotoItem()
        item.path = path
        item.isSelected = isSelected
        item.isDeleted = isDeleted
        item.isPrefer = isPrefer
        item.canRemove = canRemove
        item.externalStorage = externalStorage
        item.previewImage = previewImage
        item.imageSize = imageSize
        return item
    }

    /// Port of -requestPreviewImage: 160 px thumbnail, loaded one at a time.
    func requestPreviewImage() {
        guard previewImage == nil else { return }
        let path = self.path
        Self.previewLoadingQueue.addOperation { [weak self] in
            let url = URL(fileURLWithPath: path)
            if let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetType(source) != nil {
                let options: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: 160,
                ]
                if let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
                    let image = NSImage(cgImage: thumbnail, size: NSSize(width: 160, height: 160))
                    OperationQueue.main.addOperation { [weak self] in self?.previewImage = image }
                }
            } else {
                OperationQueue.main.addOperation { [weak self] in self?.previewImage = NSImage(named: "smallDeletedTag") }
            }
        }
    }
}

// MARK: - KXSimilarPhotoGroup

/// Port of KXSimilarPhotoGroup.
final class PCSimilarPhotoGroup {
    var groupName: String?
    var items: [PCPhotoItem] = []
    var isDeleted = false

    var selectedItemCount: Int { items.filter { $0.isSelected }.count }

    private static let deletingQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "Delete Queue"
        queue.maxConcurrentOperationCount = 1
        return queue
    }()

    /// Port of -delSelectedPhotos, done for all groups in one background operation so the
    /// files the user can't move cost a single administrator prompt. Selected files outside
    /// the Photos library go to the Trash (the original's McCleanMoveTrashRoot); Photos
    /// library items are only flagged, they are gathered in an album separately.
    static func delSelectedPhotos(in groups: [PCSimilarPhotoGroup]) {
        let copyItems = groups.map { $0.items }
        deletingQueue.addOperation {
            var needsAdmin: [String] = []
            for items in copyItems {
                for item in items.reversed() where item.isSelected {
                    if !PCIsSystemPhotoPath(item.path) && !PCTrash.moveToTrash(item.path) {
                        needsAdmin.append(item.path)
                    }
                    item.isDeleted = true
                }
            }
            if !needsAdmin.isEmpty { PCTrash.moveToTrashAsAdmin(needsAdmin) }
        }
    }
}

/// Trash helper: user privileges first, one admin prompt for the rest.
enum PCTrash {
    static func moveToTrash(_ path: String) -> Bool {
        guard FileManager.default.fileExists(atPath: path) else { return true }
        do {
            try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)
            return true
        } catch {
            NSLog("PhotoClean: trash %@ failed: %@", path, error.localizedDescription)
            return false
        }
    }

    /// Paths the user can't move: one batched administrator prompt that moves them into
    /// the user's Trash (port of McCoreFunction cleanItemAtPath:McCleanMoveTrashRoot).
    static func moveToTrashAsAdmin(_ paths: [String]) {
        let existing = paths.filter { FileManager.default.fileExists(atPath: $0) }
        if !existing.isEmpty { KXPrivileged.moveItemsToTrash(existing) }
    }
}

// MARK: - FileMangerHelper / KXPhotoFileScanManager

enum PCFileManagerHelper {
    /// Port of +isContainPhotoLibraryWithPathArray:.
    static func isContainPhotoLibrary(_ paths: [String]) -> Bool {
        paths.contains { $0.contains(".photoslibrary") }
    }

    /// Port of +removeNestedSubPathsWithPathArray:.
    static func removeNestedSubPaths(_ paths: [String]) -> [String] {
        var unique: [String] = []
        for path in paths where !path.isEmpty && !unique.contains(path) { unique.append(path) }
        var result: [String] = []
        for path in unique {
            var isChild = false
            for compare in unique where compare != path {
                let prefix = compare.hasSuffix("/") ? compare : compare + "/"
                if compare.count < path.count && path.hasPrefix(prefix) {
                    isChild = true
                    break
                }
            }
            if !isChild { result.append(path) }
        }
        return result
    }

    /// Port of KXPhotoFileScanManager +systemProtectPath.
    static var systemProtectPath: [String] {
        [("~/Library/" as NSString).expandingTildeInPath, "/Library", "/System", "/Applications", "/bin",
         "/cores", "/sbin", "/usr", "~/.Trash/", ("~/.Trash/" as NSString).expandingTildeInPath]
    }

    /// The system Photos library under ~/Pictures, English or Chinese name.
    static var systemPhotoLibraryPath: String? {
        let home = String.getUserHomePath()
        for name in ["Photos Library.photoslibrary", "照片图库.photoslibrary"] {
            let path = "\(home)/Pictures/\(name)"
            if FileManager.default.fileExists(atPath: path) { return path }
        }
        return nil
    }
}

// MARK: - KXSimilarPhotoDataCenter

/// Port of KXSimilarPhotoDataCenter (FMDB → SQLite3): caches comparison results per
/// minute group, keyed by the md5 of the group's paths.
final class PCSimilarPhotoDataCenter {
    nonisolated(unsafe) static let shared = PCSimilarPhotoDataCenter()
    private let lock = NSLock()

    private init() {
        createPictureSimilarResultTable()
    }

    private var dbPath: String {
        let fm = FileManager.default
        let bundleId = Bundle.main.bundleIdentifier ?? "org.koix.cleaner"
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent(bundleId, isDirectory: true)
        if !fm.fileExists(atPath: dir.path) {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir.appendingPathComponent("KXSimilarPhotos.db").path
    }

    private func withDB<T>(_ body: (OpaquePointer) -> T) -> T? {
        lock.lock()
        defer { lock.unlock() }
        var db: OpaquePointer?
        guard sqlite3_open(dbPath, &db) == SQLITE_OK, let db else {
            NSLog("PhotoClean: open db failed")
            if let db { sqlite3_close(db) }
            return nil
        }
        defer { sqlite3_close(db) }
        return body(db)
    }

    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private func createPictureSimilarResultTable() {
        _ = withDB { db in
            sqlite3_exec(db, "create table if not exists picture_similar_result ( group_path_md5 varchar(200) not null, source_path_md5 varchar(200) not null ,result_dictionary varchar(5000) not null)", nil, nil, nil)
        }
    }

    func addNewResult(sourcePathKey: String, groupPathKey: String, dictionary: String) {
        _ = withDB { db in
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, "insert into picture_similar_result (source_path_md5, group_path_md5,result_dictionary) values (?, ?, ?)", -1, &stmt, nil) == SQLITE_OK else { return }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_text(stmt, 1, sourcePathKey, -1, Self.transient)
            sqlite3_bind_text(stmt, 2, groupPathKey, -1, Self.transient)
            sqlite3_bind_text(stmt, 3, dictionary, -1, Self.transient)
            if sqlite3_step(stmt) != SQLITE_DONE { NSLog("PhotoClean: insert failed") }
        }
    }

    private func query(_ sql: String, _ key: String, _ db: OpaquePointer) -> [String] {
        var stmt: OpaquePointer?
        var result: [String] = []
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return result }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, key, -1, Self.transient)
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let text = sqlite3_column_text(stmt, 0) { result.append(String(cString: text)) }
        }
        return result
    }

    func getResultDictionary(keys: [String]) -> [String] {
        withDB { db in
            keys.flatMap { query("select result_dictionary from picture_similar_result where source_path_md5 = ?", $0, db) }
        } ?? []
    }

    func getResultDictionaryArray(groupPathKey: String) -> [String] {
        withDB { db in
            query("select result_dictionary from picture_similar_result where group_path_md5 = ?", groupPathKey, db)
        } ?? []
    }

    func isExistResult(groupPathKey: String) -> Bool {
        (getResultDictionaryArray(groupPathKey: groupPathKey).last ?? "").count > 0
    }
}

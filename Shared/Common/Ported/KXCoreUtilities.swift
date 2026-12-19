// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

// Ports of small KXCoreFunction utilities: KXFullDiskAccessManager, KXBookMark,
// MdlsToolsHelper, KXFileClassification, KXSafeMutableArray / KXSafeMutableDictionary.

// MARK: - KXFullDiskAccessManager

enum KXFullDiskAuthorationStatus: Int {
    case notDetermined
    case denied
    case authorized
}

final class KXFullDiskAccessManager {
    static func getFullDiskAuthorationStatus() -> KXFullDiskAuthorationStatus {
        status(log: true)
    }

    static func getFullDiskAuthorationStatusWithoutLog() -> KXFullDiskAuthorationStatus {
        status(log: false)
    }

    /// Convenience: full disk access currently granted.
    static var isAuthorized: Bool {
        getFullDiskAuthorationStatusWithoutLog() == .authorized
    }

    /// Opens System Settings > Privacy & Security > Full Disk Access.
    static func openFullDiskAuthPrefreence() {
        let urls = [
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AllFiles",
            "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles",
        ]
        for string in urls {
            if let url = URL(string: string), NSWorkspace.shared.open(url) { return }
        }
    }

    private static func status(log: Bool) -> KXFullDiskAuthorationStatus {
        let fm = FileManager.default
        var home = String.getUserHomePath()
        let home2 = ("~" as NSString).expandingTildeInPath
        // The user home may be wrong in odd setups, so both candidates are checked.
        for candidate in [home, home2] {
            let safari = (candidate as NSString).appendingPathComponent("Library/Safari")
            if let contents = try? fm.contentsOfDirectory(atPath: safari) {
                if log { NSLog("KXFullDiskAccessManager: safari contents count %ld", contents.count) }
                return .authorized
            }
            if log { NSLog("KXFullDiskAccessManager: safari contents is null, path = %@", safari) }
        }
        home = home2
        var path = (home as NSString).appendingPathComponent("Library/Safari/LastSession.plist")
        var exists = fm.fileExists(atPath: path)
        if !exists {
            path = (home as NSString).appendingPathComponent("Library/Safari/Bookmarks.plist")
            exists = fm.fileExists(atPath: path)
        }
        let data = fm.contents(atPath: path)
        if data == nil && exists { return .denied }
        if exists { return .authorized }
        return .notDetermined
    }
}

// MARK: - KXBookMark

/// Security-scoped bookmarks stored in the standard user defaults keyed by path.
final class KXBookMark {
    nonisolated(unsafe) static let shared = KXBookMark()
    static func defaultShareBookmark() -> KXBookMark { shared }

    @discardableResult
    func saveBookmarkWithFilePath(_ filePath: String) -> Data? {
        let url = URL(fileURLWithPath: filePath)
        do {
            let data = try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
            UserDefaults.standard.set(data, forKey: filePath)
            return data
        } catch {
            NSLog("KXBookMark: bookmark %@ failed: %@", filePath, error.localizedDescription)
            return nil
        }
    }

    @discardableResult
    func accessingSecurityScopedResourceWithFilePath(_ filePath: String) -> Bool {
        resolve(filePath)?.startAccessingSecurityScopedResource() ?? false
    }

    @discardableResult
    func stopAccessingSecurityScopedResourceWithFilePath(_ filePath: String) -> Bool {
        guard let url = resolve(filePath) else { return false }
        url.stopAccessingSecurityScopedResource()
        return true
    }

    private func resolve(_ filePath: String) -> URL? {
        guard let data = UserDefaults.standard.data(forKey: filePath) else { return nil }
        var stale = false
        return try? URL(resolvingBookmarkData: data, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &stale)
    }
}

// MARK: - MdlsToolsHelper

final class MdlsToolsHelper {
    /// kMDItemPhysicalSize from `mdls`, or 0 (for Trash items / other extensions).
    static func getAppSizeByPath(_ path: String?, andFileType type: String) -> Int {
        guard let path, !path.isEmpty, !path.contains(".Trash"),
              ((path as NSString).lastPathComponent as NSString).pathExtension == type,
              let out = KXShellExcuteHelper.executeLaunchPath("/usr/bin/mdls", arguments: [path]), !out.isEmpty
        else { return 0 }
        var phySize: String?
        for line in out.components(separatedBy: "\n") where line.contains("kMDItemPhysicalSize") {
            phySize = line
        }
        guard let phySize else { return 0 }
        let parts = phySize.components(separatedBy: "=")
        guard parts.count > 1 else { return 0 }
        return (parts[1].trimmingCharacters(in: .whitespaces) as NSString).integerValue
    }

    /// Redirects stderr (NSLog) to `path`, recreating it when older than `persistDays` or larger than `maxSize` MB.
    static func redirectLogToFileAtPath(_ path: String, forDays persistDays: Int, maxSize: UInt64) {
        guard persistDays > 0, maxSize > 0 else { return }
        let fm = FileManager.default
        if !fm.fileExists(atPath: path) {
            fm.createFile(atPath: path, contents: Data())
        } else if let attrs = try? fm.attributesOfItem(atPath: path) {
            let size = (attrs[.size] as? NSNumber)?.uint64Value ?? 0
            let created = (attrs[.creationDate] as? Date)?.timeIntervalSince1970 ?? 0
            let expired = Date().timeIntervalSince1970 - created > Double(persistDays * 24 * 3600)
            if size > maxSize * 1024 * 1024 || expired {
                try? fm.removeItem(atPath: path)
                fm.createFile(atPath: path, contents: Data())
            }
        }
        guard let handle = FileHandle(forWritingAtPath: path) else { return }
        handle.seekToEndOfFile()
        dup2(handle.fileDescriptor, STDERR_FILENO)
        handle.closeFile()
    }
}

// MARK: - KXFileClassification

struct KXFileTypeEnum: OptionSet, Hashable {
    let rawValue: Int
    static let all = KXFileTypeEnum(rawValue: -1)
    static let other = KXFileTypeEnum(rawValue: 1 << 0)
    static let music = KXFileTypeEnum(rawValue: 1 << 1)
    static let video = KXFileTypeEnum(rawValue: 1 << 2)
    static let document = KXFileTypeEnum(rawValue: 1 << 3)
    static let picture = KXFileTypeEnum(rawValue: 1 << 4)
    static let archive = KXFileTypeEnum(rawValue: 1 << 5)
    static let folder = KXFileTypeEnum(rawValue: 1 << 6)
    static let install = KXFileTypeEnum(rawValue: 1 << 7)
}

final class KXFileClassification {
    private static let music: Set<String> = ["flac", "mp3", "wav", "wma", "ogg", "ape", "acc", "cda", "aiff", "aif", "aifc", "mid", "midi", "au", "snd", "mpga"]
    private static let picture: Set<String> = ["gif", "jpg", "jpeg", "bmp", "png", "tiff", "tif"]
    private static let video: Set<String> = ["mkv", "swf", "flv", "mp4", "rm", "rvm", "rmvb", "rmhd", "avi", "mpg", "mpeg", "ra", "ram", "mov", "wmv"]
    private static let document: Set<String> = ["key", "pages", "numbers", "pdf", "md", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "txt", "rtf", "h", "m", "c", "mm", "html", "htm", "xml", "xmind"]
    private static let archive: Set<String> = ["zip", "rar", "7z", "cab", "arj", "lzh", "tar", "gz", "ace", "bz2", "jar", "iso"]
    private static let install: Set<String> = ["pkg", "dmg"]

    static func fileExtensionType(_ filePath: String) -> KXFileTypeEnum {
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: filePath, isDirectory: &isDir), isDir.boolValue {
            return .folder
        }
        let ext = (filePath as NSString).pathExtension.lowercased()
        if music.contains(ext) { return .music }
        if picture.contains(ext) { return .picture }
        if video.contains(ext) { return .video }
        if document.contains(ext) { return .document }
        if archive.contains(ext) { return .archive }
        if install.contains(ext) { return .install }
        return .other
    }
}

// MARK: - KXSafeMutableArray / KXSafeMutableDictionary

/// Lock-protected array (port of KXSafeMutableArray). `lock()`/`unlock()` are exposed for
/// multi-step critical sections like the original NSLocking conformance (recursive lock).
final class KXSafeMutableArray<Element>: NSLocking {
    private var storage: [Element]
    private let mutex = NSRecursiveLock()

    init(_ elements: [Element] = []) { storage = elements }

    func lock() { mutex.lock() }
    func unlock() { mutex.unlock() }

    private func sync<T>(_ body: () throws -> T) rethrows -> T {
        mutex.lock(); defer { mutex.unlock() }
        return try body()
    }

    var count: Int { sync { storage.count } }
    var isEmpty: Bool { sync { storage.isEmpty } }
    /// Snapshot copy.
    var array: [Element] { sync { storage } }
    var first: Element? { sync { storage.first } }
    var last: Element? { sync { storage.last } }

    subscript(index: Int) -> Element {
        get { sync { storage[index] } }
        set { sync { storage[index] = newValue } }
    }

    func object(at index: Int) -> Element? { sync { storage.indices.contains(index) ? storage[index] : nil } }
    func add(_ element: Element) { sync { storage.append(element) } }
    func addObjects(from elements: [Element]) { sync { storage.append(contentsOf: elements) } }
    func insert(_ element: Element, at index: Int) { sync { storage.insert(element, at: index) } }
    func removeObject(at index: Int) { sync { _ = storage.remove(at: index) } }
    func removeLastObject() { sync { _ = storage.popLast() } }
    func removeAll() { sync { storage.removeAll() } }
    func removeAll(where predicate: (Element) throws -> Bool) rethrows { try sync { try storage.removeAll(where: predicate) } }
    func filter(_ isIncluded: (Element) throws -> Bool) rethrows -> [Element] { try sync { try storage.filter(isIncluded) } }
    func contains(where predicate: (Element) throws -> Bool) rethrows -> Bool { try sync { try storage.contains(where: predicate) } }
    func firstIndex(where predicate: (Element) throws -> Bool) rethrows -> Int? { try sync { try storage.firstIndex(where: predicate) } }
    func forEach(_ body: (Element) throws -> Void) rethrows { try array.forEach(body) }
    func sort(by areInIncreasingOrder: (Element, Element) throws -> Bool) rethrows { try sync { try storage.sort(by: areInIncreasingOrder) } }
    func replaceAll(with elements: [Element]) { sync { storage = elements } }
}

extension KXSafeMutableArray where Element: Equatable {
    func contains(_ element: Element) -> Bool { sync { storage.contains(element) } }
    func remove(_ element: Element) { sync { storage.removeAll { $0 == element } } }
    func index(of element: Element) -> Int? { sync { storage.firstIndex(of: element) } }
}

extension KXSafeMutableArray where Element: AnyObject {
    /// Identity-based removal (NSMutableArray -removeObjectIdenticalTo:).
    func removeObjectIdentical(to element: Element) { sync { storage.removeAll { $0 === element } } }
    func containsObjectIdentical(to element: Element) -> Bool { sync { storage.contains { $0 === element } } }
}

/// Lock-protected dictionary (port of KXSafeMutableDictionary).
final class KXSafeMutableDictionary<Key: Hashable, Value>: NSLocking {
    private var storage: [Key: Value] = [:]
    private let mutex = NSRecursiveLock()

    init(_ dictionary: [Key: Value] = [:]) { storage = dictionary }

    func lock() { mutex.lock() }
    func unlock() { mutex.unlock() }

    private func sync<T>(_ body: () throws -> T) rethrows -> T {
        mutex.lock(); defer { mutex.unlock() }
        return try body()
    }

    subscript(key: Key) -> Value? {
        get { sync { storage[key] } }
        set { sync { storage[key] = newValue } }
    }

    var count: Int { sync { storage.count } }
    var dictionary: [Key: Value] { sync { storage } }
    var allKeys: [Key] { sync { Array(storage.keys) } }
    var allValues: [Value] { sync { Array(storage.values) } }

    func object(forKey key: Key) -> Value? { self[key] }
    func setObject(_ value: Value, forKey key: Key) { self[key] = value }
    func removeObject(forKey key: Key) { sync { _ = storage.removeValue(forKey: key) } }
    func removeAllObjects() { sync { storage.removeAll() } }
}

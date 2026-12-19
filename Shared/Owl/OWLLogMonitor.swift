// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import Darwin

/// Port of OSLogEvent (LogMonitor.h): the fields Owl reads from a live log entry.
struct OWLLogEvent {
    var process: String?
    var processIdentifier: Int32
    var processImagePath: String?
    var sender: String?
    var senderImagePath: String?
    var category: String?
    var subsystem: String?
    var date: Date?
    var composedMessage: String?
}

/// Port of LogMonitor (Objective-See): streams the unified log through the private
/// `OSLogEventLiveStream` class of LoggingSupport.framework. Works without root for
/// administrator accounts (same requirement as `log stream`).
final class OWLLogMonitor {
    enum Level: UInt64 {
        case `default` = 0
        case info = 1
        case debug = 2
    }

    private static let frameworkLoaded: Bool = {
        Bundle(path: "/System/Library/PrivateFrameworks/LoggingSupport.framework")?.load() ?? false
    }()

    private var liveStream: NSObject?

    init?() {
        guard Self.frameworkLoaded else {
            NSLog("Owl: failed to load LoggingSupport.framework")
            return nil
        }
    }

    deinit { stop() }

    @discardableResult
    func start(predicate: NSPredicate, level: Level = .default, callback: @escaping (OWLLogEvent) -> Void) -> Bool {
        guard let liveStreamClass = NSClassFromString("OSLogEventLiveStream") as? NSObject.Type else { return false }
        if liveStream != nil { stop() }
        let stream = liveStreamClass.init()

        let required = ["setFilterPredicate:", "setInvalidationHandler:", "setDroppedEventHandler:",
                        "setEventHandler:", "activate", "setFlags:"]
        for name in required where !stream.responds(to: NSSelectorFromString(name)) { return false }

        stream.perform(NSSelectorFromString("setFilterPredicate:"), with: predicate)

        let invalidation: @convention(block) (Int32, AnyObject?) -> Void = { _, _ in }
        stream.perform(NSSelectorFromString("setInvalidationHandler:"), with: unsafeBitCast(invalidation, to: AnyObject.self))

        let dropped: @convention(block) (AnyObject?) -> Void = { _ in }
        stream.perform(NSSelectorFromString("setDroppedEventHandler:"), with: unsafeBitCast(dropped, to: AnyObject.self))

        let handler: @convention(block) (AnyObject?) -> Void = { proxy in
            guard let proxy = proxy as? NSObject, let event = Self.parse(proxy) else { return }
            callback(event)
        }
        stream.perform(NSSelectorFromString("setEventHandler:"), with: unsafeBitCast(handler, to: AnyObject.self))

        typealias SetFlags = @convention(c) (AnyObject, Selector, UInt64) -> Void
        let flagsSelector = NSSelectorFromString("setFlags:")
        let setFlags = unsafeBitCast(stream.method(for: flagsSelector), to: SetFlags.self)
        setFlags(stream, flagsSelector, level.rawValue)

        stream.perform(NSSelectorFromString("activate"))
        liveStream = stream
        return true
    }

    func stop() {
        guard let liveStream else { return }
        if liveStream.responds(to: NSSelectorFromString("invalidate")) {
            liveStream.perform(NSSelectorFromString("invalidate"))
        }
        self.liveStream = nil
    }

    private static func object(_ proxy: NSObject, _ name: String) -> AnyObject? {
        let selector = NSSelectorFromString(name)
        guard proxy.responds(to: selector) else { return nil }
        return proxy.perform(selector)?.takeUnretainedValue()
    }

    private static func parse(_ proxy: NSObject) -> OWLLogEvent? {
        var pid: Int32 = 0
        let pidSelector = NSSelectorFromString("processIdentifier")
        if proxy.responds(to: pidSelector) {
            typealias GetInt = @convention(c) (AnyObject, Selector) -> Int32
            pid = unsafeBitCast(proxy.method(for: pidSelector), to: GetInt.self)(proxy, pidSelector)
        }
        return OWLLogEvent(process: object(proxy, "process") as? String,
                           processIdentifier: pid,
                           processImagePath: object(proxy, "processImagePath") as? String,
                           sender: object(proxy, "sender") as? String,
                           senderImagePath: object(proxy, "senderImagePath") as? String,
                           category: object(proxy, "category") as? String,
                           subsystem: object(proxy, "subsystem") as? String,
                           date: object(proxy, "date") as? Date,
                           composedMessage: object(proxy, "composedMessage") as? String)
    }
}

// MARK: - Process helpers (port of the utilities.m functions Owl uses)

/// `valueForStringItem`
func OWLValue(_ item: String?) -> String { item ?? "unknown" }

/// `getProcessPath`: proc_pidpath, then KERN_PROCARGS2.
func OWLProcessPath(_ pid: pid_t) -> String? {
    guard pid > 0 else { return nil }
    var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
    if proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 {
        return String(cString: buffer)
    }
    var mib: [Int32] = [CTL_KERN, KERN_ARGMAX]
    var argMax: Int32 = 0
    var size = MemoryLayout<Int32>.size
    guard sysctl(&mib, 2, &argMax, &size, nil, 0) == 0, argMax > 0 else { return nil }
    var args = [CChar](repeating: 0, count: Int(argMax))
    mib = [CTL_KERN, KERN_PROCARGS2, pid]
    size = Int(argMax)
    guard sysctl(&mib, 3, &args, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return nil }
    let path = args.withUnsafeBufferPointer { pointer -> String in
        String(cString: pointer.baseAddress! + MemoryLayout<Int32>.size)
    }
    return path.isEmpty ? nil : path
}

/// `findAppBundle`: walks up from a binary until a bundle whose executable is that binary.
func OWLFindAppBundle(_ binaryPath: String) -> Bundle? {
    let fm = FileManager.default
    guard fm.fileExists(atPath: binaryPath) else { return nil }
    var appPath: String = ((binaryPath as NSString).standardizingPath as NSString).resolvingSymlinksInPath
    while !appPath.isEmpty, appPath != "/" {
        if let bundle = Bundle(path: appPath), bundle.executablePath == binaryPath { return bundle }
        repeat {
            appPath = (appPath as NSString).deletingLastPathComponent
            if appPath.isEmpty || appPath == "/" { break }
        } while !fm.isReadableFile(atPath: appPath)
    }
    return nil
}

/// `getProcessName`: localized bundle name, else the binary name.
func OWLProcessName(_ path: String?) -> String? {
    guard let path else { return nil }
    if let bundle = OWLFindAppBundle(path) {
        let localized = bundle.localizedInfoDictionary
        let info = bundle.infoDictionary
        if let name = (localized?["CFBundleDisplayName"] ?? localized?["CFBundleName"]
                       ?? info?["CFBundleDisplayName"] ?? info?["CFBundleName"] ?? info?["CFBundleExecutable"]) as? String {
            return name
        }
    }
    return (path as NSString).lastPathComponent
}

/// `getParentProcessID`
func OWLParentProcessID(_ pid: pid_t) -> pid_t {
    var info = kinfo_proc()
    var size = MemoryLayout<kinfo_proc>.stride
    var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
    guard sysctl(&mib, 4, &info, &size, nil, 0) == 0 else { return -1 }
    return info.kp_eproc.e_ppid
}

/// `GUIApplicationPidForBundleIdentifier`
func OWLGUIApplicationPid(bundleIdentifier: String?) -> pid_t {
    guard let bundleIdentifier else { return 0 }
    return NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == bundleIdentifier }?.processIdentifier ?? 0
}

/// `GUIApplicationBundleIdentifierForPid`
func OWLGUIApplicationBundleIdentifier(pid: pid_t) -> String? {
    NSWorkspace.shared.runningApplications.first { $0.processIdentifier == pid }?.bundleIdentifier
}

/// `getAppImage`
func OWLAppImage(_ appItem: OWLAppItem?, identifier: String) -> NSImage? {
    guard let appItem, !identifier.isEmpty, appItem.identifier == identifier, let appPath = appItem.appPath else { return nil }
    return NSWorkspace.shared.icon(forFile: appPath)
}

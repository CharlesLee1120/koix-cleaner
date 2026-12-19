// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import Darwin

/// Port of `McCleanRemoveType`. The `…Root` variants first try as the user and fall back
/// to one administrator prompt (KXPrivileged) for the paths that failed.
enum McCleanRemoveType: Int {
    case moveTrash = 0
    case remove = 1
    case cutBinary = 2
    case truncate = 99
    case moveTrashRoot = 100
    case removeRoot = 101
    case cutBinaryRoot = 102
    case truncateRoot = 103

    var isRoot: Bool { rawValue > 99 }
}

/// Port of `AppBinaryType`. For `cutunlessBinary` the value names the architecture to KEEP
/// (`.x86` → `lipo -thin x86_64`, `.arm64` → `lipo -thin arm64`), like the daemon.
enum AppBinaryType: Int {
    case none = 0
    case x86 = 1
    case arm64 = 2
    case both = 3
}

/// Port of `ProcessOrderEnum`.
enum ProcessOrderEnum {
    case pid, processName, cpu, thread, memory, user, kind, cpuTime
}

/// Port of `McCleanDelegate`.
protocol McCleanDelegate: AnyObject, Sendable {
    @discardableResult func cleanProgressRate(_ value: Float) -> Bool
    func cleanEnd()
}

/// Port of `McProcessInfoData`.
final class McProcessInfoData: NSObject {
    var pid: Int32 = 0
    var ppid: Int32 = 0
    var uid: Int32 = 0
    /// MCPROC_LP64 (1) when 64-bit.
    var pflag: Int32 = 0
    var pUserName: String?
    var pName: String?
    var pExecutePath: String?
    var iconImage: NSImage?
    var threadCount: Int32 = 0
    /// Total CPU time, microseconds.
    var cpuTime: UInt64 = 0
    /// Sample wall-clock time, microseconds.
    var currentTime: UInt64 = 0
    /// 1.0 == one core fully busy.
    var cpuUsage: Float = 0
    var resident_size: UInt64 = 0
    var virtual_size: UInt64 = 0
    var upSpeed: Double = 0
    var downSpeed: Double = 0
}

/// Port of KXCoreFunction `McCoreFunction` without the root daemon: operations run as the
/// user (FileManager / NSWorkspace / Process) and fall back to `KXPrivileged` (one admin prompt
/// per batch) when root is required. Async variants call back on a background queue.
/// `@unchecked Sendable`: the only mutable state (`previousProcesses`) is guarded by
/// `processLock`; everything else is immutable.
final class McCoreFunction: @unchecked Sendable {
    static let shared = McCoreFunction()
    /// Original `+shareCoreFuction`.
    static func shareCoreFuction() -> McCoreFunction { shared }

    static func isAppStoreVersion() -> Bool { false }

    private let queue = DispatchQueue(label: "org.koix.cleaner.McCoreFunction", attributes: .concurrent)
    private let processLock = NSLock()
    private var previousProcesses: [Int32: McProcessInfoData] = [:]

    private init() {}

    // MARK: - Processes

    /// All processes with CPU usage relative to the previous call.
    func processInfo(cpuUsage: UnsafeMutablePointer<Float>? = nil, totalMemory: UnsafeMutablePointer<UInt64>? = nil) -> [McProcessInfoData] {
        let (list, cpu, mem) = collectProcesses()
        cpuUsage?.pointee = cpu
        totalMemory?.pointee = mem
        return list
    }

    func processInfo(block: @escaping @Sendable ([McProcessInfoData]?) -> Void) {
        queue.async { block(self.collectProcesses().0) }
    }

    /// Returns (processes, total cpu, total resident memory).
    func processInfoWithTotals() -> (processes: [McProcessInfoData], cpuUsage: Float, totalMemory: UInt64) {
        let r = collectProcesses()
        return (r.0, r.1, r.2)
    }

    private static let timebase: mach_timebase_info_data_t = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return info
    }()

    private func collectProcesses() -> ([McProcessInfoData], Float, UInt64) {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return ([], 0, 0) }
        var pids = [Int32](repeating: 0, count: Int(count) * 2)
        let n = pids.withUnsafeMutableBufferPointer { buf in
            proc_listallpids(buf.baseAddress, Int32(buf.count * MemoryLayout<Int32>.size))
        }
        guard n > 0 else { return ([], 0, 0) }

        var result: [McProcessInfoData] = []
        var totalCPU: Float = 0
        var totalMem: UInt64 = 0
        processLock.lock()
        let previous = previousProcesses
        processLock.unlock()
        var current: [Int32: McProcessInfoData] = [:]
        let tb = Self.timebase

        for pid in pids.prefix(Int(n)) where pid > 0 {
            var info = proc_taskallinfo()
            let size = Int32(MemoryLayout<proc_taskallinfo>.size)
            guard proc_pidinfo(pid, PROC_PIDTASKALLINFO, 0, &info, size) == size else { continue }

            let data = McProcessInfoData()
            data.pid = pid
            data.ppid = Int32(info.pbsd.pbi_ppid)
            data.uid = Int32(bitPattern: info.pbsd.pbi_uid)
            if info.pbsd.pbi_flags & UInt32(PROC_FLAG_LP64) != 0 { data.pflag |= 1 }
            data.resident_size = info.ptinfo.pti_resident_size
            data.virtual_size = info.ptinfo.pti_virtual_size
            data.threadCount = info.ptinfo.pti_threadnum
            let machTicks = info.ptinfo.pti_total_user + info.ptinfo.pti_total_system
            data.cpuTime = machTicks * UInt64(tb.numer) / UInt64(max(tb.denom, 1)) / 1000
            var tv = timeval()
            gettimeofday(&tv, nil)
            data.currentTime = UInt64(tv.tv_sec) * 1_000_000 + UInt64(tv.tv_usec)
            if let pw = getpwuid(info.pbsd.pbi_uid) {
                data.pUserName = String(cString: pw.pointee.pw_name)
            } else {
                data.pUserName = "N/A"
            }
            var pathBuf = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
            if proc_pidpath(pid, &pathBuf, UInt32(pathBuf.count)) > 0 {
                data.pExecutePath = String(cString: pathBuf)
            }
            data.pName = (data.pExecutePath as NSString?)?.lastPathComponent
            guard let name = data.pName, !name.isEmpty else { continue }

            if let prev = previous[pid], prev.cpuTime < data.cpuTime, data.currentTime > prev.currentTime {
                data.cpuUsage = Float(data.cpuTime - prev.cpuTime) / Float(data.currentTime - prev.currentTime)
            }
            totalCPU += data.cpuUsage
            totalMem += data.resident_size
            current[pid] = data
            result.append(data)
        }
        processLock.lock()
        previousProcesses = current
        processLock.unlock()
        return (result, totalCPU, totalMem)
    }

    func sortProcess(_ array: inout [McProcessInfoData], orderEnum: ProcessOrderEnum, isAsc: Bool) {
        array.sort { a, b in
            let r: ComparisonResult
            func cmp<T: Comparable>(_ x: T, _ y: T) -> ComparisonResult { x < y ? .orderedAscending : (x > y ? .orderedDescending : .orderedSame) }
            switch orderEnum {
            case .pid: r = cmp(a.pid, b.pid)
            case .processName: r = (a.pName ?? "").localizedStandardCompare(b.pName ?? "")
            case .cpu: r = cmp(a.cpuUsage, b.cpuUsage)
            case .thread: r = cmp(a.threadCount, b.threadCount)
            case .memory: r = cmp(a.resident_size, b.resident_size)
            case .user: r = (a.pUserName ?? "").localizedStandardCompare(b.pUserName ?? "")
            case .kind: r = cmp(a.pflag & 1, b.pflag & 1)
            case .cpuTime: r = cmp(a.cpuTime, b.cpuTime)
            }
            return isAsc ? r == .orderedAscending : r == .orderedDescending
        }
    }

    /// SIGKILL; falls back to an admin `kill -9` for other users' processes. Never kills self.
    @discardableResult
    func killProcessByID(_ pid: Int32) -> Int32 {
        guard pid > 0, pid != getpid() else { return -1 }
        if kill(pid, SIGKILL) == 0 { return 0 }
        if errno == EPERM {
            return KXPrivileged.run(shellCommand: "/bin/kill -9 \(pid)") ? 0 : -1
        }
        return -1
    }

    func killProcessByID(_ pid: Int32, block: (@Sendable (Int32) -> Void)?) {
        queue.async { block?(self.killProcessByID(pid)) }
    }

    /// Kills only if the process name or path contains `keyword` (-3 empty keyword, -4 no match).
    @discardableResult
    func killProcessByID(_ pid: Int32, ifMatch keyword: String) -> Int32 {
        guard !keyword.isEmpty else { return -3 }
        var nameBuf = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        var pathBuf = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let name = proc_name(pid, &nameBuf, UInt32(nameBuf.count)) > 0 ? String(cString: nameBuf) : ""
        let path = proc_pidpath(pid, &pathBuf, UInt32(pathBuf.count)) > 0 ? String(cString: pathBuf) : ""
        guard name.contains(keyword) || path.contains(keyword) else { return -4 }
        return killProcessByID(pid)
    }

    func killProcessByID(_ pid: Int32, ifMatch keyword: String, block: (@Sendable (Int32) -> Void)?) {
        queue.async { block?(self.killProcessByID(pid, ifMatch: keyword)) }
    }

    // MARK: - Cleaning

    /// Removes `path` or every path of `pathArray` (exactly one of them) the `type` way.
    @discardableResult
    func cleanItemAtPath(_ path: String?, array pathArray: [String]?, removeType type: McCleanRemoveType) -> Bool {
        if path != nil && pathArray != nil { return false }
        let paths = path.map { [$0] } ?? pathArray ?? []
        return clean(paths, type: type, delegate: nil)
    }

    /// Background clean with progress; calls `cleanEnd()` when done.
    func startCleanWithThread(_ removePaths: [String], cutBinary binaries: [String]?, delegate: McCleanDelegate?, removeType type: McCleanRemoveType) {
        queue.async {
            _ = self.clean(removePaths, type: type, delegate: delegate)
            if let binaries, !binaries.isEmpty {
                _ = self.clean(binaries, type: type.isRoot ? .cutBinaryRoot : .cutBinary, delegate: nil)
            }
            delegate?.cleanEnd()
        }
    }

    private func clean(_ paths: [String], type: McCleanRemoveType, delegate: McCleanDelegate?) -> Bool {
        var ok = true
        var failed: [String] = []
        for (i, p) in paths.enumerated() {
            if cleanAsUser(p, type: type) {
                delegate?.cleanProgressRate(Float(i + 1) / Float(max(paths.count, 1)))
            } else {
                ok = false
                failed.append(p)
            }
        }
        guard type.isRoot, !failed.isEmpty else { return ok }
        switch type {
        case .removeRoot: return KXPrivileged.removeItems(failed)
        case .moveTrashRoot: return KXPrivileged.moveItemsToTrash(failed)
        case .truncateRoot: return KXPrivileged.truncateItems(failed)
        case .cutBinaryRoot:
            let arch = Self.nativeArch
            let lines = failed.map { "/usr/bin/lipo \(KXPrivileged.quote($0)) -thin \(arch) -output \(KXPrivileged.quote($0))" }
            return KXPrivileged.run(shellCommand: lines.joined(separator: "\n"))
        default: return ok
        }
    }

    private func cleanAsUser(_ path: String, type: McCleanRemoveType) -> Bool {
        let fm = FileManager.default
        switch type {
        case .moveTrash, .moveTrashRoot:
            if !fm.fileExists(atPath: path) && (try? fm.destinationOfSymbolicLink(atPath: path)) == nil { return true }
            do {
                try fm.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)
                return true
            } catch { return false }
        case .remove, .removeRoot:
            do { try fm.removeItem(atPath: path); return true } catch { return false }
        case .cutBinary, .cutBinaryRoot:
            return Self.removeFileArch(path)
        case .truncate, .truncateRoot:
            guard let handle = FileHandle(forUpdatingAtPath: path) else { return false }
            handle.truncateFile(atOffset: 0)
            handle.closeFile()
            return true
        }
    }

    private static var nativeArch: String {
        var sysinfo = utsname()
        uname(&sysinfo)
        let machine = withUnsafeBytes(of: &sysinfo.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return machine.hasPrefix("arm64") ? "arm64" : "x86_64"
    }

    /// Port of `removeFileArch` adapted to Apple Silicon: keeps only this Mac's architecture
    /// (the original kept Intel slices only). Fails if the binary is not universal.
    static func removeFileArch(_ path: String) -> Bool {
        guard let archs = KXShellExcuteHelper.executeLaunchPath("/usr/bin/lipo", arguments: ["-archs", path], timeout: 30)?
            .split(whereSeparator: \.isWhitespace).map(String.init), archs.count > 1, archs.contains(nativeArch) else { return false }
        return KXShellExcuteHelper.run("/usr/bin/lipo", [path, "-thin", nativeArch, "-output", path], timeout: 60).status == 0
    }

    /// Thins binaries to the architecture named by `type` (`.x86` keeps x86_64, `.arm64` keeps arm64).
    func cutunlessBinary(_ path: String?, array pathArray: [String]?, removeType type: AppBinaryType) {
        let arch: String
        switch type {
        case .x86: arch = "x86_64"
        case .arm64: arch = "arm64"
        default: return
        }
        let paths = pathArray ?? path.map { [$0] } ?? []
        var failed: [String] = []
        for p in paths where KXShellExcuteHelper.run("/usr/bin/lipo", [p, "-thin", arch, "-output", p], timeout: 60).status != 0 {
            failed.append(p)
        }
        if !failed.isEmpty {
            let lines = failed.map { "/usr/bin/lipo \(KXPrivileged.quote($0)) -thin \(arch) -output \(KXPrivileged.quote($0))" }
            KXPrivileged.run(shellCommand: lines.joined(separator: "\n"))
        }
    }

    @discardableResult
    func moveFileItem(_ path1: String, toPath path2: String) -> Bool {
        let fm = FileManager.default
        guard fm.fileExists(atPath: path1) else { return false }
        do {
            if fm.fileExists(atPath: path2) {
                _ = try fm.replaceItemAt(URL(fileURLWithPath: path2), withItemAt: URL(fileURLWithPath: path1))
            } else {
                try fm.moveItem(atPath: path1, toPath: path2)
            }
            return true
        } catch {
            return KXPrivileged.run(shellCommand: "/bin/mv -f -- \(KXPrivileged.quote(path1)) \(KXPrivileged.quote(path2))")
        }
    }

    @discardableResult
    func copyFileItem(_ path1: String, toPath path2: String) -> Bool {
        let fm = FileManager.default
        guard fm.fileExists(atPath: path1) else { return false }
        if fm.fileExists(atPath: path2) { try? fm.removeItem(atPath: path2) }
        do {
            try fm.copyItem(atPath: path1, toPath: path2)
            return true
        } catch {
            return KXPrivileged.run(shellCommand: "/bin/rm -rf -- \(KXPrivileged.quote(path2)); /bin/cp -Rp -- \(KXPrivileged.quote(path1)) \(KXPrivileged.quote(path2))")
        }
    }

    /// Size on disk (1000-based disk mode: allocated blocks) as `["fileSize": UInt64]`.
    func getFileInfo(_ filePath: String) -> [String: Any]? {
        var st = stat()
        guard lstat(filePath, &st) == 0 else { return nil }
        if (st.st_mode & S_IFMT) == S_IFDIR {
            var total: UInt64 = 0
            let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .isRegularFileKey]
            if let e = FileManager.default.enumerator(at: URL(fileURLWithPath: filePath), includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in true }) {
                for case let url as URL in e {
                    let v = try? url.resourceValues(forKeys: Set(keys))
                    total += UInt64(v?.totalFileAllocatedSize ?? v?.fileAllocatedSize ?? 0)
                }
            }
            return ["fileSize": total]
        }
        let size = st.st_blocks != 0 ? UInt64(st.st_blocks) * 512 : UInt64(st.st_size)
        return ["fileSize": size]
    }

    func getFileInfoAsync(_ filePath: String, block: @escaping @Sendable ([String: Any]?) -> Void) {
        queue.async { block(self.getFileInfo(filePath)) }
    }

    // MARK: - System helpers

    /// `purge` (admin prompt).
    @discardableResult
    func purgeMemory() -> Bool {
        KXPrivileged.run(shellCommand: "/usr/sbin/purge")
    }

    func purgeMemoryAsync(_ block: (@Sendable (Bool) -> Void)?) {
        queue.async { block?(self.purgeMemory()) }
    }

    /// No daemon network monitor to toggle; kept for call-site compatibility.
    @discardableResult
    func changeNetworkInfo() -> Bool { true }
    func changeNetworkInfoAsync(_ block: (@Sendable (Bool) -> Void)?) { block?(true) }

    private static func isLaunchdPlistPath(_ path: String) -> Bool {
        (path.hasPrefix("/Library/LaunchDaemons/") || path.hasPrefix("/Library/LaunchAgents/")) && !path.contains("..")
    }

    private static func isValidLabel(_ label: String, extra: String = "") -> Bool {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_" + extra)
        return !label.isEmpty && label.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    /// `launchctl unload` of a /Library/Launch{Daemons,Agents} plist (admin prompt).
    @discardableResult
    func unInstallPlist(_ plist: String) -> Bool {
        guard Self.isLaunchdPlistPath(plist) else { return false }
        guard FileManager.default.fileExists(atPath: plist) else { return false }
        return KXPrivileged.run(shellCommand: "/bin/launchctl unload \(KXPrivileged.quote(plist))")
    }

    func unInstallPlist(_ plist: String, block: (@Sendable (Bool) -> Void)?) {
        queue.async { block?(self.unInstallPlist(plist)) }
    }

    private static func kextPath(bundleId: String) -> String? {
        for dir in ["/Library/Extensions", "/Library/StagedExtensions/Library/Extensions"] {
            guard let items = try? FileManager.default.contentsOfDirectory(atPath: dir) else { continue }
            for item in items where item.hasSuffix(".kext") {
                let path = (dir as NSString).appendingPathComponent(item)
                if Bundle(path: path)?.bundleIdentifier == bundleId { return path }
            }
        }
        return nil
    }

    /// Unloads (kmutil) and deletes a kext by bundle id (admin prompt).
    @discardableResult
    func uninstallKextWithBundleId(_ kext: String) -> Bool {
        guard Self.isValidLabel(kext) else { return false }
        guard let path = Self.kextPath(bundleId: kext) else { return false }
        return KXPrivileged.run(shellCommand: "/usr/bin/kmutil unload -b \(KXPrivileged.quote(kext)) 2>/dev/null; /bin/rm -rf -- \(KXPrivileged.quote(path))")
    }

    func uninstallKextWithBundleId(_ kext: String, block: (@Sendable (Bool) -> Void)?) {
        queue.async { block?(self.uninstallKextWithBundleId(kext)) }
    }

    /// Unloads and deletes a kext at `/Library/Extensions/…` or `/Library/Application Support/…`.
    @discardableResult
    func uninstallKextWithPath(_ kext: String) -> Bool {
        let resolved = ((kext as NSString).standardizingPath as NSString).resolvingSymlinksInPath
        guard !kext.contains(".."),
              resolved.hasPrefix("/Library/Extensions/") || resolved.hasPrefix("/Library/Application Support/"),
              FileManager.default.fileExists(atPath: kext) else { return false }
        var cmd = ""
        if let id = Bundle(path: kext)?.bundleIdentifier, Self.isValidLabel(id) {
            cmd = "/usr/bin/kmutil unload -b \(KXPrivileged.quote(id)) 2>/dev/null; "
        }
        cmd += "/bin/rm -rf -- \(KXPrivileged.quote(kext))"
        return KXPrivileged.run(shellCommand: cmd)
    }

    func uninstallKextWithPath(_ kext: String, block: (@Sendable (Bool) -> Void)?) {
        queue.async { block?(self.uninstallKextWithPath(kext)) }
    }

    /// `pkgutil --forget <id>` (admin prompt).
    @discardableResult
    func removePkgInfoWithBundleId(_ bundleId: String) -> Bool {
        guard Self.isValidLabel(bundleId) else { return false }
        return KXPrivileged.run(shellCommand: "/usr/sbin/pkgutil --forget \(KXPrivileged.quote(bundleId))")
    }

    func removePkgInfoWithBundleId(_ bundleId: String, block: (@Sendable (Bool) -> Void)?) {
        queue.async { block?(self.removePkgInfoWithBundleId(bundleId)) }
    }

    /// Deletes the user's login item(s) named `loginItem` via System Events (no admin needed).
    /// Do not call on the main thread with a long-running UI; AppleScript is slow.
    @discardableResult
    func removeLoginItem(_ loginItem: String) -> Bool {
        guard !loginItem.isEmpty else { return false }
        let escaped = loginItem.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let source = "tell application \"System Events\" to delete every login item whose name is \"\(escaped)\""
        var ok = false
        let work = {
            var error: NSDictionary?
            _ = NSAppleScript(source: source)?.executeAndReturnError(&error)
            ok = error == nil
        }
        if Thread.isMainThread { work() } else { DispatchQueue.main.sync(execute: work) }
        return ok
    }

    func removeLoginItem(_ loginItem: String, block: (@Sendable (Bool) -> Void)?) {
        queue.async { block?(self.removeLoginItem(loginItem)) }
    }

    /// Rewrites the "# koix fw filter" section of /etc/pf.conf and reloads pf (admin prompt).
    @discardableResult
    func setKoiXCleanerFirewallPortPF(_ strTcpPort: String, udpPort strUdpPort: String) -> Bool {
        let allowed = CharacterSet(charactersIn: "0123456789, ")
        guard strTcpPort.unicodeScalars.allSatisfy({ allowed.contains($0) }),
              strUdpPort.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return false }
        let pfFile = "/etc/pf.conf"
        var pf = (try? String(contentsOfFile: pfFile, encoding: .utf8)) ?? ""
        if let begin = pf.range(of: "# koix fw filter begin"), let end = pf.range(of: "# koix fw filter end"), begin.lowerBound < end.upperBound {
            pf.removeSubrange(begin.lowerBound..<end.upperBound)
        }
        if !strTcpPort.isEmpty || !strUdpPort.isEmpty {
            var filter = pf.hasSuffix("\n") || pf.isEmpty ? "# koix fw filter begin\n" : "\n# koix fw filter begin\n"
            if !strTcpPort.isEmpty {
                filter += "koixtcpports = \"{ \(strTcpPort) }\"\nblock drop in proto tcp from any port $koixtcpports to any\n"
            }
            if !strUdpPort.isEmpty {
                filter += "koixudpports = \"{ \(strUdpPort) }\"\nblock drop in proto udp from any port $koixudpports to any\n"
            }
            filter += "# koix fw filter end"
            pf += filter
        }
        let tmp = (NSTemporaryDirectory() as NSString).appendingPathComponent("koix-pf-\(UUID().uuidString).conf")
        guard (try? pf.write(toFile: tmp, atomically: true, encoding: .utf8)) != nil else { return false }
        defer { try? FileManager.default.removeItem(atPath: tmp) }
        return KXPrivileged.run(shellCommand: "/bin/cat \(KXPrivileged.quote(tmp)) > \(pfFile) && /sbin/pfctl -ef \(pfFile) 2>/dev/null; true")
    }

    func setKoiXCleanerFirewallPortPF(_ strTcpPort: String, udpPort strUdpPort: String, block: (@Sendable (Bool) -> Void)?) {
        queue.async { block?(self.setKoiXCleanerFirewallPortPF(strTcpPort, udpPort: strUdpPort)) }
    }

    /// `launchctl enable system/<label>` + `load <path>` (admin prompt).
    @discardableResult
    func enableLaunchSystemWithFilePath(_ path: String, label: String) -> Bool {
        guard Self.isLaunchdPlistPath(path), Self.isValidLabel(label), FileManager.default.fileExists(atPath: path) else { return false }
        return KXPrivileged.run(shellCommand: "/bin/launchctl enable \(KXPrivileged.quote("system/" + label)) && /bin/launchctl load \(KXPrivileged.quote(path))")
    }

    func enableLaunchSystemAsyncWithFilePath(_ path: String, label: String, block: (@Sendable (Int32) -> Void)?) {
        queue.async { block?(self.enableLaunchSystemWithFilePath(path, label: label) ? 1 : 0) }
    }

    /// `launchctl disable system/<label>` + `unload <path>` (admin prompt).
    @discardableResult
    func disableLaunchSystemWithFilePath(_ path: String, label: String) -> Bool {
        guard Self.isLaunchdPlistPath(path), Self.isValidLabel(label), FileManager.default.fileExists(atPath: path) else { return false }
        return KXPrivileged.run(shellCommand: "/bin/launchctl disable \(KXPrivileged.quote("system/" + label)) && /bin/launchctl unload \(KXPrivileged.quote(path))")
    }

    func disableLaunchSystemAsyncWithFilePath(_ path: String, label: String, block: (@Sendable (Int32) -> Void)?) {
        queue.async { block?(self.disableLaunchSystemWithFilePath(path, label: label) ? 1 : 0) }
    }

    /// Whether `label` is loaded in the system launchd domain (`launchctl print system/<label>`).
    func getLaunchSystemStatusWithlabel(_ label: String) -> Bool {
        guard Self.isValidLabel(label) else { return false }
        return KXShellExcuteHelper.run("/bin/launchctl", ["print", "system/" + label], timeout: 10).status == 0
    }

    // MARK: - Hardware sensors (were read by the root daemon through SMC)

    /// Not available without the daemon: calls back with an empty array.
    func getFanSpeeds(_ completion: @escaping @Sendable ([Double]) -> Void) { queue.async { completion([]) } }
    /// Not available without the daemon: calls back with an empty array.
    func getCPUTemperature(_ completion: @escaping @Sendable ([Double]) -> Void) { queue.async { completion([]) } }

    // MARK: - Daemon lifecycle (no daemon in KoiX Swift)

    @discardableResult
    func unInstallMagican() -> Int32 { 0 }
    func unInstallMagicanAsync(_ block: (@Sendable (Int32) -> Void)?) { block?(0) }
    @discardableResult
    func notiflyClientExit() -> Int32 { 0 }
    func notiflyClientExitAsync(_ block: (@Sendable (Int32) -> Void)?) { block?(0) }

    func getFullDiskAccessForDaemon() -> KXFullDiskAuthorationStatus {
        KXFullDiskAccessManager.getFullDiskAuthorationStatusWithoutLog()
    }
}

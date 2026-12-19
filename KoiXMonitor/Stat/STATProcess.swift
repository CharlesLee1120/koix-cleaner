// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// User-space port of McCoreFunction processInfo:totalMemory: / killProcessByID:
/// (the daemon's CmcGetProcessInfo + McProcessInfo pack/calcCpuUsage).
/// Without root, memory / CPU time / thread count are only available for processes the
/// user may inspect (their own); other processes are still listed with zero values,
/// like the daemon did when task_for_pid failed.
enum STATProcess {
    private static let lock = NSLock()
    private nonisolated(unsafe) static var previous: [Int32: STATProcessInfoData] = [:]
    private nonisolated(unsafe) static var userNames: [uid_t: String] = [:]
    private static let queue = DispatchQueue(label: "org.koix.cleaner.monitor.processinfo", qos: .utility)

    /// Sync, user space.
    static func processInfo() -> [STATProcessInfoData] {
        lock.lock(); defer { lock.unlock() }
        let list = collect()
        // calcCpuUsage
        for data in list {
            data.cpuUsage = 0
            if let prev = previous[data.pid], prev.cpuTime < data.cpuTime, data.currentTime > prev.currentTime {
                data.cpuUsage = Float(data.cpuTime - prev.cpuTime) / Float(data.currentTime - prev.currentTime)
            }
        }
        previous = Dictionary(list.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        return list
    }

    /// Async on a background queue; completion runs on that queue (like the original block API).
    static func processInfo(completion: @escaping @Sendable ([STATProcessInfoData]) -> Void) {
        queue.async { completion(processInfo()) }
    }

    /// Port of killProcessByID: SIGKILL, never the own process (the daemon refused to kill itself),
    /// never pid 0 / launchd. Falls back to an administrator prompt only when the process belongs to
    /// another user (EPERM).
    @discardableResult
    static func killProcess(_ pid: Int32) -> Bool {
        guard pid > 1, pid != getpid() else { return false }
        if kill(pid, SIGKILL) == 0 { return true }
        guard errno == EPERM else { return false }
        return STATPrivileged.run("/bin/kill -9 \(pid)")
    }

    // MARK: - Collection (CmcGetProcessInfo / McGetProcessAllInfo)

    private static func allKinfo() -> [kinfo_proc] {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 0 else { return [] }
        size *= 2
        let stride = MemoryLayout<kinfo_proc>.stride
        var procs = [kinfo_proc](repeating: kinfo_proc(), count: size / stride)
        guard sysctl(&mib, 3, &procs, &size, nil, 0) == 0 else { return [] }
        return Array(procs.prefix(size / stride))
    }

    private static func userName(_ uid: uid_t) -> String {
        if let name = userNames[uid] { return name }
        var name = "N/A"
        if let pw = getpwuid(uid), let cName = pw.pointee.pw_name { name = String(cString: cName) }
        userNames[uid] = name
        return name
    }

    private static func collect() -> [STATProcessInfoData] {
        var result: [STATProcessInfoData] = []
        var pathBuffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        for kinfo in allKinfo() {
            let pid = kinfo.kp_proc.p_pid
            let data = STATProcessInfoData()
            data.pid = pid
            data.ppid = kinfo.kp_eproc.e_ppid
            data.uid = Int32(bitPattern: kinfo.kp_eproc.e_ucred.cr_uid)
            data.pflag = kinfo.kp_proc.p_flag
            data.pUserName = userName(kinfo.kp_eproc.e_ucred.cr_uid)
            if proc_pidpath(pid, &pathBuffer, UInt32(pathBuffer.count)) > 0 {
                data.pExecutePath = String(cString: pathBuffer)
            } else {
                data.pExecutePath = ""
            }
            data.pName = (data.pExecutePath ?? "" as String).isEmpty ? "" : (data.pExecutePath! as NSString).lastPathComponent

            var task = proc_taskinfo()
            let taskSize = Int32(MemoryLayout<proc_taskinfo>.size)
            if proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &task, taskSize) == taskSize {
                let cpuNs = STATTime.machToNanoseconds(task.pti_total_user) + STATTime.machToNanoseconds(task.pti_total_system)
                data.cpuTime = cpuNs / 1000
                data.currentTime = STATTime.wallMicroseconds()
                data.threadCount = task.pti_threadnum
                data.resident_size = task.pti_resident_size
                data.virtual_size = task.pti_virtual_size
            } else {
                var usage = rusage_info_v2()
                let ok = withUnsafeMutablePointer(to: &usage) { pointer -> Bool in
                    pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                        proc_pid_rusage(pid, RUSAGE_INFO_V2, $0) == 0
                    }
                }
                if ok {
                    let cpuNs = STATTime.machToNanoseconds(usage.ri_user_time) + STATTime.machToNanoseconds(usage.ri_system_time)
                    data.cpuTime = cpuNs / 1000
                    data.currentTime = STATTime.wallMicroseconds()
                    data.resident_size = usage.ri_resident_size
                }
            }
            // pack_process_info keeps only processes with an executable name
            if let name = data.pName, !name.isEmpty { result.append(data) }
        }
        return result
    }
}

// MARK: - nettop (KXNetTopHelp) + KXNetworkSpeedCalculator

enum STATNetTop {
    /// Runs `nettop -P -l 1 -J bytes_in,bytes_out -x` and returns pid -> [UP, DOWN] byte totals.
    static func processNetInfo() -> [Int32: [String: Double]] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/nettop")
        process.arguments = ["-P", "-l", "1", "-J", "bytes_in,bytes_out", "-x"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
        } catch {
            NSLog("[STATNetTop] nettop failed to launch: \(error)")
            return [:]
        }
        // Read before waiting so a large output cannot fill the pipe and block nettop.
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            NSLog("[STATNetTop] nettop command failed with status: \(process.terminationStatus)")
            return [:]
        }
        return parse(String(decoding: data, as: UTF8.self))
    }

    /// Port of parseNetTrafficWihtNetTopOutput ("ProcessName.PID bytes_in bytes_out").
    static func parse(_ output: String) -> [Int32: [String: Double]] {
        var result: [Int32: [String: Double]] = [:]
        for line in output.split(separator: "\n") {
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard parts.count >= 3 else { continue }
            let nameWithPid = parts[parts.count - 3]
            guard let dot = nameWithPid.lastIndex(of: ".") else { continue }
            guard let pid = Int32(nameWithPid[nameWithPid.index(after: dot)...]), pid > 0 else { continue }
            let bytesIn = Double(parts[parts.count - 2]) ?? 0
            let bytesOut = Double(parts[parts.count - 1]) ?? 0
            if bytesIn > 0 || bytesOut > 0 {
                result[pid] = [STATNetKey.up: bytesOut, STATNetKey.down: bytesIn]
            }
        }
        return result
    }
}

/// Port of KXNetworkSpeedCalculator. `nettop -l 1` takes about 5 s on current macOS, so unlike the
/// original (which ran it inline on the stat loop) nettop runs on a background queue and
/// `calculateNetworkSpeed()` returns the speeds computed from the two latest finished runs
/// without blocking. The first calls return an empty dictionary, like the original's first call.
/// `@unchecked Sendable`: all state is guarded by `lock`; sampling runs on `queue`.
final class STATNetworkSpeedCalculator: @unchecked Sendable {
    static let shared = STATNetworkSpeedCalculator()

    private var previous: [Int32: [String: Double]]?
    private var lastUpdateTime: TimeInterval = 0
    private var latestSpeed: [Int32: [String: Double]] = [:]
    private var running = false
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "org.koix.cleaner.monitor.nettop", qos: .utility)

    /// pid -> [UP, DOWN] in bytes/s (only processes with traffic).
    static func calculateNetworkSpeed() -> [Int32: [String: Double]] {
        shared.calculate()
    }

    static func reset() {
        shared.lock.lock()
        shared.previous = nil
        shared.lastUpdateTime = 0
        shared.latestSpeed = [:]
        shared.lock.unlock()
    }

    private func calculate() -> [Int32: [String: Double]] {
        lock.lock(); defer { lock.unlock() }
        if !running {
            running = true
            queue.async { [weak self] in
                let current = STATNetTop.processNetInfo()
                self?.update(with: current, at: Date().timeIntervalSince1970)
            }
        }
        return latestSpeed
    }

    private func update(with current: [Int32: [String: Double]], at now: TimeInterval) {
        lock.lock(); defer { lock.unlock() }
        running = false
        guard let previous, lastUpdateTime != 0 else {
            self.previous = current
            lastUpdateTime = now
            return
        }
        let interval = now - lastUpdateTime
        guard interval > 0 else { return }
        var result: [Int32: [String: Double]] = [:]
        for (pid, cur) in current {
            guard let prev = previous[pid],
                  let curUp = cur[STATNetKey.up], let curDown = cur[STATNetKey.down],
                  let prevUp = prev[STATNetKey.up], let prevDown = prev[STATNetKey.down] else { continue }
            let up = max(0, (curUp - prevUp) / interval)
            let down = max(0, (curDown - prevDown) / interval)
            if up > 0 || down > 0 { result[pid] = [STATNetKey.up: up, STATNetKey.down: down] }
        }
        self.previous = current
        lastUpdateTime = now
        latestSpeed = result
    }
}

// MARK: - KXSampleStorage

final class STATSampleStorage {
    private let lock = NSLock()
    private var _originProcessInfoArray: [STATProcessInfoData] = []
    private var _processInfoArray: [STATProcessInfoData] = []
    private var _isProcessPortStat = false

    var originProcessInfoArray: [STATProcessInfoData] {
        lock.lock(); defer { lock.unlock() }
        return _originProcessInfoArray
    }

    var processInfoArray: [STATProcessInfoData] {
        lock.lock(); defer { lock.unlock() }
        return _processInfoArray
    }

    var isProcessPortStat: Bool {
        lock.lock(); defer { lock.unlock() }
        return _isProcessPortStat
    }

    func setProcessPortStat(_ isStat: Bool) {
        lock.lock(); defer { lock.unlock() }
        _isProcessPortStat = isStat
        if !isStat { _originProcessInfoArray = [] }
    }

    func sample() {
        let myPid = getpid()
        var pidMap: [Int32: STATProcessInfoData] = [:]
        var nameMap: [String: STATProcessInfoData] = [:]
        var childProcesses: [STATProcessInfoData] = []

        let processArray = STATProcess.processInfo()
        var sample: [STATProcessInfoData] = []
        for info in processArray {
            let pid = info.pid
            if pid == myPid { continue }
            let app = NSRunningApplication(processIdentifier: pid)
            // own apps (monitor and main app)
            if let bundleId = app?.bundleIdentifier, bundleId.hasPrefix(KXConstants.mainBundleID) { continue }
            if ((info.pExecutePath ?? "") as NSString).lastPathComponent == "KoiXDaemon" { continue }
            if NSRunningApplication(processIdentifier: info.ppid) != nil {
                childProcesses.append(info)
                continue
            }
            if info.pName == "com.apple.WebKit.Networking" {
                childProcesses.append(info)
                continue
            }
            if let name = app?.localizedName { nameMap[name] = info }
            pidMap[pid] = info
            sample.append(info)
        }
        if isProcessPortStat {
            lock.lock(); _originProcessInfoArray = processArray; lock.unlock()
        }

        let flowSpeed = STATNetworkSpeedCalculator.calculateNetworkSpeed()
        for info in sample {
            let flow = flowSpeed[info.pid]
            info.upSpeed = flow?[STATNetKey.up] ?? 0
            info.downSpeed = flow?[STATNetKey.down] ?? 0
        }

        for child in childProcesses {
            var parent: STATProcessInfoData?
            if child.pName == "com.apple.WebKit.Networking" {
                let localizedName = NSRunningApplication(processIdentifier: child.pid)?.localizedName
                if let parentName = Self.removingNetworkingSuffix(localizedName) {
                    parent = nameMap[parentName]
                    if parent == nil { NSLog("Warning: Failed to find parent process for localizedName: \(localizedName ?? "")") }
                }
            } else {
                parent = pidMap[child.ppid]
            }
            guard let parent else { continue }
            parent.cpuUsage += child.cpuUsage
            parent.resident_size += child.resident_size
            if let flow = flowSpeed[child.pid] {
                parent.upSpeed += flow[STATNetKey.up] ?? 0
                parent.downSpeed += flow[STATNetKey.down] ?? 0
            }
        }

        lock.lock(); _processInfoArray = sample; lock.unlock()
    }

    private static func removingNetworkingSuffix(_ string: String?) -> String? {
        guard let string else { return nil }
        guard let range = string.range(of: "Networking", options: [.backwards, .caseInsensitive]),
              range.upperBound == string.endIndex else { return nil }
        return String(string[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
    }
}

// MARK: - Process memory statistics

/// Every 5 s, the resident memory of each process aggregated with all its descendants
/// (the "real memory" of Activity Monitor). Only `pid` and `resident_size` are filled.
/// `timer` is only touched on the main thread and `_topMemoryArray` only under `lock`.
final class STATMemoryTop: @unchecked Sendable {
    static let shared = STATMemoryTop()

    private var timer: Timer?
    private var _topMemoryArray: [STATProcessInfoData] = []
    private let lock = NSLock()

    var topMemoryArray: [STATProcessInfoData] {
        lock.lock(); defer { lock.unlock() }
        return _topMemoryArray
    }

    func startStatMemory() {
        guard Thread.isMainThread else { return DispatchQueue.main.async { self.startStatMemory() } }
        timer?.invalidate()
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in self?.memoryTopRepeater() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        timer.fire()
    }

    func stopStatMemory() {
        guard Thread.isMainThread else { return DispatchQueue.main.async { self.stopStatMemory() } }
        timer?.invalidate()
        timer = nil
    }

    private func memoryTopRepeater() {
        DispatchQueue.global(qos: .default).async { [weak self] in
            let begin = Date()
            var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
            var len = 0
            guard sysctl(&mib, 4, nil, &len, nil, 0) == 0, len > 0 else { return }
            len *= 2
            let stride = MemoryLayout<kinfo_proc>.stride
            var procs = [kinfo_proc](repeating: kinfo_proc(), count: len / stride)
            guard sysctl(&mib, 4, &procs, &len, nil, 0) == 0 else { return }
            let count = len / stride

            var pidToPpid: [Int32: Int32] = [:]
            var pidToRss: [Int32: UInt64] = [:]
            for i in 0..<count {
                let pid = procs[i].kp_proc.p_pid
                pidToPpid[pid] = procs[i].kp_eproc.e_ppid
                var task = proc_taskinfo()
                let size = Int32(MemoryLayout<proc_taskinfo>.size)
                if proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &task, size) > 0 {
                    pidToRss[pid] = task.pti_resident_size
                }
            }

            var children: [Int32: [Int32]] = [:]
            for (pid, ppid) in pidToPpid { children[ppid, default: []].append(pid) }

            // post-order traversal with an explicit stack
            var aggregated: [Int32: UInt64] = [:]
            var visited = Set<Int32>()
            var stack: [(Int32, Bool)] = []
            for pid in pidToRss.keys where !visited.contains(pid) {
                stack.append((pid, false))
                while let (current, processed) = stack.popLast() {
                    if !processed {
                        if visited.contains(current) { continue }
                        stack.append((current, true))
                        for child in (children[current] ?? []).reversed() where !visited.contains(child) {
                            stack.append((child, false))
                        }
                    } else {
                        if visited.contains(current) { continue }
                        visited.insert(current)
                        var total = pidToRss[current] ?? 0
                        for child in children[current] ?? [] { total &+= aggregated[child] ?? 0 }
                        aggregated[current] = total
                    }
                }
            }

            let result: [STATProcessInfoData] = aggregated.map { pid, rss in
                let data = STATProcessInfoData()
                data.pid = pid
                data.resident_size = rss
                return data
            }
            DispatchQueue.main.async {
                NSLog("Process count: \(result.count), Time cost: \(String(format: "%.2f", Date().timeIntervalSince(begin) * 1000))ms")
                guard let self else { return }
                self.lock.lock(); self._topMemoryArray = result; self.lock.unlock()
            }
        }
    }
}

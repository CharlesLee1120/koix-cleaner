// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of McProcessInfoData (KXCoreFunction).
final class STATProcessInfoData: NSObject {
    var pid: Int32 = 0
    var ppid: Int32 = 0
    var uid: Int32 = 0
    var pflag: Int32 = 0
    var threadCount: Int32 = 0
    var pUserName: String?
    var pName: String?
    var pExecutePath: String?
    var iconImage: NSImage?
    /// Total CPU time in microseconds.
    var cpuTime: UInt64 = 0
    /// Wall clock time of the sample in microseconds.
    var currentTime: UInt64 = 0
    /// 1.0 == one core fully busy (same scale as the original).
    var cpuUsage: Float = 0
    var resident_size: UInt64 = 0
    var virtual_size: UInt64 = 0
    var upSpeed: Double = 0
    var downSpeed: Double = 0

    override init() { super.init() }

    override var description: String {
        "<STATProcessInfoData pid=\(pid) ppid=\(ppid) name=\(pName ?? "-") cpu=\(cpuUsage) rss=\(resident_size)>"
    }
}

/// Port of McStatInfoConst.h notification names. Posted on NotificationCenter.default;
/// `object` is a `[String: Any]` with the original dictionary keys.
enum STATNotification {
    static let cpu = Notification.Name("StatCPUInfoNotification")
    static let memory = Notification.Name("StatMemoryInfoNotification")
    static let network = Notification.Name("StatNetworkInfoNotification")
    static let temperature = Notification.Name("StatTempCpuInfoNotification")
    static let fan = Notification.Name("StatFanCpuInfoNotification")
    static let disk = Notification.Name("StatDiskInfoNotification")
    static let gpu = Notification.Name("StatGpuInfoNotification")
    /// Posted (object: SMC data type string) when a fan sensor cannot be read (original "SensorError").
    static let sensorError = Notification.Name("SensorError")
}

/// Keys of the per-process network dictionaries (kUpNetKey / kDownNetKey).
enum STATNetKey {
    static let up = "UP"
    static let down = "DOWN"
}

/// Small time helpers shared by the stat classes.
enum STATTime {
    private static let timebase: mach_timebase_info_data_t = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return info
    }()

    /// Port of McGetAbsoluteNanosec.
    static func absoluteNanoseconds() -> UInt64 {
        machToNanoseconds(mach_absolute_time())
    }

    /// Converts mach absolute time units (e.g. proc_taskinfo times on Apple silicon) to nanoseconds.
    static func machToNanoseconds(_ value: UInt64) -> UInt64 {
        guard timebase.denom != 0 else { return value }
        if timebase.numer == timebase.denom { return value }
        let (high, low) = value.multipliedFullWidth(by: UInt64(timebase.numer))
        let (q, _) = UInt64(timebase.denom).dividingFullWidth((high, low))
        return q
    }

    /// Current wall clock time in microseconds (gettimeofday, like TIMEVAL_TO_UINT64).
    static func wallMicroseconds() -> UInt64 {
        var tv = timeval()
        gettimeofday(&tv, nil)
        return UInt64(tv.tv_sec) * 1_000_000 + UInt64(tv.tv_usec)
    }
}

/// Runs a shell command as root after the standard macOS administrator prompt.
/// Used only for actions the user explicitly triggered (kill a protected process, purge memory)
/// when the user-space attempt failed. Callable from any thread (KXPrivileged hops to main).
enum STATPrivileged {
    /// Delegates to the shared admin prompt (Shared/Common/Ported/KXPrivileged).
    @discardableResult
    static func run(_ shellCommand: String) -> Bool {
        KXPrivileged.run(shellCommand: shellCommand)
    }
}

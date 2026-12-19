// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import IOKit
import IOKit.ps
import DiskArbitration
import SystemConfiguration

// Ports of McCpuInfo / McMemoryInfo / McNetInfo / McDiskInfo / McGpuInfo
// and their Cmc* helpers. These are not thread-safe on their own; STATMonitorFunction
// serialises access.

// MARK: - CPU (McCpuInfo + CmcProcessor)

final class STATCpuInfo {
    private(set) var loadAverage: [Double]?
    private(set) var processCount: Int?
    private(set) var threadCount: Int?
    private(set) var cpuCount: Int = 0
    private(set) var cpuBrandStr: String?
    /// user / system / idle / nice per cpu (CPU_STATE_MAX = 4).
    private var cpuTicks: [UInt32] = []

    init() {
        updateLoadAverage()
        updateProcessCount()
        updateThreadCount()
        updateCpuCount()
        updateCpuBrandStr()
        cpuTicks = Array(repeating: 0, count: cpuCount * 4)
        _ = updateCpuTicks()
    }

    @discardableResult
    func updateLoadAverage() -> [Double]? {
        var avg = [Double](repeating: 0, count: 3)
        guard getloadavg(&avg, 3) == 3 else { return nil }
        loadAverage = avg
        return avg
    }

    private func processSetLoadInfo() -> processor_set_load_info? {
        var defaultSet = processor_set_name_t()
        guard processor_set_default(mach_host_self(), &defaultSet) == KERN_SUCCESS else { return nil }
        var info = processor_set_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<processor_set_load_info>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                processor_set_statistics(defaultSet, PROCESSOR_SET_LOAD_INFO, $0, &count)
            }
        }
        mach_port_deallocate(mach_task_self_, defaultSet)
        return kr == KERN_SUCCESS ? info : nil
    }

    @discardableResult
    func updateProcessCount() -> Int? {
        guard let info = processSetLoadInfo() else { return nil }
        processCount = Int(info.task_count)
        return processCount
    }

    @discardableResult
    func updateThreadCount() -> Int? {
        guard let info = processSetLoadInfo() else { return nil }
        threadCount = Int(info.thread_count)
        return threadCount
    }

    @discardableResult
    func updateCpuCount() -> Int {
        var ncpu: Int32 = 0
        var size = MemoryLayout<Int32>.size
        var mib: [Int32] = [CTL_HW, HW_NCPU]
        if sysctl(&mib, 2, &ncpu, &size, nil, 0) == 0 { cpuCount = Int(ncpu) }
        return cpuCount
    }

    @discardableResult
    func updateCpuBrandStr() -> String? {
        cpuBrandStr = STATSysctl.string("machdep.cpu.brand_string")
        return cpuBrandStr
    }

    func updateCpuTicks() -> Bool {
        var count: natural_t = 0
        var infoArray: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &count, &infoArray, &infoCount) == KERN_SUCCESS,
              let infoArray else { return false }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: infoArray),
                          vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride))
        }
        let states = Int(CPU_STATE_MAX)
        let total = min(Int(count), cpuCount)
        if cpuTicks.count != cpuCount * states { cpuTicks = Array(repeating: 0, count: cpuCount * states) }
        for cpu in 0..<total {
            for state in 0..<states {
                cpuTicks[cpu * states + state] = UInt32(bitPattern: infoArray[cpu * states + state])
            }
        }
        return true
    }

    /// Port of GetCpuUsage: per cpu user/system/idle fractions followed by the totals.
    func getCpuUsage() -> [NSNumber]? {
        guard cpuCount > 0, !cpuTicks.isEmpty else { return nil }
        let old = cpuTicks
        guard updateCpuTicks() else { return nil }
        var result: [NSNumber] = []
        result.reserveCapacity(cpuCount * 3 + 3)
        var allUser: Float = 0, allSystem: Float = 0, allIdle: Float = 0, allTotal: Float = 0
        for i in 0..<cpuCount {
            // CPU_STATE_USER 0, SYSTEM 1, IDLE 2, NICE 3
            let user = Float(cpuTicks[i * 4] &- old[i * 4]) + Float(cpuTicks[i * 4 + 3] &- old[i * 4 + 3])
            let system = Float(cpuTicks[i * 4 + 1] &- old[i * 4 + 1])
            let idle = Float(cpuTicks[i * 4 + 2] &- old[i * 4 + 2])
            let total = user + system + idle
            allUser += user; allSystem += system; allIdle += idle; allTotal += total
            if total == 0 {
                result += [0, 0, 0].map { NSNumber(value: Float($0)) }
            } else {
                result += [user / total, system / total, idle / total].map { NSNumber(value: $0) }
            }
        }
        if allTotal == 0 {
            result += [0, 0, 0].map { NSNumber(value: Float($0)) }
        } else {
            result += [allUser / allTotal, allSystem / allTotal, allIdle / allTotal].map { NSNumber(value: $0) }
        }
        return result
    }
}

enum STATSysctl {
    static func string(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(cString: buffer)
    }

    static func uint64(_ name: String) -> UInt64? {
        var value: UInt64 = 0
        var size = MemoryLayout<UInt64>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        return value
    }
}

// MARK: - Memory (McMemoryInfo + CmcMemory)

final class STATMemoryInfo {
    /// 0 free, 1 inactive, 2 active, 3 wired, 4 physical total, 5 available (total - active - wired - compressed).
    private(set) var physMemInfo: [NSNumber]?
    private(set) var memSpeed: String?
    private(set) var memType: String?
    /// pagein bytes, pageout bytes, pagein speed, pageout speed.
    private(set) var pageInfo: [NSNumber]?

    private var lastUpdateTime: Double = 0
    private var oldPagein: UInt64 = 0
    private var oldPageout: UInt64 = 0
    private nonisolated(unsafe) static var totalMemory: UInt64 = 0

    init() {
        _ = updatePhysMemInfo()
        _ = updateMemSpeedType()
    }

    /// Port of CmcGetPhysMemoryInfo2.
    static func physMemoryInfo() -> (info: [UInt64], pageIO: [UInt64])? {
        if totalMemory == 0 {
            var mib: [Int32] = [CTL_HW, HW_MEMSIZE]
            var total: UInt64 = 0
            var size = MemoryLayout<UInt64>.size
            guard sysctl(&mib, 2, &total, &size, nil, 0) == 0 else { return nil }
            totalMemory = total
        }
        var pageSize: vm_size_t = 0
        guard host_page_size(mach_host_self(), &pageSize) == KERN_SUCCESS else { return nil }
        var stat = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &stat) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return nil }
        let page = UInt64(pageSize)
        let used = (UInt64(stat.active_count) + UInt64(stat.wire_count) + UInt64(stat.compressor_page_count)) * page
        let info: [UInt64] = [
            UInt64(stat.free_count) * page,
            UInt64(stat.inactive_count) * page,
            UInt64(stat.active_count) * page,
            UInt64(stat.wire_count) * page,
            totalMemory,
            totalMemory > used ? totalMemory - used : 0,
        ]
        return (info, [UInt64(stat.pageins) * page, UInt64(stat.pageouts) * page])
    }

    func updatePhysMemInfo() -> Bool {
        let now = Double(STATTime.absoluteNanoseconds()) / 1_000_000_000
        guard let (info, pageIO) = Self.physMemoryInfo() else { return false }
        var pageinSpeed = 0.0, pageoutSpeed = 0.0
        if lastUpdateTime != 0, now > lastUpdateTime {
            pageinSpeed = Double(Int64(bitPattern: pageIO[0] &- oldPagein)) / (now - lastUpdateTime)
            pageoutSpeed = Double(Int64(bitPattern: pageIO[1] &- oldPageout)) / (now - lastUpdateTime)
        }
        oldPagein = pageIO[0]
        oldPageout = pageIO[1]
        lastUpdateTime = now
        pageInfo = [NSNumber(value: pageIO[0]), NSNumber(value: pageIO[1]),
                    NSNumber(value: pageinSpeed), NSNumber(value: pageoutSpeed)]
        physMemInfo = info.map { NSNumber(value: $0) }
        return true
    }

    /// Port of CmcGetMemoryType: reads dimm-types / dimm-speeds of the "memory" device tree node.
    func updateMemSpeedType() -> Bool {
        let root = IORegistryGetRootEntry(kIOMainPortDefault)
        defer { IOObjectRelease(root) }
        var iterator: io_iterator_t = 0
        guard IORegistryEntryCreateIterator(root, kIODeviceTreePlane, IOOptionBits(kIORegistryIterateRecursively), &iterator) == KERN_SUCCESS else {
            return false
        }
        defer { IOObjectRelease(iterator) }
        var device = IOIteratorNext(iterator)
        while device != 0 {
            defer { IOObjectRelease(device); device = IOIteratorNext(iterator) }
            var className = [CChar](repeating: 0, count: 128)
            guard IOObjectGetClass(device, &className) == KERN_SUCCESS, String(cString: className) == "IOService" else { continue }
            var entryName = [CChar](repeating: 0, count: 128)
            guard IORegistryEntryGetName(device, &entryName) == KERN_SUCCESS, String(cString: entryName) == "memory" else { continue }
            var props: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(device, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                  let dict = props?.takeRetainedValue() as? [String: Any] else { return false }
            if let speeds = dict["dimm-speeds"] as? Data, let types = dict["dimm-types"] as? Data {
                memSpeed = Self.firstCString(speeds)
                memType = Self.firstCString(types)
                return true
            }
            return false
        }
        return false
    }

    private static func firstCString(_ data: Data) -> String {
        let bytes = data.prefix { $0 != 0 }
        return String(decoding: bytes, as: UTF8.self)
    }
}

// MARK: - Network (McNetInfo + CmcNetSysctl)

final class STATNetInfo {
    private(set) var packetsRecv: UInt64?
    private(set) var packetsSend: UInt64?
    private(set) var bytesRecv: UInt64?
    private(set) var bytesSend: UInt64?
    private(set) var netLocation: String?
    private(set) var interfaceName: String?
    private(set) var userDefName: String?
    private(set) var ipAddr: String?
    private(set) var hardware: String?
    private(set) var ssidName: String?
    private(set) var interfaceType: String?
    private(set) var displayName: String?

    private var lastUpdateTime: Double = 0
    private var store: SCDynamicStore?

    init() {
        _ = updatePacketsInfo()
    }

    /// Port of CmcGetNetPacketsInfo (NET_RT_IFLIST2, physical interfaces first, fallback to all non-local).
    static func netPacketsInfo() -> (pRecv: UInt64, pSend: UInt64, bRecv: UInt64, bSend: UInt64)? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var len = 0
        guard sysctl(&mib, 6, nil, &len, nil, 0) == 0, len > 0 else { return nil }
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: len, alignment: 8)
        defer { buffer.deallocate() }
        guard sysctl(&mib, 6, buffer, &len, nil, 0) == 0 else { return nil }

        func sum(_ accept: (Int32) -> Bool) -> (UInt64, UInt64, UInt64, UInt64) {
            var pr: UInt64 = 0, ps: UInt64 = 0, br: UInt64 = 0, bs: UInt64 = 0
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= len {
                let ifm = (buffer + offset).loadUnaligned(as: if_msghdr.self)
                let msgLen = Int(ifm.ifm_msglen)
                if msgLen <= 0 { break }
                if Int32(ifm.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= len {
                    let if2m = (buffer + offset).loadUnaligned(as: if_msghdr2.self)
                    if accept(Int32(if2m.ifm_data.ifi_type)) {
                        ps &+= if2m.ifm_data.ifi_opackets
                        pr &+= if2m.ifm_data.ifi_ipackets
                        bs &+= if2m.ifm_data.ifi_obytes
                        br &+= if2m.ifm_data.ifi_ibytes
                    }
                }
                offset += msgLen
            }
            return (pr, ps, br, bs)
        }
        // IFT_ETHER 0x6, IFT_PPP 0x17, IFT_MODEM 0x30, IFT_CELLULAR 0xff
        var result = sum { [0x6, 0x17, 0x30, 0xff].contains($0) }
        if result.2 == 0 {
            // IFT_LOOP 0x18, IFT_GIF 0x37, IFT_STF 0x39, IFT_PKTAP 0xfe
            result = sum { ![0x18, 0x37, 0x39, 0xfe].contains($0) }
        }
        return result
    }

    func updatePacketsInfo() -> Bool {
        guard let info = Self.netPacketsInfo() else { return false }
        lastUpdateTime = Double(STATTime.absoluteNanoseconds()) / 1_000_000_000
        packetsRecv = info.pRecv
        packetsSend = info.pSend
        bytesRecv = info.bRecv
        bytesSend = info.bSend
        return true
    }

    /// index 0: download, 1: upload (B/s).
    func getNetworkSpeed() -> [NSNumber]? {
        guard let oldRecv = bytesRecv, let oldSend = bytesSend else {
            _ = updatePacketsInfo()
            return nil
        }
        let oldTime = lastUpdateTime
        guard updatePacketsInfo(), let recv = bytesRecv, let send = bytesSend else { return nil }
        var down = 0.0, up = 0.0
        if recv > oldRecv, lastUpdateTime > oldTime { down = Double(recv - oldRecv) / (lastUpdateTime - oldTime) }
        if send > oldSend, lastUpdateTime > oldTime { up = Double(send - oldSend) / (lastUpdateTime - oldTime) }
        return [NSNumber(value: down), NSNumber(value: up)]
    }

    /// Port of GetInterfaceInformation (CmcGetNetInterfaceInfo / CmcGetInterfacePref / CmcGetNetLocation).
    @discardableResult
    func getInterfaceInformation() -> Bool {
        if store == nil { store = SCDynamicStoreCreate(nil, "KoiXMonitor" as CFString, nil, nil) }
        guard let store,
              let global = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any],
              let primaryInterface = global["PrimaryInterface"] as? String,
              let primaryService = global["PrimaryService"] as? String else {
            ipAddr = nil
            return false
        }
        // A VPN service (utun) has no Setup entry: keep going so the IP address is still known.
        let setup = SCDynamicStoreCopyValue(store, "Setup:/Network/Service/\(primaryService)" as CFString) as? [String: Any]
        let userName = setup?["UserDefinedName"] as? String ?? primaryInterface
        let setupInterface = SCDynamicStoreCopyValue(store, "Setup:/Network/Service/\(primaryService)/Interface" as CFString) as? [String: Any]
        let deviceName = setupInterface?["DeviceName"] as? String ?? primaryInterface
        let hardwareName = (setupInterface?["Hardware"] as? String) ?? (setupInterface?["Type"] as? String) ?? ""
        guard let state = SCDynamicStoreCopyValue(store, "State:/Network/Interface/\(primaryInterface)/IPv4" as CFString) as? [String: Any],
              let addresses = state["Addresses"] as? [String], let ip = addresses.first else {
            ipAddr = nil
            return false
        }
        if interfaceName == deviceName, userDefName == userName, ipAddr == ip, hardware == hardwareName {
            return true // nothing changed
        }
        ipAddr = ip
        interfaceName = deviceName
        userDefName = userName
        hardware = hardwareName
        ssidName = nil
        if hardwareName.caseInsensitiveCompare("AirPort") == .orderedSame,
           let airport = SCDynamicStoreCopyValue(store, "State:/Network/Interface/\(deviceName)/\(hardwareName)" as CFString) as? [String: Any] {
            ssidName = airport["SSID_STR"] as? String
        }
        if let all = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface],
           let match = all.first(where: { (SCNetworkInterfaceGetBSDName($0) as String?) == deviceName }) {
            interfaceType = SCNetworkInterfaceGetInterfaceType(match) as String?
            displayName = SCNetworkInterfaceGetLocalizedDisplayName(match) as String?
        } else {
            return false
        }
        if let prefs = SCPreferencesCreate(nil, "KoiXMonitor" as CFString, nil),
           let set = SCNetworkSetCopyCurrent(prefs) {
            netLocation = SCNetworkSetGetName(set) as String?
        }
        return true
    }
}

// MARK: - Disk (McDiskInfo + McVolumeInfo + CmcDisk)

final class STATVolumeInfo: NSObject {
    var devName: String? = ""
    var volName: String? = ""
    var icnsPath: String? = ""
    var kindName: String? = ""
    var volPath: String? = ""
    var freeBytes: UInt64 = 0
    var totalBytes: UInt64 = 0
    var ejectable = false
    var internalDevice = false
    var networkDevice = false
    var writeble = true

    /// Same as `volPath` (the /Volumes/<name> path the volume was found at).
    var mountPath: String? {
        get { volPath }
        set { volPath = newValue }
    }

    override var description: String {
        "<STATVolumeInfo \(volName ?? "") dev=\(devName ?? "") path=\(volPath ?? "") free=\(freeBytes) total=\(totalBytes)>"
    }
}

final class STATDiskInfo {
    private var lastUpdateTime: Double = 0
    private var volumes: [String: STATVolumeInfo] = [:]
    private(set) var bytesRead: UInt64?
    private(set) var bytesWrite: UInt64?
    private var blockDrivers: [io_object_t] = []

    init() {
        _ = updateDiskReadWriteBytes()
    }

    deinit {
        blockDrivers.forEach { if $0 != 0 { IOObjectRelease($0) } }
    }

    /// Port of CmcGetFsStatByFM.
    static func fsStat(_ path: String) -> (free: UInt64, total: UInt64)? {
        guard let attrs = try? FileManager.default.attributesOfFileSystem(forPath: path) else { return nil }
        let free = (attrs[.systemFreeSize] as? NSNumber)?.uint64Value ?? 0
        let total = (attrs[.systemSize] as? NSNumber)?.uint64Value ?? 0
        return (free, total)
    }

    func getVolumesInformation() -> [STATVolumeInfo] {
        var result: [STATVolumeInfo] = []
        let root = "/Volumes"
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root)) ?? []
        for name in names {
            if name.hasPrefix(".") || name == "MobileBackups" { continue }
            if let known = volumes[name] {
                if let stat = Self.fsStat(known.volPath ?? "") {
                    known.freeBytes = stat.free
                    known.totalBytes = stat.total
                }
                result.append(known)
                continue
            }
            let path = (root as NSString).appendingPathComponent(name)
            let info = STATVolumeInfo()
            if let stat = Self.fsStat(path) {
                info.freeBytes = stat.free
                info.totalBytes = stat.total
            }
            guard Self.fillDiskDescription(path: path, into: info) else { continue }
            info.volPath = path
            if info.devName == "Disk Image" {
                let icns = (path as NSString).appendingPathComponent(".VolumeIcon.icns")
                if FileManager.default.fileExists(atPath: icns) { info.icnsPath = icns }
            }
            volumes[name] = info
            result.append(info)
        }
        return result
    }

    /// Port of CmcGetDiskDescr (DiskArbitration description of the volume at `path`).
    private static func fillDiskDescription(path: String, into info: STATVolumeInfo) -> Bool {
        guard let session = DASessionCreate(kCFAllocatorDefault) else { return false }
        let url = URL(fileURLWithPath: path, isDirectory: true) as CFURL
        guard let disk = DADiskCreateFromVolumePath(kCFAllocatorDefault, session, url),
              let desc = DADiskCopyDescription(disk) as? [String: Any] else { return false }
        var ejectable = true, isInternal = false, network = false, writable = true
        if let model = desc[kDADiskDescriptionDeviceModelKey as String] as? String {
            var trimmed = model
            while trimmed.hasSuffix(" ") { trimmed.removeLast() }
            info.devName = trimmed
        }
        if let name = desc[kDADiskDescriptionVolumeNameKey as String] as? String { info.volName = name }
        if let kind = desc[kDADiskDescriptionVolumeKindKey as String] as? String { info.kindName = kind }
        if let icon = desc[kDADiskDescriptionMediaIconKey as String] as? [String: Any],
           let bundleId = icon["CFBundleIdentifier"] as? String,
           let resource = icon["IOBundleResourceFile"] as? String {
            let bundleName = bundleId.components(separatedBy: ".").last ?? bundleId
            info.icnsPath = "/System/Library/Extensions/\(bundleName).kext/Contents/Resources/\(resource)"
        }
        if let v = desc[kDADiskDescriptionMediaEjectableKey as String] as? Bool { ejectable = v }
        if let v = desc[kDADiskDescriptionDeviceInternalKey as String] as? Bool { isInternal = v }
        if let v = desc[kDADiskDescriptionVolumeNetworkKey as String] as? Bool { network = v }
        if let v = desc[kDADiskDescriptionMediaWritableKey as String] as? Bool { writable = v }
        if let removable = desc[kDADiskDescriptionMediaRemovableKey as String] as? Bool, removable { isInternal = false }
        info.ejectable = ejectable
        info.internalDevice = isInternal
        info.networkDevice = network
        info.writeble = writable
        return true
    }

    private func loadBlockDrivers() {
        guard blockDrivers.isEmpty else { return }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &iterator) == KERN_SUCCESS else { return }
        defer { IOObjectRelease(iterator) }
        var driver = IOIteratorNext(iterator)
        while driver != 0 {
            blockDrivers.append(driver)
            if blockDrivers.count >= 50 { break }
            driver = IOIteratorNext(iterator)
        }
    }

    /// Port of CmcGetDiskReadWriteBytes.
    private func diskReadWriteBytes() -> (read: UInt64, write: UInt64)? {
        loadBlockDrivers()
        var read: UInt64 = 0, write: UInt64 = 0
        for index in blockDrivers.indices {
            let driver = blockDrivers[index]
            if driver == 0 { continue }
            var props: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(driver, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS else {
                // the disk disappeared
                IOObjectRelease(driver)
                blockDrivers[index] = 0
                return nil
            }
            guard let dict = props?.takeRetainedValue() as? [String: Any],
                  let stats = dict["Statistics"] as? [String: Any] else { continue }
            read &+= (stats["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
            write &+= (stats["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
        }
        return (read, write)
    }

    func updateDiskReadWriteBytes() -> Bool {
        guard let bytes = diskReadWriteBytes() else { return false }
        lastUpdateTime = Double(STATTime.absoluteNanoseconds()) / 1_000_000_000
        bytesRead = bytes.read
        bytesWrite = bytes.write
        return true
    }

    /// index 0: read, 1: write (B/s).
    func getDiskReadWriteSpeed() -> [NSNumber]? {
        guard let oldRead = bytesRead, let oldWrite = bytesWrite else {
            _ = updateDiskReadWriteBytes()
            return nil
        }
        let oldTime = lastUpdateTime
        guard updateDiskReadWriteBytes(), let read = bytesRead, let write = bytesWrite else { return nil }
        var readSpeed = 0.0, writeSpeed = 0.0
        if read > oldRead, lastUpdateTime > oldTime { readSpeed = Double(read - oldRead) / (lastUpdateTime - oldTime) }
        if write > oldWrite, lastUpdateTime > oldTime { writeSpeed = Double(write - oldWrite) / (lastUpdateTime - oldTime) }
        return [NSNumber(value: readSpeed), NSNumber(value: writeSpeed)]
    }
}

// MARK: - GPU (McGpuInfo)

final class STATGpuCore {
    var id: Int = 0
    /// 0...1
    var usage: Double = 0
}

final class STATGpuInfo {
    private(set) var cores: [STATGpuCore] = []

    func update() {
        var result: [STATGpuCore] = []
        for dict in Self.acceleratorProperties() {
            guard let stats = dict["PerformanceStatistics"] as? [String: Any] else { continue }
            guard let utilization = (stats["Device Utilization %"] as? NSNumber) ?? (stats["GPU Activity(%)"] as? NSNumber) else { continue }
            let core = STATGpuCore()
            core.id = (dict["IOVARendererID"] as? NSNumber)?.intValue ?? 0
            core.usage = max(0, min(Double(utilization.intValue) / 100.0, 1))
            result.append(core)
        }
        cores = result
    }

    private static func acceleratorProperties() -> [[String: Any]] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var list: [[String: Any]] = []
        var entry = IOIteratorNext(iterator)
        while entry != 0 {
            var props: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(entry, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
               let dict = props?.takeRetainedValue() as? [String: Any] {
                list.append(dict)
            }
            IOObjectRelease(entry)
            entry = IOIteratorNext(iterator)
        }
        return list
    }
}

// MARK: - McStatInfoHelp

enum STATInfoHelp {
    /// Port of +[McStatInfoHelp checkBatteryExist].
    static func checkBatteryExist() -> Bool {
        let battery = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard battery != 0 else { return false }
        IOObjectRelease(battery)
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() else { return false }
        return CFArrayGetCount(list) > 0
    }
}

// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import IOKit
import IOKit.ps

/// Port of HardwareHeader.h.
enum HWKeys {
    static let macModelDetailInfo = "macModelDetailInfo"
    static let thunderbolt = "Thunderbolt Bus"
    static let port = "Port:"
}

// MARK: - BaseModel

/// Hardware info is collected with `system_profiler -xml`
/// into ~/Library/Application Support/<bundle id>/ and parsed from there.
/// `@unchecked Sendable`: models are filled on a background queue and only read on the main thread afterwards; not compiler-checked.
class HWBaseModel: NSObject, @unchecked Sendable {
    var isInit = false

    @discardableResult
    func getHardWareInfo() -> Bool { false }

    func getHardWareInfoPathByName(_ hardWareName: String) -> String {
        (applicationSupportPath() as NSString).appendingPathComponent(hardWareName)
    }

    func getHardWareInfoTempPathByName(_ hardWareName: String) -> String {
        let name = String(format: "%f_%@", Date().timeIntervalSince1970, hardWareName)
        return (applicationSupportPath() as NSString).appendingPathComponent(name)
    }

    private func applicationSupportPath() -> String {
        let fileManager = FileManager()
        let bundleId = Bundle.main.bundleIdentifier ?? KXConstants.monitorBundleID
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let appDirectory = base.appendingPathComponent(bundleId, isDirectory: true)
        if !fileManager.fileExists(atPath: appDirectory.path) {
            try? fileManager.createDirectory(at: appDirectory, withIntermediateDirectories: false)
        }
        return appDirectory.path
    }

    func getValueForkey(_ key: String, withString configStr: String) -> String? {
        guard configStr.contains(key) else { return nil }
        let temp = configStr.replacingOccurrences(of: "\(key):", with: "").trimmingCharacters(in: .whitespaces)
        return temp.isEmpty ? nil : temp
    }

    /// `system_profiler <types> -xml > tmp && mv tmp target` (atomic replace, as the original).
    func writeSystemProfiler(_ dataTypes: String, to fileName: String) {
        let pathName = getHardWareInfoPathByName(fileName)
        let tempPathName = getHardWareInfoTempPathByName(fileName)
        let shell = "system_profiler \(dataTypes) -xml > \"\(tempPathName)\" && mv \"\(tempPathName)\" \"\(pathName)\""
        _ = KXShellExcuteHelper.excuteCmd(shell)
    }

    /// First dictionary of the plist array written by system_profiler.
    func readProfilerRoot(_ fileName: String) -> [String: Any]? {
        let path = getHardWareInfoPathByName(fileName)
        guard let data = FileManager.default.contents(atPath: path),
              let list = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [Any],
              let first = list.first as? [String: Any] else { return nil }
        return first
    }
}

// MARK: - DiskModel

/// Port of DiskZoneModel.
final class HWDiskZoneModel: NSObject {
    var diskName: String?
    var maxSize: Int64 = 0
    var leftSize: Int64 = 0
    var isMainDisk = false

    override var description: String {
        "diskName = \(diskName ?? "nil"), maxSize= \(maxSize), leftSize = \(leftSize), isMaindisk = \(isMainDisk)"
    }
}

/// Port of DiskModel.
final class HWDiskModel: HWBaseModel, @unchecked Sendable {
    private static let diskPlist = "disk.plist"
    var diskZoneArr: [HWDiskZoneModel] = []

    @discardableResult
    override func getHardWareInfo() -> Bool {
        var zones: [HWDiskZoneModel] = []
        writeSystemProfiler("SPStorageDataType", to: Self.diskPlist)
        readFromFile(into: &zones)
        diskZoneArr = zones
        isInit = true
        return true
    }

    private func getAllUsableBytes() -> Float {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        guard let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
              let capacity = values.volumeAvailableCapacityForImportantUsage else { return 0 }
        return Float(capacity)
    }

    @discardableResult
    private func readFromFile(into zones: inout [HWDiskZoneModel]) -> Bool {
        guard let diskDic = readProfilerRoot(Self.diskPlist),
              let items = diskDic["_items"] as? [[String: Any]], !items.isEmpty else { return false }
        for itemDic in items {
            let mountPoint = itemDic["mount_point"] as? String
            if (itemDic["writable"] as? String) == "no" { continue }
            let physDic = itemDic["physical_drive"] as? [String: Any]
            let deviceName = physDic?["device_name"] as? String
            if deviceName == "Disk Image" || deviceName == "Recovery" { continue }
            let zone = HWDiskZoneModel()
            zone.diskName = itemDic["_name"] as? String
            zone.maxSize = (itemDic["size_in_bytes"] as? NSNumber)?.int64Value ?? 0
            zone.leftSize = (itemDic["free_space_in_bytes"] as? NSNumber)?.int64Value ?? 0
            zone.isMainDisk = false
            if mountPoint == "/" || mountPoint == "/System/Volumes/Data" {
                let newLeftSize = getAllUsableBytes()
                if newLeftSize > 0 { zone.leftSize = Int64(newLeftSize) }
                zone.isMainDisk = true
            }
            zones.append(zone)
        }
        return true
    }
}

// MARK: - MemoryModel

/// Port of MemBankModel.
final class HWMemBankModel: HWBaseModel, @unchecked Sendable {
    var memBankType: String?
    var memSize: String?
    var memSpeed: String?
    var memStatus: String?
}

/// Port of MemoryModel.
final class HWMemoryModel: HWBaseModel, @unchecked Sendable {
    private static let memPlist = "mem.plist"
    var memBankArr: [HWMemBankModel] = []

    @discardableResult
    override func getHardWareInfo() -> Bool {
        writeSystemProfiler("SPMemoryDataType", to: Self.memPlist)
        readFromFile()
        isInit = true
        return true
    }

    @discardableResult
    private func readFromFile() -> Bool {
        guard let memDic = readProfilerRoot(Self.memPlist),
              let items0 = memDic["_items"] as? [[String: Any]], let itemDic = items0.first else { return false }
        let items1 = itemDic["_items"] as? [[String: Any]] ?? []
        if items1.isEmpty {
            // Apple silicon: only the total size (e.g. "16 GB").
            guard let memSize = itemDic["SPMemoryDataType"] as? String else { return false }
            let bank = HWMemBankModel()
            bank.memSize = memSize
            memBankArr.append(bank)
            return true
        }
        for bankDic in items1 {
            let dimmType = bankDic["dimm_type"] as? String
            if dimmType == "empty" { continue }
            let bank = HWMemBankModel()
            bank.memBankType = dimmType
            bank.memSize = bankDic["dimm_size"] as? String
            bank.memSpeed = bankDic["dimm_speed"] as? String
            bank.memStatus = bankDic["dimm_status"] as? String
            memBankArr.append(bank)
        }
        return true
    }
}

// MARK: - DisplayModel

/// Port of ScreenModel.
final class HWScreenModel: HWBaseModel, @unchecked Sendable {
    var isMainScreen = false
    var resolution: String?
}

/// Port of GraphicModel.
final class HWGraphicModel: HWBaseModel, @unchecked Sendable {
    var graphicModel: String?
    var graphicVendor: String?
    var graphicSize: String?
    var screenArr: [HWScreenModel] = []
}

/// Port of DisplayModel.
final class HWDisplayModel: HWBaseModel, @unchecked Sendable {
    private static let displayPlist = "display.plist"
    var grapicArr: [HWGraphicModel] = []

    @discardableResult
    override func getHardWareInfo() -> Bool {
        writeSystemProfiler("SPDisplaysDataType", to: Self.displayPlist)
        readFromFile()
        isInit = true
        return true
    }

    @discardableResult
    private func readFromFile() -> Bool {
        guard let displayDic = readProfilerRoot(Self.displayPlist),
              let items = displayDic["_items"] as? [[String: Any]], !items.isEmpty else { return false }
        for graphicDic in items {
            let graphic = HWGraphicModel()
            graphic.graphicModel = (graphicDic["sppci_model"] as? String) ?? (graphicDic["sppci_device_type"] as? String)
            graphic.graphicVendor = graphicDic["spdisplays_vendor"] as? String
            if let shared = graphicDic["spdisplays_vram_shared"] as? String, !shared.isEmpty {
                graphic.graphicSize = shared
            } else {
                graphic.graphicSize = graphicDic["spdisplays_vram"] as? String
            }
            for screenDic in graphicDic["spdisplays_ndrvs"] as? [[String: Any]] ?? [] {
                let screen = HWScreenModel()
                screen.isMainScreen = (screenDic["spdisplays_main"] as? String) == "spdisplays_yes"
                if var resolution = screenDic["spdisplays_pixelresolution"] as? String, resolution.contains("Retina") {
                    resolution = resolution.replacingOccurrences(of: "spdisplays_", with: "")
                    resolution = resolution.replacingOccurrences(of: "Retina", with: "")
                    screen.resolution = resolution
                } else {
                    screen.resolution = Self.screenResolutionFromOS114()
                }
                graphic.screenArr.append(screen)
            }
            grapicArr.append(graphic)
        }
        return true
    }

    /// Native pixel size of the main screen (port of getScreenResolutionFromOS114).
    private static func screenResolutionFromOS114() -> String {
        var size = CGSize.zero
        let work = {
            guard let number = NSScreen.main?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return }
            let display = CGDirectDisplayID(number.uint32Value)
            let options = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
            guard let modes = CGDisplayCopyAllDisplayModes(display, options) as? [CGDisplayMode] else { return }
            for mode in modes where mode.ioFlags & UInt32(kDisplayModeNativeFlag) != 0 {
                size = CGSize(width: mode.pixelWidth, height: mode.pixelHeight)
                break
            }
        }
        if Thread.isMainThread { work() } else { DispatchQueue.main.sync(execute: work) }
        return "\(Int(size.width))×\(Int(size.height))"
    }
}

// MARK: - BatteryModel

/// Port of BatteryModel.
final class HWBatteryModel: HWBaseModel, @unchecked Sendable {
    private static let battPlist = "batt.plist"

    var maxCapacity: String?
    var currentCapacity: String?
    var loopCount: String?
    var status: String?
    /// Current charge percentage ("-1" when there is no battery).
    var percentage: String?
    var ischarge = false
    /// AC adapter connected.
    var batExternalCharge = false
    var isFullyCharged: String?
    var haveBattery = false
    /// Apple silicon: battery health maximum capacity (e.g. "100%").
    var healthMaxCapacity: String?

    private var smartBattery: io_service_t = 0

    override init() {
        super.init()
        smartBattery = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
    }

    deinit {
        if smartBattery != 0 { IOObjectRelease(smartBattery) }
    }

    /// Whether the machine has a battery (the AppleSmartBattery service exposes a serial).
    func isExistBattery() -> Bool {
        batterySerial() != nil
    }

    @discardableResult
    override func getHardWareInfo() -> Bool {
        if isExistBattery() {
            haveBattery = true
            writeSystemProfiler("SPPowerDataType", to: Self.battPlist)
            readFromFile()
            getPercentageFromShell()
            isInit = true
        } else {
            haveBattery = false
        }
        return true
    }

    private func batterySerial() -> String? {
        guard smartBattery != 0 else { return nil }
        for key in ["BatterySerialNumber", "Serial"] {
            if let value = IORegistryEntryCreateCFProperty(smartBattery, key as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? String {
                return value
            }
        }
        return nil
    }

    /// Port of CmcGetBatteryChargeCapable: 1 true, 0 false, -1 error.
    func batteryChargeCapable() -> Int {
        guard smartBattery != 0,
              let value = IORegistryEntryCreateCFProperty(smartBattery, "ExternalChargeCapable" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? Bool else { return -1 }
        return value ? 1 : 0
    }

    private static func string(_ value: Any?) -> String? {
        if let string = value as? String { return string }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }

    @discardableResult
    private func readFromFile() -> Bool {
        guard let battDic = readProfilerRoot(Self.battPlist),
              let items = battDic["_items"] as? [[String: Any]], let item0 = items.first,
              let chargeInfo = item0["sppower_battery_charge_info"] as? [String: Any] else { return false }
        maxCapacity = Self.string(chargeInfo["sppower_battery_max_capacity"])
        currentCapacity = Self.string(chargeInfo["sppower_battery_current_capacity"])
        ischarge = (chargeInfo["sppower_battery_is_charging"] as? String) == "TRUE"
        isFullyCharged = Self.string(chargeInfo["sppower_battery_fully_charged"])
        guard let healthInfo = item0["sppower_battery_health_info"] as? [String: Any] else { return false }
        loopCount = Self.string(healthInfo["sppower_battery_cycle_count"])
        status = Self.string(healthInfo["sppower_battery_health"])
        healthMaxCapacity = Self.string(healthInfo["sppower_battery_health_maximum_capacity"])
        for tempDic in items {
            if let acPower = tempDic["AC Power"] as? [String: Any] {
                batExternalCharge = (acPower["Current Power Source"] as? String) == "TRUE"
            }
        }
        return true
    }

    @discardableResult
    private func getPercentageFromShell() -> Bool {
        guard let ret = KXShellExcuteHelper.excuteCmd("pmset -g batt"), !ret.isEmpty else { return false }
        if ret.contains("discharging") {
            ischarge = false
        } else if ret.contains("charged") {
            ischarge = false
        } else if ret.contains("charging") {
            ischarge = true
        }
        guard let regex = try? NSRegularExpression(pattern: "\\d+%;", options: .caseInsensitive),
              let match = regex.firstMatch(in: ret, range: NSRange(location: 0, length: (ret as NSString).length)) else {
            percentage = "-1"
            return false
        }
        percentage = (ret as NSString).substring(with: match.range).replacingOccurrences(of: ";", with: "")
        return true
    }
}

// MARK: - MachineModel

/// Port of MachineModel (+ LHScreen category).
final class HWMachineModel: HWBaseModel, @unchecked Sendable {
    private static let hardwarePlist = "hardware.plist"

    var machineName: String? = "Unknown Mac"
    var yearString: String?
    var systemVersion: String?
    var thunderbolts = 0
    var ports = 0
    var cpuName: String?
    var cpuSpeed: String?
    /// Number of CPU cores.
    var cpuCores: String?
    var L2Cache: String?
    var L3Cache: String?

    override init() {
        super.init()
        machineName = Self.sysctlString("hw.model") ?? "Unknown Mac"
    }

    private static func sysctlString(_ name: String) -> String? {
        var len = 0
        guard sysctlbyname(name, nil, &len, nil, 0) == 0, len > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: len)
        guard sysctlbyname(name, &buffer, &len, nil, 0) == 0 else { return nil }
        return String(cString: buffer)
    }

    @discardableResult
    override func getHardWareInfo() -> Bool {
        getSystemVersion()
        getMachineInfo()
        if let cached = UserDefaults.standard.string(forKey: HWKeys.macModelDetailInfo) {
            yearString = cached
        } else if var detail = macModelDetailInfo() {
            detail = detail.replacingOccurrences(of: "(", with: "").replacingOccurrences(of: ")", with: "")
            yearString = detail
            UserDefaults.standard.set(detail, forKey: HWKeys.macModelDetailInfo)
        }
        isInit = true
        return true
    }

    func getSystemVersion() {
        systemVersion = ProcessInfo.processInfo.operatingSystemVersionString
    }

    @discardableResult
    func getMachineInfo() -> Bool {
        writeSystemProfiler("SPHardwareDataType SPMemoryDataType SPDisplaysDataType", to: Self.hardwarePlist)
        return readFromFile()
    }

    @discardableResult
    private func readFromFile() -> Bool {
        guard let hardwareDic = readProfilerRoot(Self.hardwarePlist),
              let items = hardwareDic["_items"] as? [[String: Any]], let info = items.first else { return false }
        machineName = info["machine_name"] as? String
        if let cpuType = info["cpu_type"] as? String {
            cpuName = cpuType
        } else if let chipType = info["chip_type"] as? String {
            cpuName = chipType
        } else {
            cpuName = getCpuName()
        }
        cpuSpeed = info["current_processor_speed"] as? String
        if let cores = info["number_processors"] {
            cpuCores = (cores as? String) ?? (cores as? NSNumber)?.stringValue
        }
        L2Cache = info["l2_cache_core"] as? String
        L3Cache = info["l3_cache"] as? String
        return true
    }

    private func getCpuName() -> String {
        var name = Self.sysctlString("machdep.cpu.brand_string") ?? ""
        name = name.replacingOccurrences(of: "(R)", with: "").replacingOccurrences(of: "(TM)", with: "")
        if let range = name.range(of: "-") { return String(name[..<range.lowerBound]) }
        return "Intel"
    }

    @discardableResult
    func getThunderInfo() -> Bool {
        guard let ret = KXShellExcuteHelper.excuteCmd("system_profiler SPThunderboltDataType"), !ret.isEmpty else { return false }
        if ret.contains(HWKeys.thunderbolt) { thunderbolts = ret.components(separatedBy: HWKeys.thunderbolt).count - 1 }
        if ret.contains(HWKeys.port) { ports = ret.components(separatedBy: HWKeys.port).count - 1 }
        return true
    }

    /// Port of _macModelDetailInfo. The original also queried support-sp.apple.com; that network
    /// request never completed synchronously in the original, so only the local cache is used.
    private func macModelDetailInfo() -> String? {
        guard var macModel = Self.macModelInfo(serial: Self.serialNumber()) else { return nil }
        if let range = macModel.range(of: "("), range.lowerBound != macModel.startIndex {
            macModel = String(macModel[range.lowerBound...])
        }
        return macModel
    }

    static func serialNumber() -> String? {
        let platformExpert = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        guard platformExpert != 0 else { return nil }
        defer { IOObjectRelease(platformExpert) }
        return IORegistryEntryCreateCFProperty(platformExpert, kIOPlatformSerialNumberKey as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? String
    }

    private static func macModelInfo(serial: String?) -> String? {
        guard let serial, serial.count > 10, serial.count < 13 else { return nil }
        let modelKey = String(serial.suffix(serial.count == 11 ? 3 : 4))
        var languageKey = (UserDefaults.standard.array(forKey: "AppleLanguages") as? [String])?.first ?? "en"
        let path = ("~/library/preferences/com.apple.systemprofiler.plist" as NSString).standardizingPath
        guard let profilerDict = NSDictionary(contentsOfFile: path),
              let namesDict = profilerDict["CPU Names"] as? [String: String], !namesDict.isEmpty else { return nil }
        for (key, value) in namesDict where key.hasPrefix(modelKey) && key.contains(languageKey) { return value }
        if let range = languageKey.range(of: "-") { languageKey = String(languageKey[..<range.lowerBound]) }
        for (key, value) in namesDict where key.hasPrefix(modelKey) && key.contains(languageKey) { return value }
        return namesDict.values.first
    }

    override var description: String {
        "machineName = \(machineName ?? ""), yearString = \(yearString ?? ""), cpuName = \(cpuName ?? ""), cpuSpeed = \(cpuSpeed ?? ""), cpuCores = \(cpuCores ?? "")"
    }

    // MARK: LHScreen

    private static let liquidModels: Set<String> = [
        // MacBook Pro https://support.apple.com/zh-cn/HT201300
        "Mac15,3", "Mac15,6", "Mac15,8", "Mac15,10", "Mac15,7", "Mac15,9", "Mac15,11",
        "Mac14,5", "Mac14,9", "Mac14,6", "Mac14,10",
        "MacBookPro18,3", "MacBookPro18,4", "MacBookPro18,1", "MacBookPro18,2",
        // MacBook Air https://support.apple.com/zh-cn/102869
        "Mac15,13", "Mac15,12", "Mac14,15", "Mac14,2",
    ]

    private static let liquidScreen: Bool = computeIsLiquidScreen()

    /// Whether the built-in display has a notch (刘海屏).
    static func isLiquidScreen() -> Bool { liquidScreen }

    private static func computeIsLiquidScreen() -> Bool {
        let machineName = HWMachineModel().machineName ?? "Unknown Mac"
        if liquidModels.contains(machineName) { return true }
        if machineName.contains("iMac") || machineName.contains("Macmini") || machineName.contains("MacPro")
            || machineName.contains("MacBookAir") || machineName.contains("MacBookPro") || machineName == "Mac14,7" {
            return false
        }
        if NSPredicate(format: "SELF MATCHES %@", "Mac(\\d{1,2}),(\\d{1,2})").evaluate(with: machineName) {
            // A battery means a laptop; otherwise iMac / Mac mini / Mac Pro / Mac Studio.
            return HWBatteryModel().isExistBattery()
        }
        return false
    }
}

// MARK: - Device migration

/// Port of the monitor's deviceMigration (KXDeviceMigrationHelper): when the serial number differs
/// from the cached one, the cached model description is dropped so it is read again.
enum HWDeviceMigration {
    private static let serialNumberKey = "KXDeviceMigrationHelperSerialNumberKey"

    static func check() {
        DispatchQueue.global(qos: .default).async {
            let defaults = UserDefaults.standard
            let cached = defaults.string(forKey: serialNumberKey)
            let current = HWMachineModel.serialNumber()
            var didSwitchDevice = true
            if let cached, let current { didSwitchDevice = cached != current }
            if didSwitchDevice { defaults.set(current, forKey: serialNumberKey) }
            DispatchQueue.main.async {
                if didSwitchDevice { UserDefaults.standard.removeObject(forKey: HWKeys.macModelDetailInfo) }
            }
        }
    }
}

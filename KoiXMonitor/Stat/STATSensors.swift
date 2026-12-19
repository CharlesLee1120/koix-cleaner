// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import IOKit

/// CPU temperature and fan speeds in user space.
/// SMC monitoring (CmcAppleSmc2 / CmcTemperature / CmcFan / McCpuInfoSMC),
/// which used to run in the root daemon. Reading the AppleSMC user client does not need root.
/// On Apple silicon, if no SMC temperature key gives a valid value, the IOHIDEventSystemClient
/// temperature sensors are used as a fallback.
enum STATSensors {
    private static let queue = DispatchQueue(label: "org.koix.cleaner.monitor.sensors")

    /// °C, nil if unavailable.
    static func cpuTemperature() -> Double? {
        queue.sync { STATTemperature.cpuTemperature() }
    }

    /// RPM per fan, empty if none.
    static func fanSpeeds() -> [Double] {
        queue.sync { STATFan.fanSpeeds() }
    }
}

// MARK: - SMC user client

/// One SMC value (port of SMCVal_t).
struct STATSMCValue {
    var key: String
    var dataSize: Int
    var dataType: String
    var bytes: [UInt8]

    /// Port of parseSMCVal.
    var floatValue: Float {
        guard dataSize > 0 else { return 0 }
        func be16() -> UInt16 { UInt16(bytes[0]) << 8 | UInt16(bytes[1]) }
        switch dataType {
        case "ui8 ", "ui16", "ui32":
            var total: UInt32 = 0
            for i in 0..<min(dataSize, 4) { total = total << 8 | UInt32(bytes[i]) }
            return Float(total)
        default: break
        }
        if dataSize == 2 {
            let fpDivisors: [String: Float] = ["fp1f": 32768, "fp4c": 4096, "fp5b": 2048, "fp6a": 1024, "fp79": 512,
                                               "fp88": 256, "fpa6": 64, "fpc4": 16, "fpe2": 4]
            if let divisor = fpDivisors[dataType] { return Float(be16()) / divisor }
            let spDivisors: [String: Float] = ["sp1e": 16384, "sp3c": 4096, "sp4b": 2048, "sp5a": 1024, "sp69": 512,
                                               "sp78": 256, "sp87": 128, "sp96": 64, "spb4": 16]
            if let divisor = spDivisors[dataType] { return Float(Int16(bitPattern: be16())) / divisor }
            if dataType == "spf0" { return Float(be16()) }
            if dataType == "si16" { return Float(Int16(bitPattern: be16())) }
            if dataType == "{pwm" { return Float(be16()) * 100 / 65536.0 }
        }
        if dataType == "si8 ", dataSize == 1 { return Float(Int8(bitPattern: bytes[0])) }
        if dataType == "flt ", dataSize == 4 {
            // host byte order, like *(float *)val.bytes
            let bits = UInt32(bytes[0]) | UInt32(bytes[1]) << 8 | UInt32(bytes[2]) << 16 | UInt32(bytes[3]) << 24
            return Float(bitPattern: bits)
        }
        return 0
    }
}

/// Port of the SMCOpen / SMCCall2 / SMCGetKeyInfo / SMCReadKey2 helpers.
/// The SMCKeyData_t struct (80 bytes) is built by hand so the layout is exact.
final class STATSMC {
    nonisolated(unsafe) static let shared = STATSMC()

    private static let structSize = 80
    private static let kernelIndexSMC: UInt32 = 2
    private static let cmdReadBytes: UInt8 = 5
    private static let cmdReadIndex: UInt8 = 8
    private static let cmdReadKeyInfo: UInt8 = 9
    // Offsets inside SMCKeyData_t
    private static let offKey = 0
    private static let offKeyInfoSize = 28
    private static let offKeyInfoType = 32
    private static let offResult = 40
    private static let offData8 = 42
    private static let offData32 = 44
    private static let offBytes = 48

    private var connection: io_connect_t = 0
    private var keyInfoCache: [UInt32: (size: UInt32, type: UInt32)] = [:]
    private let lock = NSLock()

    /// Opens (once) the AppleSMC user client; returns 0 when unavailable.
    func connect() -> io_connect_t {
        lock.lock(); defer { lock.unlock() }
        if connection != 0 { return connection }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return 0 }
        defer { IOObjectRelease(service) }
        var conn: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, 0, &conn) == kIOReturnSuccess else { return 0 }
        connection = conn
        return conn
    }

    static func fourCC(_ key: String) -> UInt32 {
        var value: UInt32 = 0
        for byte in key.utf8.prefix(4) { value = value << 8 | UInt32(byte) }
        return value
    }

    static func string(fromFourCC value: UInt32) -> String {
        let bytes = [UInt8(value >> 24 & 0xff), UInt8(value >> 16 & 0xff), UInt8(value >> 8 & 0xff), UInt8(value & 0xff)]
        return String(decoding: bytes, as: UTF8.self)
    }

    private func call(_ input: [UInt8]) -> [UInt8]? {
        let conn = connect()
        guard conn != 0 else { return nil }
        var output = [UInt8](repeating: 0, count: Self.structSize)
        var outputSize = Self.structSize
        let kr = input.withUnsafeBytes { inBuf in
            output.withUnsafeMutableBytes { outBuf in
                IOConnectCallStructMethod(conn, Self.kernelIndexSMC, inBuf.baseAddress, Self.structSize,
                                          outBuf.baseAddress, &outputSize)
            }
        }
        guard kr == kIOReturnSuccess, output[Self.offResult] == 0 else { return nil }
        return output
    }

    private static func put32(_ value: UInt32, _ buffer: inout [UInt8], at offset: Int) {
        withUnsafeBytes(of: value) { raw in
            for i in 0..<4 { buffer[offset + i] = raw[i] }
        }
    }

    private static func get32(_ buffer: [UInt8], at offset: Int) -> UInt32 {
        buffer[offset..<offset + 4].withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
    }

    private func keyInfo(_ key: UInt32) -> (size: UInt32, type: UInt32)? {
        lock.lock()
        if let cached = keyInfoCache[key] { lock.unlock(); return cached }
        lock.unlock()
        var input = [UInt8](repeating: 0, count: Self.structSize)
        Self.put32(key, &input, at: Self.offKey)
        input[Self.offData8] = Self.cmdReadKeyInfo
        guard let output = call(input) else { return nil }
        let info = (Self.get32(output, at: Self.offKeyInfoSize), Self.get32(output, at: Self.offKeyInfoType))
        lock.lock()
        if keyInfoCache.count < 512 { keyInfoCache[key] = info }
        lock.unlock()
        return info
    }

    /// Port of SMCReadKey2.
    func readKey(_ key: String) -> STATSMCValue? {
        let code = Self.fourCC(key)
        guard let info = keyInfo(code), info.size > 0, info.size <= 32 else { return nil }
        var input = [UInt8](repeating: 0, count: Self.structSize)
        Self.put32(code, &input, at: Self.offKey)
        Self.put32(info.size, &input, at: Self.offKeyInfoSize)
        input[Self.offData8] = Self.cmdReadBytes
        guard let output = call(input) else { return nil }
        let bytes = Array(output[Self.offBytes..<Self.offBytes + 32])
        return STATSMCValue(key: key, dataSize: Int(info.size), dataType: Self.string(fromFourCC: info.type), bytes: bytes)
    }

    /// Port of SMCGetKeyCount ("#KEY").
    func keyCount() -> UInt32 {
        guard let value = readKey("#KEY"), value.dataSize == 4 else { return 0 }
        return value.bytes[0..<4].reduce(0) { $0 << 8 | UInt32($1) }
    }

    /// Port of SMCReadKeyNameAtIndex.
    func keyName(at index: UInt32) -> String? {
        var input = [UInt8](repeating: 0, count: Self.structSize)
        input[Self.offData8] = Self.cmdReadIndex
        Self.put32(index, &input, at: Self.offData32)
        guard let output = call(input) else { return nil }
        return Self.string(fromFourCC: Self.get32(output, at: Self.offKey))
    }
}

// MARK: - CPU type (McCpuInfoSMC)

enum STATCpuType {
    case unknown, intel
    case m1, m1Pro, m1Max, m1Ultra
    case m2, m2Pro, m2Max, m2Ultra
    case m3, m3Pro, m3Max, m3Ultra
    case m4, m4Pro, m4Max, m4Ultra
    case m5, m5Pro, m5Max, m5Ultra

    static let current: STATCpuType = {
        guard var name = STATSysctl.string("machdep.cpu.brand_string"), !name.isEmpty else { return .unknown }
        name = name.replacingOccurrences(of: "\n", with: "").replacingOccurrences(of: " ", with: "").lowercased()
        if name.contains("intel") { return .intel }
        func variant(_ base: STATCpuType, _ pro: STATCpuType, _ max: STATCpuType, _ ultra: STATCpuType) -> STATCpuType {
            if name.contains("pro") { return pro }
            if name.contains("max") { return max }
            if name.contains("ultra") { return ultra }
            return base
        }
        if name.contains("m1") { return variant(.m1, .m1Pro, .m1Max, .m1Ultra) }
        if name.contains("m2") { return variant(.m2, .m2Pro, .m2Max, .m2Ultra) }
        if name.contains("m3") { return variant(.m3, .m3Pro, .m3Max, .m3Ultra) }
        if name.contains("m4") { return variant(.m4, .m4Pro, .m4Max, .m4Ultra) }
        if name.contains("m5") { return variant(.m5, .m5Pro, .m5Max, .m5Ultra) }
        return .unknown
    }()
}

// MARK: - Temperature (CmcTemperature)

enum STATTemperature {
    private static let maxTemp: Float = 110
    private static let minCpuTemp: Float = 20

    /// Intel keys: TC0P proximity, TC0D diode, TC0H heatsink, TC0E virtual, TC0F filtered, TCAD package.
    private static let intelKeys = ["TC0P", "TC0D", "TC0H", "TC0E", "TC0F", "TCAD"]
    private nonisolated(unsafe) static var intelKeyIndex = 0

    private static let keysM1Early = ["Tc0a", "Tc0b", "Tc0x", "Tc0z", "Tc7a", "Tc7b", "Tc7x", "Tc7z", "Tc8a", "Tc8b", "Tc9a", "Tc9b", "Tc9x", "Tc9z"]
    private static let keysM1 = ["Tp09", "Tp0T", "Tp01", "Tp05", "Tp0D", "Tp0H", "Tp0L", "Tp0P", "Tp0X", "Tp0b", "Tg05", "Tg0D", "Tg0L", "Tg0T"]
    private static let keysM2 = ["Tp1h", "Tp1t", "Tp1p", "Tp1l", "Tp01", "Tp05", "Tp09", "Tp0D", "Tp0X", "Tp0b", "Tp0f", "Tp0j", "Tg0f", "Tg0j"]
    private static let keysM3 = ["Te05", "Te0L", "Te0P", "Te0S", "Tf04", "Tf09", "Tf0A", "Tf0B", "Tf0D", "Tf0E", "Tf44", "Tf49", "Tf4A", "Tf4B",
                                 "Tf4D", "Tf4E", "Tf14", "Tf18", "Tf19", "Tf1A", "Tf24", "Tf28", "Tf29", "Tf2A"]
    private static let keysM4 = ["Te05", "Te09", "Te0H", "Te0S", "Tp01", "Tp05", "Tp09", "Tp0D", "Tp0V", "Tp0Y", "Tp0b", "Tp0e"]
    private static let keysM5 = ["Te04", "Te08", "Te0C", "Te0R", "Tp00", "Tp04", "Tp0C", "Tp0G", "Tp0O", "Tp0R", "Tp0X", "Tp0a", "Tp0p", "Tp0u", "Tp0y"]

    private nonisolated(unsafe) static var discovered = false
    private nonisolated(unsafe) static var discoveredKeys: [String] = []

    /// Port of CmcGetCpuTemperature (Intel keys first, then the Apple silicon path).
    static func cpuTemperature() -> Double? {
        let smc = STATSMC.shared
        if smc.connect() != 0 {
            for _ in 0..<intelKeys.count {
                let key = intelKeys[intelKeyIndex % intelKeys.count]
                if let value = smc.readKey(key), value.dataSize >= 2 {
                    // CmcConvertSp78ToDouble
                    let temp = Double((Int(value.bytes[0]) * 256 + Int(value.bytes[1])) >> 2) / 64.0
                    if temp <= Double(maxTemp), temp > 0 { return temp }
                }
                intelKeyIndex += 1
            }
        }
        if let temp = appleSiliconTemperature() { return Double(temp) }
        if let temp = STATHIDTemperature.cpuTemperature() { return temp }
        return nil
    }

    /// Port of AverageCpuTemperature.
    private static func average(_ keys: [String]) -> Float? {
        let smc = STATSMC.shared
        guard smc.connect() != 0 else { return nil }
        var total: Float = 0
        var count = 0
        for key in keys {
            guard let value = smc.readKey(key) else { continue }
            let result = value.floatValue
            if result > minCpuTemp, result < maxTemp {
                total += result
                count += 1
            }
        }
        return (total != 0 && count != 0) ? total / Float(count) : nil
    }

    /// Port of DiscoverAppleSiliconCpuTempKeys: collect Tp* / Te* keys giving sane values.
    private static func discoverKeys() {
        guard !discovered else { return }
        let smc = STATSMC.shared
        guard smc.connect() != 0 else { return }
        let count = smc.keyCount()
        var index: UInt32 = 0
        while index < count, discoveredKeys.count < 32 {
            defer { index += 1 }
            guard let key = smc.keyName(at: index), key.count == 4 else { continue }
            let chars = Array(key)
            guard chars[0] == "T", chars[1] == "p" || chars[1] == "e" else { continue }
            guard let value = smc.readKey(key) else { continue }
            let result = value.floatValue
            if result > minCpuTemp, result < maxTemp { discoveredKeys.append(key) }
        }
        if count > 0 {
            discovered = true
            NSLog("STATTemperature discovered \(discoveredKeys.count) cpu temperature keys from \(count) smc keys")
        }
    }

    /// Port of GetCPUTemperature (Apple silicon).
    private static func appleSiliconTemperature() -> Float? {
        let type = STATCpuType.current
        if type == .intel { return nil }
        var keys: [String]?
        switch type {
        case .m1: keys = keysM1Early
        case .m1Pro, .m1Max, .m1Ultra: keys = keysM1
        case .m2, .m2Pro, .m2Max, .m2Ultra: keys = keysM2
        case .m3, .m3Pro, .m3Max, .m3Ultra: keys = keysM3
        case .m4, .m4Pro, .m4Max, .m4Ultra: keys = keysM4
        case .m5, .m5Pro, .m5Max, .m5Ultra: keys = keysM5
        default: break
        }
        if let keys, let temp = average(keys), temp > 0 { return temp }
        discoverKeys()
        guard !discoveredKeys.isEmpty else { return nil }
        return average(discoveredKeys)
    }
}

// MARK: - Fans (CmcFan)

enum STATFan {
    private nonisolated(unsafe) static var errorReports = 2

    /// Port of CmcGetFanCount (FNum, ui8).
    static func fanCount() -> Int {
        let smc = STATSMC.shared
        guard smc.connect() != 0, let value = smc.readKey("FNum") else { return -1 }
        return Int(value.floatValue)
    }

    /// Port of CmcGetFanSpeeds (F%dAc). Returns an empty array when there is no fan.
    static func fanSpeeds() -> [Double] {
        let count = fanCount()
        guard count > 0, count <= 9 else { return [] }
        var speeds = [Double](repeating: 0, count: count)
        for i in 0..<count {
            if let value = STATSMC.shared.readKey("F\(i)Ac") {
                speeds[i] = Double(value.floatValue)
            } else if errorReports > 0 {
                errorReports -= 1
                NSLog("STATFan read F\(i)Ac failed")
                let name = STATNotification.sensorError
                DispatchQueue.main.async { NotificationCenter.default.post(name: name, object: "F\(i)Ac") }
            }
        }
        return speeds
    }
}

// MARK: - IOHIDEventSystemClient temperature sensors (Apple silicon fallback)

/// Reads the Apple silicon die temperature sensors through the private IOHIDEventSystemClient API
/// (resolved with dlsym, so nothing breaks if the symbols go away).
enum STATHIDTemperature {
    private typealias CreateFn = @convention(c) (CFAllocator?) -> UnsafeMutableRawPointer?
    private typealias SetMatchingFn = @convention(c) (UnsafeMutableRawPointer, CFDictionary) -> Int32
    private typealias CopyServicesFn = @convention(c) (UnsafeMutableRawPointer) -> Unmanaged<CFArray>?
    private typealias CopyPropertyFn = @convention(c) (UnsafeRawPointer, CFString) -> Unmanaged<CFTypeRef>?
    private typealias CopyEventFn = @convention(c) (UnsafeRawPointer, Int64, Int32, Int64) -> UnsafeMutableRawPointer?
    private typealias GetFloatFn = @convention(c) (UnsafeMutableRawPointer, Int32) -> Double

    private struct API {
        let create: CreateFn
        let setMatching: SetMatchingFn
        let copyServices: CopyServicesFn
        let copyProperty: CopyPropertyFn
        let copyEvent: CopyEventFn
        let getFloat: GetFloatFn
    }

    private static let kIOHIDEventTypeTemperature: Int64 = 15

    private static let api: API? = {
        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW) else { return nil }
        func sym<T>(_ name: String, _ type: T.Type) -> T? {
            guard let pointer = dlsym(handle, name) else { return nil }
            return unsafeBitCast(pointer, to: type)
        }
        guard let create = sym("IOHIDEventSystemClientCreate", CreateFn.self),
              let setMatching = sym("IOHIDEventSystemClientSetMatching", SetMatchingFn.self),
              let copyServices = sym("IOHIDEventSystemClientCopyServices", CopyServicesFn.self),
              let copyProperty = sym("IOHIDServiceClientCopyProperty", CopyPropertyFn.self),
              let copyEvent = sym("IOHIDServiceClientCopyEvent", CopyEventFn.self),
              let getFloat = sym("IOHIDEventGetFloatValue", GetFloatFn.self) else { return nil }
        return API(create: create, setMatching: setMatching, copyServices: copyServices,
                   copyProperty: copyProperty, copyEvent: copyEvent, getFloat: getFloat)
    }()

    private nonisolated(unsafe) static var client: UnsafeMutableRawPointer?

    /// name -> °C for every temperature sensor (PrimaryUsagePage 0xff00, PrimaryUsage 5).
    static func readSensors() -> [String: Double] {
        guard let api else { return [:] }
        if client == nil {
            guard let created = api.create(kCFAllocatorDefault) else { return [:] }
            let matching = ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5] as CFDictionary
            _ = api.setMatching(created, matching)
            client = created
        }
        guard let client, let services = api.copyServices(client)?.takeRetainedValue() else { return [:] }
        var result: [String: Double] = [:]
        let field = Int32(truncatingIfNeeded: kIOHIDEventTypeTemperature << 16)
        for index in 0..<CFArrayGetCount(services) {
            guard let service = CFArrayGetValueAtIndex(services, index) else { continue }
            guard let name = api.copyProperty(service, "Product" as CFString)?.takeRetainedValue() as? String else { continue }
            guard let event = api.copyEvent(service, kIOHIDEventTypeTemperature, 0, 0) else { continue }
            let value = api.getFloat(event, field)
            Unmanaged<AnyObject>.fromOpaque(event).release()
            result[name] = value
        }
        return result
    }

    /// Average of the CPU cluster sensors (pACC / eACC), falling back to the PMU die sensors.
    static func cpuTemperature() -> Double? {
        let sensors = readSensors()
        guard !sensors.isEmpty else { return nil }
        func average(_ filter: (String) -> Bool) -> Double? {
            let values = sensors.filter { filter($0.key) && $0.value > 20 && $0.value < 110 }.map(\.value)
            return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        }
        return average { $0.hasPrefix("pACC") || $0.hasPrefix("eACC") }
            ?? average { $0.hasPrefix("PMU tdie") }
            ?? average { $0.hasPrefix("PMU") }
    }
}

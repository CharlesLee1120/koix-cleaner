// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Port of McMonitorFuction: builds the stat dictionaries with the original keys.
final class STATMonitorFunction {
    nonisolated(unsafe) static let shared = STATMonitorFunction()

    private let lock = NSLock()
    private var cpuInfo: STATCpuInfo?
    private var gpuInfo: STATGpuInfo?
    private var diskInfo: STATDiskInfo?
    private var memInfo: STATMemoryInfo?
    private var netInfo: STATNetInfo?
    private var debugCounter = 0

    /// Keys: ProcessCount, ThreadCount (strings), Ticks, Count, BrandStr, CpuUsage (Float, user+system of all cpus).
    func cpuStateInfo() -> [String: Any]? {
        lock.lock(); defer { lock.unlock() }
        if cpuInfo == nil { cpuInfo = STATCpuInfo() }
        guard let cpuInfo, let ticks = cpuInfo.getCpuUsage() else { return nil }
        let count = cpuInfo.cpuCount
        guard ticks.count >= count * 3 + 2 else { return nil }
        let usage = ticks[count * 3].floatValue + ticks[count * 3 + 1].floatValue
        var dict: [String: Any] = [
            "Ticks": ticks,
            "Count": NSNumber(value: count),
            "CpuUsage": NSNumber(value: usage),
        ]
        if let processCount = cpuInfo.updateProcessCount() { dict["ProcessCount"] = String(processCount) }
        if let threadCount = cpuInfo.updateThreadCount() { dict["ThreadCount"] = String(threadCount) }
        if let brand = cpuInfo.cpuBrandStr { dict["BrandStr"] = brand }
        return dict
    }

    /// Keys: usage (Double 0...1, max over GPUs).
    func gpuStateInfo() -> [String: Any]? {
        lock.lock(); defer { lock.unlock() }
        if gpuInfo == nil { gpuInfo = STATGpuInfo() }
        guard let gpuInfo else { return nil }
        gpuInfo.update()
        let usage = gpuInfo.cores.map(\.usage).max() ?? 0
        return ["usage": NSNumber(value: usage)]
    }

    /// Keys: DiskSpeed ([read, write] B/s), Volumnes ([STATVolumeInfo]).
    func diskStateInfo() -> [String: Any]? {
        lock.lock(); defer { lock.unlock() }
        if diskInfo == nil { diskInfo = STATDiskInfo() }
        guard let diskInfo else { return nil }
        let speed = diskInfo.getDiskReadWriteSpeed()
        let volumes = diskInfo.getVolumesInformation()
        if debugCounter % 3600 == 1 {
            for volume in volumes {
                NSLog("diskStateInfo volumeInfo: \(volume.volName ?? ""), dev name: \(volume.devName ?? "") -> total size: \(volume.totalBytes), free size \(volume.freeBytes)")
            }
        }
        debugCounter += 1
        var dict: [String: Any] = ["Volumnes": volumes]
        if let speed { dict["DiskSpeed"] = speed }
        return dict
    }

    /// Keys: SizeArray ([free, inactive, active, wired, total, available] bytes), memSpeed, memType, memPageInfo.
    func memoryStateInfo() -> [String: Any]? {
        lock.lock(); defer { lock.unlock() }
        if memInfo == nil { memInfo = STATMemoryInfo() }
        guard let memInfo, memInfo.updatePhysMemInfo(), let sizes = memInfo.physMemInfo else { return nil }
        // dictionaryWithObjectsAndKeys stops at the first nil, keep that behaviour.
        var dict: [String: Any] = ["SizeArray": sizes]
        if let speed = memInfo.memSpeed {
            dict["memSpeed"] = speed
            if let type = memInfo.memType {
                dict["memType"] = type
                if let pages = memInfo.pageInfo { dict["memPageInfo"] = pages }
            }
        }
        return dict
    }

    /// Keys: UpSpeed, DownSpeed (B/s), ipAddr.
    func netStateInfo(_ interfaceInfo: Bool) -> [String: Any]? {
        lock.lock(); defer { lock.unlock() }
        if netInfo == nil { netInfo = STATNetInfo() }
        guard let netInfo, let speed = netInfo.getNetworkSpeed(), speed.count == 2 else { return nil }
        if interfaceInfo { netInfo.getInterfaceInformation() }
        return [
            "UpSpeed": speed[1],
            "DownSpeed": speed[0],
            "ipAddr": netInfo.ipAddr ?? "",
        ]
    }

    /// Keys: CpuTemp (Double, 0 when unavailable like the original daemon reply).
    func tempStateInfo(_ completion: @escaping ([String: Any]) -> Void) {
        let temperature = STATSensors.cpuTemperature() ?? 0
        completion(["CpuTemp": NSNumber(value: temperature)])
    }

    /// Keys: fanArray ([["fanSpeed": NSNumber]]).
    func fanStateInfo(_ completion: @escaping ([String: Any]) -> Void) {
        let fans = STATSensors.fanSpeeds().map { ["fanSpeed": NSNumber(value: $0)] }
        completion(["fanArray": fans])
    }
}

/// Port of McStatMonitor: collects stats every 2 s on a serial queue and posts them on
/// NotificationCenter.default (STATNotification.*), only for the items shown in the status bar
/// (trayType, KXStatusType bits) or when the tray page is open. Network is always collected.
/// `@unchecked Sendable`: sampling runs on its own serial queue and results are posted as notifications.
final class STATMonitor: @unchecked Sendable {
    static let shared = STATMonitor()

    private let refreshInterval: TimeInterval = 2
    private let loopQueue = DispatchQueue(label: "org.koix.cleaner.monitor.loopgetdataqueue")
    private let function = STATMonitorFunction.shared
    private let storage = STATSampleStorage()
    private let lock = NSLock()

    private var _trayType = 0
    private var _isTrayPageOpen = false
    private var escThread = false
    private var processSamplerLifeCounter = 0
    private let isExistBattery: Bool

    private var cpuDict: [String: Any]?
    private var gpuDict: [String: Any]?
    private var fanDict: [String: Any]?
    private var memoryDict: [String: Any]?
    private var networkDict: [String: Any]?
    private var tempCpuDict: [String: Any]?
    private var diskDict: [String: Any]?

    var trayType: Int {
        get { lock.lock(); defer { lock.unlock() }; return _trayType }
        set { lock.lock(); _trayType = newValue; lock.unlock() }
    }

    var isTrayPageOpen: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _isTrayPageOpen }
        set { lock.lock(); _isTrayPageOpen = newValue; lock.unlock() }
    }

    var isProcessSamplerOn: Bool {
        lock.lock(); defer { lock.unlock() }
        return processSamplerLifeCounter > 0
    }

    private init() {
        isExistBattery = STATInfoHelp.checkBatteryExist()
        // first collection immediately, then every refreshInterval
        loopQueue.async { [weak self] in self?.collectAndSendSystemInfo() }
        loopStatData()
    }

    func startRunMonitor() {
        lock.lock(); escThread = false; lock.unlock()
    }

    func stopRunMonitor() {
        lock.lock(); escThread = true; lock.unlock()
    }

    private func loopStatData() {
        loopQueue.asyncAfter(deadline: .now() + refreshInterval) { [weak self] in
            guard let self else { return }
            autoreleasepool { self.collectAndSendSystemInfo() }
            self.loopStatData()
        }
    }

    private func wants(_ bit: Int) -> Bool {
        trayType & bit != 0 || isTrayPageOpen
    }

    private func collectAndSendSystemInfo() {
        lock.lock(); let stopped = escThread; lock.unlock()
        guard !stopped else { return }

        if let result = function.netStateInfo(true) { networkDict = result }
        if wants(KXStatusType.mem), let result = function.memoryStateInfo() { memoryDict = result }
        if wants(KXStatusType.fan) { function.fanStateInfo { [weak self] in self?.fanDict = $0 } }
        if wants(KXStatusType.cpu), let result = function.cpuStateInfo() { cpuDict = result }
        if wants(KXStatusType.disk), let result = function.diskStateInfo() { diskDict = result }
        if wants(KXStatusType.temperature) { function.tempStateInfo { [weak self] in self?.tempCpuDict = $0 } }
        if wants(KXStatusType.gpu), let result = function.gpuStateInfo() { gpuDict = result }

        var sample = false
        lock.lock()
        if processSamplerLifeCounter > 0 {
            processSamplerLifeCounter -= 1
            sample = true
        }
        lock.unlock()
        if sample { storage.sample() }

        sendStatInfoNotification()
    }

    private func post(_ name: Notification.Name, _ object: [String: Any]?) {
        guard let object else { return }
        NotificationCenter.default.post(name: name, object: object)
    }

    private func sendStatInfoNotification() {
        post(STATNotification.network, networkDict)
        if wants(KXStatusType.mem) { post(STATNotification.memory, memoryDict) }
        if wants(KXStatusType.temperature) { post(STATNotification.temperature, tempCpuDict) }
        if wants(KXStatusType.fan) { post(STATNotification.fan, fanDict) }
        if wants(KXStatusType.disk) { post(STATNotification.disk, diskDict) }
        if wants(KXStatusType.cpu) { post(STATNotification.cpu, cpuDict) }
        if wants(KXStatusType.gpu) { post(STATNotification.gpu, gpuDict) }
    }

    // MARK: - Public API

    func getDiskInfoDict() -> [String: Any] {
        if let diskDict = loopQueue.sync(execute: { self.diskDict }) { return diskDict }
        // A fresh value copy, stored once on the loop queue.
        nonisolated(unsafe) let result = function.diskStateInfo() ?? [:]
        loopQueue.async { self.diskDict = result }
        return result
    }

    /// @return array of STATProcessInfoData
    func processInfo() -> [STATProcessInfoData] {
        lock.lock()
        let needSample = processSamplerLifeCounter == 0
        processSamplerLifeCounter = 2
        lock.unlock()
        if needSample { storage.sample() }
        return storage.processInfoArray
    }

    func refreshProcessInfo() {
        storage.sample()
    }

    func fetchCacheProcessInfo() -> [STATProcessInfoData] {
        let origin = storage.originProcessInfoArray
        return origin.isEmpty ? storage.processInfoArray : origin
    }

    func setProcessPortStat(_ isStat: Bool) {
        storage.setProcessPortStat(isStat)
    }

    /// Battery presence checked at start (McStatInfoHelp.checkBatteryExist).
    var hasBattery: Bool { isExistBattery }
}

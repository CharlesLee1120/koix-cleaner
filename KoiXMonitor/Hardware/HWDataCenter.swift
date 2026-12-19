// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of HardwareBaseModel.
/// `@unchecked Sendable`: built on a background queue and handed to the main thread when done; not compiler-checked.
class HWHardwareBaseModel: NSObject, @unchecked Sendable {}

/// Port of HardwareInfoModel: up to three name/value pairs shown on one row.
final class HWHardwareInfoModel: HWHardwareBaseModel, @unchecked Sendable {
    var name1: String?
    var value1: String?
    var name2: String?
    var value2: String?
    var name3: String?
    var value3: String?

    func updateValue(withNewModel infoModel: HWHardwareInfoModel) {
        value1 = infoModel.value1
        value2 = infoModel.value2
        value3 = infoModel.value3
        name1 = infoModel.name1
        name2 = infoModel.name2
        name3 = infoModel.name3
    }
}

/// Port of HardwareType.
enum HWHardwareType: Int {
    case disk, processor, display, memory, electroic
}

/// Port of HardwareModel: one category row (disk, processor, ...) with its info rows.
final class HWHardwareModel: HWHardwareBaseModel, @unchecked Sendable {
    var hardwareType: HWHardwareType = .disk
    var iconName: String?
    var categoryName: String?
    var infoArr: [HWHardwareInfoModel] = []
    /// Battery only: charging.
    var isCharge = false
    /// Battery only: AC adapter connected.
    var isExternalCharge = false
    /// Battery only: charge percentage.
    var elecPercentage: String?

    func addHardwareInfoModel(_ infoModel: HWHardwareInfoModel) {
        infoArr.append(infoModel)
    }

    /// Refreshes the values (battery timer).
    func updateValue(withHardwareModel hardwareModel: HWHardwareModel) {
        infoArr = hardwareModel.infoArr
        if hardwareModel.hardwareType == .electroic {
            elecPercentage = hardwareModel.elecPercentage
            isCharge = hardwareModel.isCharge
            isExternalCharge = hardwareModel.isExternalCharge
        }
    }
}

/// Port of HardwareDataCenter.
/// `@unchecked Sendable`: each model is filled on a background queue and handed to the main thread when done.
final class HWDataCenter: @unchecked Sendable {
    static let shared = HWDataCenter()

    private var machineModel = HWMachineModel()
    private var displayModel = HWDisplayModel()
    private var memoryModel = HWMemoryModel()
    private var batteryModel: HWBatteryModel?
    private var diskModel = HWDiskModel()

    private func L(_ key: String) -> String { KXL(key, "Hardware") }

    /// Collects every model concurrently, then builds the rows (infoArr) and header (infoDic: name/value).
    func getAllHardwareInfo(_ infoBlock: @escaping @Sendable ([HWHardwareModel], [String: String]) -> Void) {
        let machineModel = HWMachineModel()
        let displayModel = HWDisplayModel()
        let memoryModel = HWMemoryModel()
        let batteryModel = HWBatteryModel()
        let diskModel = HWDiskModel()
        self.machineModel = machineModel
        self.displayModel = displayModel
        self.memoryModel = memoryModel
        self.batteryModel = batteryModel
        self.diskModel = diskModel

        let queue = DispatchQueue(label: "hardwareQueue", attributes: .concurrent)
        queue.async { diskModel.getHardWareInfo() }
        queue.async { machineModel.getHardWareInfo() }
        queue.async { displayModel.getHardWareInfo() }
        queue.async { memoryModel.getHardWareInfo() }
        queue.async { batteryModel.getHardWareInfo() }

        queue.async(flags: .barrier) { [self] in
            var infoArr: [HWHardwareModel] = []

            // Disk
            let disk = HWHardwareModel()
            disk.iconName = "disk"
            disk.hardwareType = .disk
            disk.categoryName = L("HardwareDataCenter_getAllHardwareInfoWithBlock_1558009402_1")
            for (index, zone) in diskModel.diskZoneArr.enumerated() {
                let info = HWHardwareInfoModel()
                info.name1 = "\(L("HardwareDataCenter_getAllHardwareInfoWithBlock_1558009402_1"))\(index + 1)"
                info.value1 = zone.diskName ?? ""
                info.name2 = L("HardwareDataCenter_getAllHardwareInfoWithBlock_1558009402_2")
                info.value2 = String.stringFromDiskSize(UInt64(max(0, zone.leftSize)))
                info.name3 = L("HardwareDataCenter_getAllHardwareInfoWithBlock_1558009402_3")
                info.value3 = String.stringFromDiskSize(UInt64(max(0, zone.maxSize)))
                disk.addHardwareInfoModel(info)
            }
            infoArr.append(disk)

            // Processor
            let processor = HWHardwareModel()
            processor.iconName = "processor"
            processor.hardwareType = .processor
            processor.categoryName = L("HardwareDataCenter_getAllHardwareInfoWithBlock_1558009402_4")
            let processorInfo = HWHardwareInfoModel()
            processorInfo.name1 = L("HardwareDataCenter_getAllHardwareInfoWithBlock_1558009402_5")
            processorInfo.value1 = machineModel.cpuName ?? ""
            // Apple silicon has no processor speed.
            if let speed = machineModel.cpuSpeed {
                processorInfo.name2 = L("HardwareDataCenter_getAllHardwareInfoWithBlock_1558009402_6")
                processorInfo.value2 = speed
            }
            processorInfo.name3 = L("HardwareDataCenter_getAllHardwareInfoWithBlock_1558009402_7")
            processorInfo.value3 = machineModel.cpuCores ?? ""
            processor.addHardwareInfoModel(processorInfo)
            if let cpuName = machineModel.cpuName, !cpuName.lowercased().contains("unknown") {
                infoArr.append(processor)
            } else {
                NSLog("HWDataCenter: cpuName = \(machineModel.cpuName ?? "nil")")
            }

            // Graphics
            let display = HWHardwareModel()
            display.iconName = "graphic"
            display.hardwareType = .display
            display.categoryName = L("HardwareDataCenter_getAllHardwareInfoWithBlock_1558009402_8")
            for graphic in displayModel.grapicArr {
                let info = HWHardwareInfoModel()
                info.name1 = L("HardwareDataCenter_getAllHardwareInfoWithBlock_1558009402_9")
                info.value1 = graphic.graphicModel ?? ""
                if let size = graphic.graphicSize {
                    info.name2 = L("HardwareDataCenter_getAllHardwareInfoWithBlock_1558009402_10")
                    info.value2 = size
                }
                for screen in graphic.screenArr where screen.isMainScreen {
                    info.name3 = L("HardwareDataCenter_getAllHardwareInfoWithBlock_1558009402_11")
                    info.value3 = screen.resolution ?? ""
                }
                display.addHardwareInfoModel(info)
            }
            infoArr.append(display)

            // Memory
            let memory = HWHardwareModel()
            memory.iconName = "memory"
            memory.hardwareType = .memory
            memory.categoryName = L("HardwareDataCenter_getAllHardwareInfoWithBlock_1558009402_12")
            let banks = memoryModel.memBankArr
            let memCount = banks.count
            let loopCount = memCount / 2
            let bankFormat = L("HardwareDataCenter_getAllHardwareInfoWithBlock_NSString_13")
            func bankText(_ bank: HWMemBankModel) -> String {
                "\(bank.memSize ?? "(null)") \(bank.memBankType ?? "(null)")(\(bank.memSpeed ?? "(null)"))"
            }
            for memIndex in 0..<loopCount {
                let arrIndex = memIndex * 2
                if arrIndex + 1 < memCount {
                    let info = HWHardwareInfoModel()
                    info.name1 = String(format: bankFormat, arrIndex + 1)
                    info.value1 = bankText(banks[arrIndex])
                    info.name2 = String(format: bankFormat, arrIndex + 2)
                    info.value2 = bankText(banks[arrIndex + 1])
                    memory.addHardwareInfoModel(info)
                }
            }
            let lastBank = banks.last
            if memCount > 0, memCount == loopCount * 2 + 1, let lastBank {
                let info = HWHardwareInfoModel()
                info.name1 = String(format: bankFormat, memCount)
                // Apple silicon: only the size.
                info.value1 = lastBank.memBankType != nil ? bankText(lastBank) : (lastBank.memSize ?? "(null)")
                memory.addHardwareInfoModel(info)
            }
            if lastBank?.memSize != nil {
                infoArr.append(memory)
            } else {
                NSLog("HWDataCenter: memSize is nil")
            }

            // Battery
            if batteryModel.isExistBattery() {
                infoArr.append(assembleBattModel(batteryModel))
            }

            var systemVersion = machineModel.systemVersion ?? ""
            if KXLanguage.isChinese {
                systemVersion = systemVersion.replacingOccurrences(of: "Version", with: "版本")
                    .replacingOccurrences(of: "Build", with: "版号")
            } else {
                systemVersion = systemVersion.replacingOccurrences(of: "版本", with: "Version")
                    .replacingOccurrences(of: "版号", with: "Build")
            }
            let value: String
            if let year = machineModel.yearString {
                value = "(\(year),\(systemVersion))"
            } else {
                value = "(\(systemVersion))"
            }
            var infoDic: [String: String] = ["value": value]
            if let name = machineModel.machineName { infoDic["name"] = name }
            infoBlock(infoArr, infoDic)
        }
    }

    /// Whether the machine has a battery (valid after getAllHardwareInfo).
    func getIsHaveBattery() -> Bool {
        batteryModel?.haveBattery ?? false
    }

    private func assembleBattModel(_ batteryModel: HWBatteryModel) -> HWHardwareModel {
        let batt = HWHardwareModel()
        batt.iconName = "battery"
        batt.hardwareType = .electroic
        batt.isCharge = batteryModel.ischarge
        batt.isExternalCharge = batteryModel.batExternalCharge
        batt.elecPercentage = batteryModel.percentage
        batt.categoryName = L("HardwareDataCenter_getAllHardwareInfoWithBlock_1558009402_14")
        let info = HWHardwareInfoModel()
        info.name1 = L("HardwareDataCenter_getAllHardwareInfoWithBlock_1558009402_15")
        let percentage = batteryModel.percentage ?? "(null)"
        if let current = batteryModel.currentCapacity {
            info.value1 = "\(percentage) (\(current)mAh/\(batteryModel.maxCapacity ?? "(null)")mAh)"
        } else {
            // Apple silicon has no capacity details.
            info.value1 = percentage
        }
        info.name2 = L("HardwareDataCenter_getAllHardwareInfoWithBlock_1558009402_16")
        info.value2 = batteryModel.loopCount ?? ""
        let status = batteryModel.status == "Good"
            ? L("HardwareDataCenter_getAllHardwareInfoWithBlock_1558009402_17")
            : L("HardwareDataCenter_getAllHardwareInfoWithBlock_1558009402_18")
        info.name3 = L("HardwareDataCenter_getAllHardwareInfoWithBlock_1558009402_19")
        if let health = batteryModel.healthMaxCapacity {
            info.value3 = "\(status)(\(health))"
        } else {
            info.value3 = status
        }
        batt.addHardwareInfoModel(info)
        return batt
    }

    @discardableResult func getMachineInfo() -> Bool { machineModel.getHardWareInfo() }
    @discardableResult func getDisplayInfo() -> Bool { displayModel.getHardWareInfo() }
    @discardableResult func getMemoryInfo() -> Bool { memoryModel.getHardWareInfo() }

    /// Re-reads the battery on a background queue.
    func getBatteryInfo(_ infoBlock: @escaping @Sendable (Bool, HWHardwareModel) -> Void) {
        DispatchQueue.global().async { [self] in
            let model = HWBatteryModel()
            let ret = model.getHardWareInfo()
            infoBlock(ret, assembleBattModel(model))
        }
    }
}

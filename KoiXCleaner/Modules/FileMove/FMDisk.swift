// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import DiskArbitration

// Disk scanning based on DiskArbitrationPrivateFunctions (from Aaron Burghardt's
// DiskArbitrator), on the public DiskArbitration API.

extension Notification.Name {
    static let fmDiskDidAppear = Notification.Name("DADiskDidAppearNotification")
    static let fmDiskDidDisappear = Notification.Name("DADiskDidDisppearNotification")
    static let fmDiskDidChange = Notification.Name("DADiskDidChangeNotification")
}

/// Port of Disk: one instance per DADisk (unique by CFHash).
final class FMDisk: NSObject {
    private(set) var disk: DADisk?
    private let diskHash: Int
    var bsdName: String
    var diskDescription: [String: Any]
    weak var parent: FMDisk?
    var children = Set<FMDisk>()
    var mountPath: String?

    /// All known disks (port of `uniqueDisks`).
    fileprivate nonisolated(unsafe) static var uniqueDisks: [FMDisk] = []

    static func uniqueDisk(for diskRef: DADisk, create: Bool) -> FMDisk? {
        let hash = Int(bitPattern: UInt(CFHash(diskRef)))
        if let existing = uniqueDisks.first(where: { $0.diskHash == hash }) { return existing }
        return create ? FMDisk(diskRef: diskRef, shouldCreateParent: true) : nil
    }

    private init(diskRef: DADisk, shouldCreateParent: Bool) {
        disk = diskRef
        diskHash = Int(bitPattern: UInt(CFHash(diskRef)))
        if let name = DADiskGetBSDName(diskRef) {
            bsdName = String(cString: name)
        } else {
            bsdName = ""
        }
        diskDescription = FMDisk.description(of: diskRef)
        super.init()
        if !isWholeDisk, let parentRef = DADiskCopyWholeDisk(diskRef),
           let parentDisk = FMDisk.uniqueDisk(for: parentRef, create: shouldCreateParent) {
            parent = parentDisk
            parentDisk.children.insert(self)
        }
        FMDisk.uniqueDisks.append(self)
    }

    fileprivate static func description(of diskRef: DADisk) -> [String: Any] {
        (DADiskCopyDescription(diskRef) as NSDictionary? as? [String: Any]) ?? [:]
    }

    override var hash: Int { diskHash }

    override func isEqual(_ object: Any?) -> Bool {
        (object as? FMDisk)?.diskHash == diskHash
    }

    override var description: String {
        "<FMDisk BSDName=\(bsdName), mounted=\(isMounted ? "yes" : "no"), parentName=\(parent?.bsdName ?? "nil"), childrenCount=\(children.count), mountPath=\(mountPath ?? "nil"), desc=\(diskDescription)>"
    }

    fileprivate func diskDidDisappear() {
        FMDisk.uniqueDisks.removeAll { $0 === self }
        parent?.children.remove(self)
        disk = nil
        parent = nil
        children.removeAll()
        mountPath = nil
    }

    private func bool(_ key: CFString) -> Bool {
        (diskDescription[key as String] as? Bool) ?? false
    }

    var isMountable: Bool { bool(kDADiskDescriptionVolumeMountableKey) }
    var isMounted: Bool { diskDescription[kDADiskDescriptionVolumePathKey as String] != nil }
    var isWholeDisk: Bool { bool(kDADiskDescriptionMediaWholeKey) }
    var isLeaf: Bool { bool(kDADiskDescriptionMediaLeafKey) }
    var isNetworkVolume: Bool { bool(kDADiskDescriptionVolumeNetworkKey) }
    var isWritable: Bool { bool(kDADiskDescriptionMediaWritableKey) }
    var isEjectable: Bool { bool(kDADiskDescriptionMediaEjectableKey) }
    var isRemovable: Bool { bool(kDADiskDescriptionMediaRemovableKey) }
    var isInternal: Bool { bool(kDADiskDescriptionDeviceInternalKey) }

    var isHFS: Bool {
        (diskDescription[kDADiskDescriptionVolumeKindKey as String] as? String) == "hfs"
    }

    var isDMG: Bool {
        (diskDescription[kDADiskDescriptionDeviceModelKey as String] as? String) == "Disk Image"
    }

    var volumeURL: URL? {
        diskDescription[kDADiskDescriptionVolumePathKey as String] as? URL
    }

    var isFileSystemWritable: Bool {
        guard isWritable, let url = volumeURL else { return false }
        var fsstat = statfs()
        guard statfs(url.path, &fsstat) == 0 else { return false }
        return (fsstat.f_flags & UInt32(MNT_RDONLY)) == 0
    }

    /// "disk2s1" → 2001, for sorting.
    var bsdNameNumber: Int {
        let scanner = Scanner(string: bsdName)
        _ = scanner.scanString("disk")
        let device = scanner.scanInt() ?? 0
        _ = scanner.scanString("s")
        let slice = scanner.scanInt() ?? 0
        return device * 1000 + slice
    }
}

/// Port of InitializeDiskArbitration / UnregisterDiskCallback and the three DA callbacks.
enum FMDiskArbitration {
    private nonisolated(unsafe) static var session: DASession?
    private nonisolated(unsafe) static var isInitialized = false

    static func initialize() {
        if isInitialized { return }
        isInitialized = true
        guard let session = DASessionCreate(kCFAllocatorDefault) else {
            NSLog("FileMove: failed to create Disk Arbitration session")
            isInitialized = false
            return
        }
        self.session = session
        DASessionScheduleWithRunLoop(session, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        let matching = [kDADiskDescriptionVolumeNetworkKey as String: false] as CFDictionary
        DARegisterDiskAppearedCallback(session, matching, diskAppeared, nil)
        DARegisterDiskDisappearedCallback(session, matching, diskDisappeared, nil)
        DARegisterDiskDescriptionChangedCallback(session, matching, nil, diskDescriptionChanged, nil)
    }

    static func unregister() {
        isInitialized = false
        if let session {
            DASessionUnscheduleFromRunLoop(session, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        }
        session = nil
        FMDisk.uniqueDisks.removeAll()
    }

    /// Rejects disks without a BSD name and partitions that are not media leaves.
    static func validate(_ diskRef: DADisk) -> Bool {
        guard DADiskGetBSDName(diskRef) != nil else { return false }
        let desc = FMDisk.description(of: diskRef)
        guard let whole = desc[kDADiskDescriptionMediaWholeKey as String] as? Bool else { return false }
        if !whole {
            guard let leaf = desc[kDADiskDescriptionMediaLeafKey as String] as? Bool, leaf else { return false }
        }
        return true
    }

    private static func isExternalVolume(_ disk: FMDisk) -> Bool {
        !disk.isInternal && !disk.isWholeDisk && !disk.isDMG
    }

    private static let diskAppeared: DADiskAppearedCallback = { diskRef, _ in
        guard FMDiskArbitration.validate(diskRef),
              let disk = FMDisk.uniqueDisk(for: diskRef, create: true) else { return }
        if FMDiskArbitration.isExternalVolume(disk) {
            NotificationCenter.default.post(name: .fmDiskDidAppear, object: disk)
        }
    }

    private static let diskDisappeared: DADiskDisappearedCallback = { diskRef, _ in
        guard let disk = FMDisk.uniqueDisk(for: diskRef, create: false) else { return }
        if FMDiskArbitration.isExternalVolume(disk) {
            NotificationCenter.default.post(name: .fmDiskDidDisappear, object: disk)
            disk.diskDidDisappear()
        }
    }

    private static let diskDescriptionChanged: DADiskDescriptionChangedCallback = { diskRef, _, _ in
        let hash = Int(bitPattern: UInt(CFHash(diskRef)))
        for disk in FMDisk.uniqueDisks where disk.hash == hash {
            disk.diskDescription = FMDisk.description(of: diskRef)
            if FMDiskArbitration.isExternalVolume(disk) {
                NotificationCenter.default.post(name: .fmDiskDidChange, object: disk)
            }
        }
    }
}

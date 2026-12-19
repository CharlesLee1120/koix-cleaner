// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Port of KXPurgeRAM ("释放内存"). Tries the user-space methods of the original first
/// (touch then release a huge anonymous mapping / malloc block / zone so the kernel reclaims
/// inactive and purgeable pages); only if all of them fail, falls back to `/usr/sbin/purge`
/// through the administrator prompt (the original went through the root daemon).
/// Blocking: call off the main thread.
enum STATPurgeRAM {
    private static let lock = NSLock()
    private nonisolated(unsafe) static var lastPurge: TimeInterval = 0

    /// Returns the number of bytes that became free (0 if none or rate limited to once every 10 s).
    @discardableResult
    static func purge() -> UInt64 {
        lock.lock()
        let now = Date.timeIntervalSinceReferenceDate
        if now - lastPurge < 10 {
            lock.unlock()
            sleep(1)
            return 0
        }
        lastPurge = now
        lock.unlock()

        let free1 = physMemoryInfo()?[0] ?? 0
        if !purgeByLocal() {
            purgeBySystem()
        }
        // wait for the system to refresh its memory statistics
        sleep(1)
        if let free2 = physMemoryInfo()?[0], free2 > free1 {
            return free2 - free1
        }
        return 0
    }

    /// Port of purgeByLocal (15 s timeout).
    static func purgeByLocal() -> Bool {
        let group = DispatchGroup()
        // Guarded by resultLock.
        nonisolated(unsafe) var result = false
        let resultLock = NSLock()
        DispatchQueue.global().async(group: group) {
            var ok = false
            if purgeRamByHugeMMAPFree() == 0 { ok = true }
            else if purgeRamByHugeMallocFree() == 0 { ok = true }
            else if purgeRamByZoneAlloc() == 0 { ok = true }
            resultLock.lock(); result = ok; resultLock.unlock()
        }
        _ = group.wait(timeout: .now() + 15)
        resultLock.lock(); defer { resultLock.unlock() }
        return result
    }

    /// Port of purgeBySystem: `purge` needs root, so ask for the administrator password.
    @discardableResult
    static func purgeBySystem() -> Bool {
        STATPrivileged.run("/usr/sbin/purge")
    }

    /// Port of GetPhysMemoryInfo2: free / inactive / active / wired / purgeable bytes.
    private static func physMemoryInfo() -> [UInt64]? {
        var pageSize: vm_size_t = 0
        guard host_page_size(mach_host_self(), &pageSize) == KERN_SUCCESS else { return nil }
        var stat = vm_statistics_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &stat) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_VM_INFO, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return nil }
        let page = UInt64(pageSize)
        return [UInt64(stat.free_count) * page, UInt64(stat.inactive_count) * page, UInt64(stat.active_count) * page,
                UInt64(stat.wire_count) * page, UInt64(stat.purgeable_count) * page]
    }

    private static func touchPages(_ pointer: UnsafeMutableRawPointer, _ size: UInt64) {
        let pageSize = UInt64(getpagesize())
        var offset: UInt64 = 0
        while offset < size {
            pointer.storeBytes(of: 0xAA, toByteOffset: Int(offset), as: UInt8.self)
            offset += pageSize
        }
    }

    /// mmap an anonymous region of free + inactive + purgeable, touch every page, unmap.
    private static func purgeRamByHugeMMAPFree() -> Int32 {
        guard let before = physMemoryInfo() else { return -1 }
        let allocSize = before[0] + before[1] + before[4]
        if allocSize == 0 { return 0 }
        guard allocSize <= UInt64(Int.max) else { return -1 }
        let mem = mmap(nil, Int(allocSize), PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0)
        guard let mem, mem != MAP_FAILED else {
            NSLog("purgeRamByHugeMMAPFree mmap failed")
            return -1
        }
        NSLog("purgeRamByHugeMMAPFree totalFree: \(allocSize)")
        touchPages(mem, allocSize)
        munmap(mem, Int(allocSize))
        malloc_zone_pressure_relief(malloc_default_zone(), 0)
        return 0
    }

    /// Same with one huge malloc block.
    private static func purgeRamByHugeMallocFree() -> Int32 {
        guard let before = physMemoryInfo() else { return -1 }
        let allocSize = before[0] + before[1] + before[4]
        if allocSize == 0 { return 0 }
        guard allocSize <= UInt64(Int.max), let mem = malloc(Int(allocSize)) else { return -1 }
        NSLog("purgeRamByHugeMallocFree totalFree: \(allocSize)")
        touchPages(mem, allocSize)
        free(mem)
        if let zone = malloc_default_zone() { malloc_zone_pressure_relief(zone, 0) }
        return 0
    }

    /// Allocate free (+ part of inactive) memory in a private malloc zone on every core, then destroy it.
    private static func purgeRamByZoneAlloc() -> Int32 {
        guard let info = physMemoryInfo() else { return -1 }
        var totalFree = info[0]
        if info[1] <= info[0] {
        } else if info[1] <= info[0] * 2 {
            totalFree += info[1] / 4
        } else if info[1] < info[0] * 4 {
            totalFree += info[1] / 2
        } else {
            totalFree += info[1]
        }
        if totalFree == 0 { return 0 }
        let processors = UInt64(ProcessInfo.processInfo.processorCount)
        guard totalFree <= UInt64(Int.max), let newZone = malloc_create_zone(vm_size_t(totalFree), 0) else { return -1 }
        // malloc zones are thread-safe.
        nonisolated(unsafe) let zone = newZone
        let unitSize: UInt64 = 0x1000
        let allocCount = (totalFree / processors) / unitSize
        DispatchQueue.concurrentPerform(iterations: Int(processors)) { _ in
            guard let pointer = malloc_zone_calloc(zone, Int(allocCount), Int(unitSize)) else { return }
            var count: UInt64 = 0
            while count < allocCount {
                pointer.storeBytes(of: UInt8(truncatingIfNeeded: count), toByteOffset: Int(count * unitSize), as: UInt8.self)
                count += 1
            }
        }
        malloc_destroy_zone(zone)
        return 0
    }
}

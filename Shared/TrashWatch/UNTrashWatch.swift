// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import CoreServices

/// Port of AppTrashDel + the monitor's TrashCheckMonitor / trashCheck(): watches ~/.Trash and,
/// when an app is dropped there, offers to remove its leftovers (UNTrashWatchWindowController).
///
/// The original installed a launchd agent watching ~/.Trash that woke the monitor; here an
/// FSEvents stream does the same while the process runs. Like the original, the Trash is always
/// tracked once started and `KXPrefKey.enableTrashWatch` decides whether the prompt appears, so
/// toggling the preference takes effect immediately.
///
/// `stream` and `windowControllers` are used on the main thread only, scans run on `checkQueue`.
final class UNTrashWatch: @unchecked Sendable {
    static let shared = UNTrashWatch()

    private let checkQueue = DispatchQueue(label: "checkQueue")
    private var stream: FSEventStreamRef?
    private var windowControllers: [UNTrashWatchWindowController] = []

    private init() {}

    var isRunning: Bool { stream != nil }

    func start() {
        guard stream == nil else { return }
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, _, _, _, _ in
            guard let info else { return }
            Unmanaged<UNTrashWatch>.fromOpaque(info).takeUnretainedValue().trashChanged()
        }
        guard let created = FSEventStreamCreate(kCFAllocatorDefault, callback, &context, [Self.trashPath] as CFArray,
                                                FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 1.0,
                                                FSEventStreamCreateFlags(kFSEventStreamCreateFlagNone)) else {
            NSLog("[TrashWatch] can't watch %@", Self.trashPath)
            return
        }
        FSEventStreamSetDispatchQueue(created, checkQueue)
        FSEventStreamStart(created)
        stream = created
    }

    func stop() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }

    // MARK: TrashCheckMonitor

    static var trashPath: String { UNPath.expand("~/.Trash") }

    /// ~/Library/Application Support/org.koix.cleaner/trashLog, shared by the app and the monitor.
    private static var trashLogFile: String {
        UNPath.expand("~/Library/Application Support/\(KXConstants.mainBundleID)/trashLog")
    }

    private static func currentTrashApps() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: trashPath)) ?? []).filter { $0.hasSuffix(".app") }
    }

    private static let logLock = NSLock()

    /// Records apps KoiX Cleaner itself moves to the Trash (uninstalled bundles) as already seen,
    /// so they don't trigger the leftover prompt. The original deleted them instead of trashing them.
    static func markAsHandled(trashNames names: [String]) {
        let apps = names.filter { $0.hasSuffix(".app") }
        guard !apps.isEmpty else { return }
        logLock.lock(); defer { logLock.unlock() }
        var log = NSArray(contentsOfFile: trashLogFile) as? [String] ?? currentTrashApps()
        for name in apps where !log.contains(name) { log.append(name) }
        try? FileManager.default.createDirectory(atPath: UNPath.deletingLast(trashLogFile), withIntermediateDirectories: true)
        (log as NSArray).write(toFile: trashLogFile, atomically: true)
    }

    /// Apps that appeared in the Trash since the last check (the list is saved every time).
    private func newTrashApps() -> [String] {
        Self.logLock.lock()
        let old = NSArray(contentsOfFile: Self.trashLogFile) as? [String]
        let current = Self.currentTrashApps()
        try? FileManager.default.createDirectory(atPath: UNPath.deletingLast(Self.trashLogFile), withIntermediateDirectories: true)
        (current as NSArray).write(toFile: Self.trashLogFile, atomically: true)
        Self.logLock.unlock()
        // First check ever: only record.
        guard let old else { return [] }
        if current.isEmpty || Set(old) == Set(current) { return [] }
        var result: [String] = []
        let dmgPredicate = NSPredicate(format: "SELF MATCHES[c] %@", "/Volumes/[^/]*/[^/]*[.]app")
        for item in current where !old.contains(item) {
            let appPath = UNPath.join(Self.trashPath, item)
            guard let id = Bundle(path: appPath)?.bundleIdentifier else { continue }
            if id.hasPrefix("com.apple.") || id.hasPrefix(KXConstants.mainBundleID) || id.hasPrefix(KXConstants.monitorBundleID) { continue }
            // Still running.
            if !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty { continue }
            // Another copy is still installed (a mounted DMG doesn't count).
            if let other = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)?.path,
               !other.hasPrefix(Self.trashPath), !dmgPredicate.evaluate(with: other) { continue }
            if !FileManager.default.fileExists(atPath: appPath) { continue }
            result.append(item)
        }
        return result
    }

    /// Port of the monitor's trashCheck().
    private func trashChanged() {
        let apps = newTrashApps()
        guard KXSharedDefaults.bool(KXPrefKey.enableTrashWatch), !apps.isEmpty else { return }
        // Only one process prompts: the status bar monitor when it runs, as in the original.
        if Bundle.main.bundleIdentifier != KXConstants.monitorBundleID,
           !NSRunningApplication.runningApplications(withBundleIdentifier: KXConstants.monitorBundleID).isEmpty {
            return
        }
        delTrashOfApps(apps)
    }

    // MARK: AppTrashDel

    private var resolvedTrashDirectory: String { UNPath.resolved(Self.trashPath) }

    private func isDirectTrashItemName(_ item: String) -> Bool {
        !item.isEmpty && !item.contains("/") && item != "." && item != ".."
    }

    /// The item must still be a direct child of the Trash after resolving links.
    private func resolvedSafeTrashAppPath(_ item: String) -> String? {
        guard isDirectTrashItemName(item) else { return nil }
        let resolved = UNPath.resolved(UNPath.join(Self.trashPath, item))
        guard FileManager.default.fileExists(atPath: resolved) else { return nil }
        guard UNPath.deletingLast(resolved) == resolvedTrashDirectory else {
            NSLog("delTrashOfApps skip item not remaining a trash direct child: %@ -> %@", item, resolved)
            return nil
        }
        return resolved
    }

    private func shouldSkipProtectedBundleID(_ id: String?) -> Bool {
        guard let id, !id.isEmpty else { return true }
        return id.hasPrefix("com.apple.") || id.hasPrefix(KXConstants.mainBundleID) || id.hasPrefix(KXConstants.monitorBundleID)
    }

    private func pathIsInstalledOutsideTrash(_ path: String?, trashDir: String) -> Bool {
        guard let path, !path.isEmpty, !trashDir.isEmpty else { return false }
        let resolved = UNPath.resolved(path)
        if resolved.hasPrefix(trashDir) { return false }
        if NSPredicate(format: "SELF MATCHES[c] %@", "/Volumes/[^/]*/[^/]*[.]app").evaluate(with: resolved) { return false }
        return true
    }

    private func isNameStillInstalled(_ claimed: UNTrashAppIdentity, trashDir: String) -> Bool {
        var seen = Set<String>()
        for name in [claimed.appName, claimed.executableName, claimed.showName].compactMap({ $0 }) where !name.isEmpty && !seen.contains(name) {
            seen.insert(name)
            if pathIsInstalledOutsideTrash(NSWorkspace.shared.fullPath(forApplication: name), trashDir: trashDir) { return true }
        }
        return false
    }

    private func installedIdentitiesForTrashSkip() -> [UNTrashAppIdentity] {
        let manager = UNLocalAppListManager.shared
        var apps = manager.appsList
        if apps.isEmpty { apps = manager.enumLocalAppsWithPath() }
        let trashDir = resolvedTrashDirectory
        return apps.filter { !$0.bundlePath.hasPrefix(trashDir) }.map {
            UNTrashAppIdentity(bundleID: $0.bundleID, appName: $0.appName, executableName: $0.executableName, showName: $0.showName)
        }
    }

    /// A trashed app that still looks installed (same bundle ID, name or company) is not offered,
    /// so a fake app dropped in the Trash can't point the cleaner at a real app's files.
    private func shouldSkipTrashItem(_ appPath: String, bundle: Bundle, installed: [UNTrashAppIdentity]) -> Bool {
        let id = bundle.bundleIdentifier
        if shouldSkipProtectedBundleID(id) { return true }
        if let id, !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty { return true }
        let trashDir = resolvedTrashDirectory
        if let id, pathIsInstalledOutsideTrash(NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)?.path, trashDir: trashDir) {
            return true
        }
        let app = UNLocalApp(path: appPath)
        let claimed = UNTrashAppIdentity(bundleID: app.bundleID ?? id, appName: app.appName,
                                         executableName: app.executableName, showName: app.showName)
        if isNameStillInstalled(claimed, trashDir: trashDir) { return true }
        return UNTrashInstalledMatch.claimed(claimed, matchesInstalled: installed)
    }

    /// `apps` are names of items directly inside ~/.Trash.
    func delTrashOfApps(_ apps: [String]) {
        guard !apps.isEmpty, KXSharedDefaults.bool(KXPrefKey.enableTrashWatch) else { return }
        checkQueue.async {
            let installed = self.installedIdentitiesForTrashSkip()
            var found: [UNLocalApp] = []
            for item in apps {
                guard let appPath = self.resolvedSafeTrashAppPath(item),
                      let bundle = Bundle(path: appPath), bundle.bundleIdentifier != nil,
                      !self.shouldSkipTrashItem(appPath, bundle: bundle, installed: installed) else { continue }
                let app = UNLocalApp(path: appPath)
                app.scanFileItems(.trashLeftover)
                guard app.fileItemCount >= 1 else { continue }
                found.append(app)
            }
            guard !found.isEmpty else { return }
            DispatchQueue.main.async { self.showUninstaller(found) }
        }
    }

    @MainActor
    private func showUninstaller(_ apps: [UNLocalApp]) {
        for app in apps {
            let controller = UNTrashWatchWindowController(soft: app)
            controller.onFinished = { [weak self, weak controller] in
                self?.windowControllers.removeAll { $0 === controller }
            }
            windowControllers.append(controller)
            controller.show()
        }
    }
}

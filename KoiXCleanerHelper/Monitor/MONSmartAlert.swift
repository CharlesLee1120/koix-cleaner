// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import UserNotifications

/// The status bar's "智能提醒": four switches in the "系统功能" tab, each posting a system
/// notification when its condition is met.
///
/// - disk: the startup volume has less than 10 GB available (again after 24 h, or right away
///   once it went back above 12 GB and dropped again).
/// - memory: the system reports warning or critical memory pressure (at most every 30 min).
/// - temperature: the CPU stays at 95 °C or more for 2 minutes (at most every hour).
/// - download: a file of 1 GB or more lands in ~/Downloads (files already there when the
///   watch starts are ignored).
///
/// Switch states live in the helper's own defaults; all start off. Turning one on asks for
/// notification permission. The helper is the notification center's only client, so this
/// object is its delegate.
@MainActor
final class MONSmartAlert: NSObject {
    enum Kind: String, CaseIterable {
        case disk, memory, temperature, download
    }

    enum Authorization {
        case unknown, authorized, denied
    }

    static let shared = MONSmartAlert()
    /// Posted on the main thread when a switch or the notification authorization changed.
    static let stateChanged = Notification.Name("MONSmartAlertStateChanged")

    static let lowDiskBytes: Int64 = 10_000_000_000
    private static let diskRearmBytes: Int64 = 12_000_000_000
    private static let diskRemindInterval: TimeInterval = 24 * 3600
    private static let memoryRemindInterval: TimeInterval = 30 * 60
    static let highTemperature: Double = 95
    /// Consecutive hot samples, one per tick: 4 × 30 s = 2 minutes.
    private static let highTemperatureSamples = 4
    private static let temperatureRemindInterval: TimeInterval = 3600
    nonisolated static let largeDownloadBytes: Int64 = 1_000_000_000
    private static let tickInterval: TimeInterval = 30
    /// A download counts as finished once it was not modified for this long.
    nonisolated private static let downloadSettleTime: TimeInterval = 5
    /// Partial downloads of Safari, Chrome, Firefox and others.
    nonisolated private static let partialExtensions: Set<String> = ["download", "crdownload", "part", "partial", "tmp", "opdownload"]

    private static let spaceAnalyseTool = "McSpaceAnalyseWndController"
    private static let bigFileTool = "McBigFileWndController"

    private(set) var authorization: Authorization = .unknown
    private let defaults = UserDefaults.standard
    private var timer: Timer?
    private var memorySource: DispatchSourceMemoryPressure?
    private var downloadsSource: DispatchSourceFileSystemObject?
    private var downloadsScanPending = false
    /// Large files in ~/Downloads already handled (present at start, or alerted).
    private var knownDownloads: Set<String> = []
    private var downloadsBaselineReady = false
    private var hotSamples = 0
    private var registeredCategoryLanguage: String?

    private override init() { super.init() }

    // MARK: switches

    func isEnabled(_ kind: Kind) -> Bool {
        defaults.bool(forKey: Self.enabledKey(kind))
    }

    func setEnabled(_ kind: Kind, _ on: Bool) {
        defaults.set(on, forKey: Self.enabledKey(kind))
        if on { requestAuthorization() }
        applyWatchers()
        postStateChanged()
    }

    var isAnyEnabled: Bool { Kind.allCases.contains(where: isEnabled) }

    // MARK: lifecycle

    func start() {
        UNUserNotificationCenter.current().delegate = self
        refreshAuthorization()
        applyWatchers()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        memorySource?.cancel()
        memorySource = nil
        stopDownloadsWatch()
    }

    /// Starts or stops each watcher to match the switches.
    private func applyWatchers() {
        let needsTimer = isEnabled(.disk) || isEnabled(.temperature) || isEnabled(.download)
        if needsTimer, timer == nil {
            let timer = Timer(timeInterval: Self.tickInterval, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
            timer.tolerance = 5
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        } else if !needsTimer {
            timer?.invalidate()
            timer = nil
        }
        if !isEnabled(.temperature) { hotSamples = 0 }

        if isEnabled(.memory) {
            if memorySource == nil {
                let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
                source.setEventHandler { [weak self] in
                    MainActor.assumeIsolated { self?.memoryPressureChanged() }
                }
                source.activate()
                memorySource = source
            }
        } else {
            memorySource?.cancel()
            memorySource = nil
        }

        if isEnabled(.download) { startDownloadsWatch() } else { stopDownloadsWatch() }

        // First check right away rather than after a full tick.
        if isEnabled(.disk) { checkDisk() }
    }

    private func tick() {
        if isEnabled(.disk) { checkDisk() }
        if isEnabled(.temperature) { checkTemperature() }
        if isEnabled(.download) { scanDownloads() }
    }

    // MARK: disk

    private func checkDisk() {
        let home = URL(fileURLWithPath: NSHomeDirectory())
        DispatchQueue.global(qos: .utility).async {
            let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey]
            guard let values = try? home.resourceValues(forKeys: keys) else { return }
            let important = values.volumeAvailableCapacityForImportantUsage ?? 0
            let free = important > 0 ? important : Int64(values.volumeAvailableCapacity ?? 0)
            guard free > 0 else { return }
            DispatchQueue.main.async { self.handleDiskFree(free) }
        }
    }

    private func handleDiskFree(_ free: Int64) {
        guard isEnabled(.disk) else { return }
        if free >= Self.diskRearmBytes {
            defaults.removeObject(forKey: Self.lastRemindKey(.disk))
            return
        }
        guard free < Self.lowDiskBytes, canRemind(.disk, every: Self.diskRemindInterval) else { return }
        markReminded(.disk)
        deliver(.disk, identifier: "smartalert.disk",
                title: MONL("磁盘空间不足"),
                body: String(format: MONL("启动磁盘仅剩 %@ 可用空间，建议清理系统垃圾或大文件。"),
                             String.stringFromDiskSize(UInt64(free))))
    }

    // MARK: memory

    private func memoryPressureChanged() {
        guard isEnabled(.memory), let event = memorySource?.data,
              !event.isDisjoint(with: [.warning, .critical]),
              canRemind(.memory, every: Self.memoryRemindInterval) else { return }
        markReminded(.memory)
        let apps = topMemoryApps(limit: 3)
        let body = apps.isEmpty
            ? MONL("系统内存压力升高，电脑可能变慢。")
            : String(format: MONL("占用内存较多的应用：%@"), apps.joined(separator: KXLanguage.isChinese ? "、" : ", "))
        deliver(.memory, identifier: "smartalert.memory", title: MONL("内存压力较高"), body: body)
    }

    /// "Name (size)" of the regular apps with the largest memory footprint.
    private func topMemoryApps(limit: Int) -> [String] {
        var items: [(name: String, footprint: UInt64)] = []
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            guard let name = app.localizedName else { continue }
            var usage = rusage_info_v4()
            let ok = withUnsafeMutablePointer(to: &usage) { pointer -> Bool in
                pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(app.processIdentifier, RUSAGE_INFO_V4, $0) == 0
                }
            }
            if ok { items.append((name, usage.ri_phys_footprint)) }
        }
        let open = KXLanguage.isChinese ? "（" : " ("
        let close = KXLanguage.isChinese ? "）" : ")"
        return items.sorted { $0.footprint > $1.footprint }.prefix(limit).map {
            $0.name + open + String.stringFromDiskSize($0.footprint) + close
        }
    }

    private func purgeMemory() {
        DispatchQueue.global(qos: .userInitiated).async {
            let freed = STATPurgeRAM.purge()
            DispatchQueue.main.async {
                let body = freed > 0 ? String(format: MONL("已释放 %@ 内存"), String.stringFromDiskSize(freed))
                                     : MONL("暂时没有可释放的内存")
                self.deliver(nil, identifier: "smartalert.memory", title: MONL("内存释放完成"), body: body)
            }
        }
    }

    // MARK: temperature

    private func checkTemperature() {
        DispatchQueue.global(qos: .utility).async {
            let temperature = STATSensors.cpuTemperature()
            DispatchQueue.main.async { self.handleTemperature(temperature) }
        }
    }

    private func handleTemperature(_ temperature: Double?) {
        guard isEnabled(.temperature), let temperature, temperature >= Self.highTemperature else {
            hotSamples = 0
            return
        }
        hotSamples += 1
        guard hotSamples >= Self.highTemperatureSamples, canRemind(.temperature, every: Self.temperatureRemindInterval) else { return }
        hotSamples = 0
        markReminded(.temperature)
        deliver(.temperature, identifier: "smartalert.temperature",
                title: MONL("CPU 温度过高"),
                body: String(format: MONL("CPU 温度已持续 2 分钟不低于 %ld°C（当前 %ld°C），可在活动监视器中查看高负载的应用。"),
                             Int(Self.highTemperature), Int(temperature.rounded())))
    }

    // MARK: downloads

    private var downloadsURL: URL? {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
    }

    private func startDownloadsWatch() {
        guard downloadsSource == nil, let folder = downloadsURL else { return }
        knownDownloads = []
        downloadsBaselineReady = false
        let fd = open(folder.path, O_EVTONLY)
        if fd >= 0 {
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename], queue: .main)
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated { self?.scheduleDownloadsScan(after: 2) }
            }
            source.setCancelHandler { close(fd) }
            source.activate()
            downloadsSource = source
        }
        // The first scan only records what is already there.
        scanDownloads()
    }

    private func stopDownloadsWatch() {
        downloadsSource?.cancel()
        downloadsSource = nil
        knownDownloads = []
        downloadsBaselineReady = false
    }

    private func scheduleDownloadsScan(after delay: TimeInterval) {
        guard !downloadsScanPending else { return }
        downloadsScanPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            self.downloadsScanPending = false
            self.scanDownloads()
        }
    }

    private struct LargeFile: Sendable {
        let path: String
        let name: String
        let size: Int64
        let settled: Bool
    }

    private func scanDownloads() {
        guard let folder = downloadsURL else { return }
        DispatchQueue.global(qos: .utility).async {
            let found = Self.largeFiles(in: folder)
            DispatchQueue.main.async { self.handleDownloads(found) }
        }
    }

    /// Top-level regular files of at least `largeDownloadBytes`; nil when the folder can't be read.
    nonisolated private static func largeFiles(in folder: URL) -> [LargeFile]? {
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys,
                                                                      options: [.skipsHiddenFiles]) else { return nil }
        let now = Date()
        return urls.compactMap { url in
            guard !partialExtensions.contains(url.pathExtension.lowercased()),
                  let values = try? url.resourceValues(forKeys: Set(keys)),
                  values.isRegularFile == true,
                  let size = values.fileSize, Int64(size) >= largeDownloadBytes else { return nil }
            let modified = values.contentModificationDate ?? .distantPast
            return LargeFile(path: url.path, name: url.lastPathComponent, size: Int64(size),
                             settled: now.timeIntervalSince(modified) >= downloadSettleTime)
        }
    }

    private func handleDownloads(_ found: [LargeFile]?) {
        guard isEnabled(.download), let found else { return }
        if !downloadsBaselineReady {
            knownDownloads = Set(found.map(\.path))
            downloadsBaselineReady = true
            return
        }
        var unsettled = false
        for file in found where !knownDownloads.contains(file.path) {
            guard file.settled else { unsettled = true; continue }
            knownDownloads.insert(file.path)
            deliver(.download, identifier: "smartalert.download." + file.path,
                    title: MONL("下载了大文件"),
                    body: String(format: MONL("「%@」大小为 %@，占用较多磁盘空间。"), file.name,
                                 String.stringFromDiskSize(UInt64(file.size))),
                    userInfo: ["path": file.path])
        }
        // Forget removed files, so downloading one again alerts again.
        knownDownloads.formIntersection(found.map(\.path))
        if unsettled { scheduleDownloadsScan(after: Self.downloadSettleTime + 1) }
    }

    // MARK: reminders

    private static func enabledKey(_ kind: Kind) -> String { "smart_alert_enabled_" + kind.rawValue }
    private static func lastRemindKey(_ kind: Kind) -> String { "smart_alert_last_" + kind.rawValue }

    private func canRemind(_ kind: Kind, every interval: TimeInterval) -> Bool {
        let last = defaults.double(forKey: Self.lastRemindKey(kind))
        return last == 0 || Date().timeIntervalSince1970 - last >= interval
    }

    private func markReminded(_ kind: Kind) {
        defaults.set(Date().timeIntervalSince1970, forKey: Self.lastRemindKey(kind))
    }

    private func postStateChanged() {
        NotificationCenter.default.post(name: Self.stateChanged, object: nil)
    }

    // MARK: notifications

    func refreshAuthorization() {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            let auth: Authorization
            switch settings.authorizationStatus {
            case .authorized, .provisional: auth = .authorized
            case .denied: auth = .denied
            default: auth = .unknown
            }
            DispatchQueue.main.async {
                guard self.authorization != auth else { return }
                self.authorization = auth
                self.postStateChanged()
            }
        }
    }

    private func requestAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, error in
            if let error { NSLog("[KoiX Cleaner Helper] smart alert authorization: \(granted) \(error)") }
            DispatchQueue.main.async { self.refreshAuthorization() }
        }
    }

    /// System Settings › Notifications › KoiX Cleaner (the helper's localized display name).
    func openNotificationSettings() {
        let id = Bundle.main.bundleIdentifier ?? ""
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=" + id) {
            NSWorkspace.shared.open(url)
        }
    }

    private enum Action {
        static let clean = "clean"
        static let analyse = "analyse"
        static let purge = "purge"
        static let activityMonitor = "activityMonitor"
        static let reveal = "reveal"
        static let bigFile = "bigFile"
    }

    /// Categories carry the button titles, so they are registered again when the language changes.
    private static func categories(language: String) -> Set<UNNotificationCategory> {
        func category(_ kind: Kind?, _ actions: [(String, String, UNNotificationActionOptions)]) -> UNNotificationCategory {
            UNNotificationCategory(identifier: categoryID(kind, language: language),
                                   actions: actions.map { UNNotificationAction(identifier: $0.0, title: $0.1, options: $0.2) },
                                   intentIdentifiers: [], options: [])
        }
        return [
            category(.disk, [(Action.clean, MONL("立即清理"), .foreground), (Action.analyse, MONL("空间分析"), .foreground)]),
            category(.memory, [(Action.purge, MONL("释放内存"), [])]),
            category(.temperature, [(Action.activityMonitor, MONL("打开活动监视器"), .foreground)]),
            category(.download, [(Action.reveal, MONL("在访达中显示"), .foreground), (Action.bigFile, MONL("清理大文件"), .foreground)]),
            category(nil, []),
        ]
    }

    private static func categoryID(_ kind: Kind?, language: String) -> String {
        "smartalert." + (kind?.rawValue ?? "plain") + "." + language
    }

    /// `kind` nil: a plain notification without buttons that does nothing when clicked.
    private func deliver(_ kind: Kind?, identifier: String, title: String, body: String, userInfo: [String: String] = [:]) {
        let center = UNUserNotificationCenter.current()
        let language = KXLanguage.current
        if registeredCategoryLanguage != language {
            center.setNotificationCategories(Self.categories(language: language))
            registeredCategoryLanguage = language
        }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        var info = userInfo
        if let kind { info["kind"] = kind.rawValue }
        content.userInfo = info
        content.categoryIdentifier = Self.categoryID(kind, language: language)
        // Not touched again after this point.
        nonisolated(unsafe) let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        // Reading the categories back makes sure the ones just set are in place before adding.
        center.getNotificationCategories { _ in
            UNUserNotificationCenter.current().add(request) { error in
                if let error { NSLog("[KoiX Cleaner Helper] smart alert notification failed: \(error)") }
            }
        }
    }

    private func handleResponse(kind: Kind?, action: String, path: String?) {
        guard let kind else { return }
        switch (kind, action) {
        case (.disk, Action.analyse):
            HelperMainApp.openTool(Self.spaceAnalyseTool)
        case (.disk, _):
            HelperMainApp.showMainWindow()
        case (.memory, Action.purge):
            purgeMemory()
        case (.memory, _), (.temperature, _):
            openActivityMonitor()
        case (.download, Action.bigFile):
            HelperMainApp.openTool(Self.bigFileTool)
        case (.download, _):
            guard let path else { return }
            if FileManager.default.fileExists(atPath: path) {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
            } else if let folder = downloadsURL {
                NSWorkspace.shared.open(folder)
            }
        }
    }

    private func openActivityMonitor() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.ActivityMonitor") else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}

extension MONSmartAlert: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping @Sendable (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping @Sendable () -> Void) {
        let info = response.notification.request.content.userInfo
        let kind = (info["kind"] as? String).flatMap(Kind.init(rawValue:))
        let path = info["path"] as? String
        let action = response.actionIdentifier
        DispatchQueue.main.async {
            self.handleResponse(kind: kind, action: action, path: path)
            completionHandler()
        }
    }
}

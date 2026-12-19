// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import CryptoKit
import UserNotifications

/// Port of Owl2Manager (+Database, +Notification, +Guide, +LocaFile).
///
/// Both processes use this object:
/// - the status bar monitor runs the engine (`OWLWatcher.start()` → `startOwlProtect()`),
///   which watches devices, delivers notifications and writes the log;
/// - the main app's Owl window calls `loadData()` and edits switches / the allow list.
/// The two share `~/Library/Application Support/org.koix.cleaner/Owl/owl.db` and tell each
/// other about changes with the `OWLDistributed` notifications.
// Events are funnelled to the main thread (KXMain); all state lives there.
@MainActor
final class OWLManager: NSObject {
    static let shared = OWLManager()

    private static let mainAppName = "KoiX Cleaner.app"
    private static let databaseVersion = 3
    private static let checkScreenShotFrameWindowTimeInterval: TimeInterval = 0.5

    private(set) var wlDic: [String: OWLAppItem] = [:]
    private(set) var logArray: [[String: Any]] = []
    private(set) var isWatchVideo = false
    private(set) var isWatchAudio = false
    private(set) var isWatchScreen = false
    private(set) var isWatchAutomatic = false
    private(set) var isFetchDataFinish = false
    /// True in the process that runs the device watcher.
    private(set) var isEngine = false

    private var notificationCount = 0
    private var owlVideoItemDic: [NSNumber: NSMutableDictionary] = [:]
    private var owlAudioItemDic: [NSNumber: NSMutableDictionary] = [:]
    private var owlSystemAudioItemDic: [NSNumber: NSMutableDictionary] = [:]
    private var owlScreenItemArray: [NSMutableDictionary] = []
    private var owlScreenItemDic: [NSNumber: NSMutableDictionary] = [:]
    private var notificationDetailArray: [NSMutableDictionary] = []
    /// uuid → countdown completion (original notificationInsertLogList).
    private var notificationInsertLogList: [String: () -> Void] = [:]

    private var avMonitor: OWLAVMonitor?
    private var avMonitorIsRunning = false
    private var appEventTimeDict: [String: Date] = [:]
    private var screenShotEventArray: [NSMutableDictionary] = []
    private var screenShotTimer: Timer?
    private var dispatchedScreenCaptureEventArray: [OWLEvent] = []

    private var db: OWLDatabase?

    /// Whether the user saw the guide in an older version (cached, see +Guide).
    private(set) var currentUserDidShowGuideInOldVersionCached = false

    private override init() {
        super.init()
        initCurrentUserDidShowGuideInOldVersionCached()
        let center = DistributedNotificationCenter.default()
        center.addObserver(self, selector: #selector(remoteConfigChanged(_:)),
                           name: Notification.Name(OWLDistributed.configChanged), object: nil)
        center.addObserver(self, selector: #selector(remoteLogChanged(_:)),
                           name: Notification.Name(OWLDistributed.logChanged), object: nil)
    }

    // MARK: - Apps

    func getAllAppInfo() -> [OWLAppItem] {
        var result: [OWLAppItem] = []
        let fm = FileManager.default
        for domain in [FileManager.SearchPathDomainMask.systemDomainMask, .localDomainMask] {
            guard let appsPath = NSSearchPathForDirectoriesInDomains(.applicationDirectory, domain, true).first,
                  let names = try? fm.contentsOfDirectory(atPath: appsPath) else { continue }
            for name in names where (name as NSString).pathExtension == "app" && name != Self.mainAppName {
                result.append(OWLAppItem(appPath: (appsPath as NSString).appendingPathComponent(name)))
            }
        }
        return result
    }

    var isMonitorRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: KXConstants.monitorBundleID).isEmpty
    }

    var isKoiXCleanerRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: KXConstants.mainBundleID).isEmpty
    }

    // MARK: - Switches

    func setWatchVideo(_ state: Bool, toDb: Bool) {
        guard state != isWatchVideo else { return }
        isWatchVideo = state
        switchChanged(toDb: toDb)
    }

    func setWatchAudio(_ state: Bool, toDb: Bool) {
        guard state != isWatchAudio else { return }
        isWatchAudio = state
        switchChanged(toDb: toDb)
    }

    func setWatchScreen(_ state: Bool, toDb: Bool) {
        guard state != isWatchScreen else { return }
        isWatchScreen = state
        switchChanged(toDb: toDb)
    }

    func setWatchAutomatic(_ state: Bool, toDb: Bool) {
        guard state != isWatchAutomatic else { return }
        isWatchAutomatic = state
        switchChanged(toDb: toDb)
    }

    private func switchChanged(toDb: Bool) {
        if toDb {
            KXMain { [self] in
                updateAllWatch()
                broadcast(OWLDistributed.configChanged)
            }
        }
        NotificationCenter.default.post(name: .owlWatchStateChange, object: nil)
        someFeatureSwitchValueDidChange()
    }

    private var anyWatchOn: Bool { isWatchAudio || isWatchVideo || isWatchScreen || isWatchAutomatic }

    // MARK: - Allow list

    func addWhite(appItem: OWLAppItem) {
        // Only bundles can be allowed (a bare executable has no identifier).
        guard let identifier = appItem.identifier, !identifier.isEmpty else { return }
        let item: OWLAppItem
        if let old = wlDic[identifier] {
            old.merge(with: appItem)
            item = old
        } else {
            item = appItem
        }
        wlDic[identifier] = item
        addAppWhiteItemToDB(item.toDictionary())
        NotificationCenter.default.post(name: .owlWhiteListChange, object: nil)
        broadcast(OWLDistributed.configChanged)
    }

    func removeAppWhiteItem(identifier: String?) {
        guard let identifier else { return }
        let old = wlDic.removeValue(forKey: identifier)
        NotificationCenter.default.post(name: .owlWhiteListChange, object: nil)
        removeAppWhiteItemFromDB(old?.toDictionary() ?? [OWLKey.identifier: identifier])
        broadcast(OWLDistributed.configChanged)
    }

    // MARK: - Protection control

    /// Engine start (status bar monitor). Port of startOwlProtect.
    func startOwlProtect() {
        isEngine = true
        let notifications = OWLUserNotificationCenter.shared
        notifications.didDeliver = { [weak self] identifier, userInfo in self?.didDeliverNotification(identifier, userInfo) }
        notifications.didActivate = { [weak self] identifier, userInfo in self?.didActivateNotification(identifier, userInfo) }
        notifications.ensureDelegate()
        reloadAll()
        NSLog("Owl startOwlProtect: \(isWatchVideo) \(isWatchAudio) \(isWatchScreen) \(isWatchAutomatic)")
        if anyWatchOn {
            notifications.requestAuthorization()
            startAvMonitor()
        }
    }

    func stopOwlProtect() {
        closeDB()
        isWatchAudio = false
        isWatchVideo = false
        isWatchScreen = false
        isWatchAutomatic = false
        stopAvMonitor()
        isEngine = false
    }

    /// UI side: loads switches, allow list and log without starting the device watcher.
    func loadData() {
        reloadAll()
    }

    private func reloadAll() {
        wlDic = [:]
        logArray = []
        isFetchDataFinish = false
        closeDB()
        loadDB()
        loadWhiteList()
        isFetchDataFinish = true
    }

    private func loadWhiteList() {
        var dic: [String: OWLAppItem] = [:]
        for appDic in getWhiteList() {
            let item = OWLAppItem(dic: appDic)
            if let identifier = item.identifier { dic[identifier] = item }
        }
        wlDic = dic
    }

    private func someFeatureSwitchValueDidChange() {
        KXMain { [self] in
            guard isEngine else { return }
            if anyWatchOn {
                OWLUserNotificationCenter.shared.requestAuthorization()
                startAvMonitor()
            } else {
                stopAvMonitor()
            }
        }
    }

    private func startAvMonitor() {
        if avMonitor == nil {
            let monitor = OWLAVMonitor()
            monitor.eventCallback = { [weak self] event in
                KXMain { self?.processEvent(event) }
            }
            avMonitor = monitor
        }
        if !avMonitorIsRunning {
            avMonitorIsRunning = true
            avMonitor?.start()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [self] in
            guard let avMonitor, avMonitorIsRunning else { return }
            isWatchVideo ? avMonitor.watchAllVideoDevice() : avMonitor.unwatchAllVideoDevice()
            isWatchAudio ? avMonitor.watchAllAudioDevice() : avMonitor.unwatchAllAudioDevice()
            isWatchScreen ? avMonitor.watchAllScreen() : avMonitor.unwatchAllScreen()
            isWatchAutomatic ? avMonitor.watchAutomatic() : avMonitor.unwatchAutomatic()
        }
    }

    private func stopAvMonitor() {
        guard avMonitorIsRunning else { return }
        avMonitorIsRunning = false
        avMonitor?.stop()
    }

    // MARK: - Cross-process sync

    private func broadcast(_ name: String) {
        KXSharedDefaults.post(name, userInfo: ["pid": Int(getpid())])
    }

    private func isFromSelf(_ notification: Notification) -> Bool {
        OWLInt(notification.userInfo?["pid"]) == Int(getpid())
    }

    @objc private func remoteConfigChanged(_ notification: Notification) {
        KXMain { [self] in
            guard !isFromSelf(notification), let db, db.isOpen else { return }
            readProfile()
            loadWhiteList()
            NotificationCenter.default.post(name: .owlWhiteListChange, object: nil)
            NotificationCenter.default.post(name: .owlWatchStateChange, object: nil)
            someFeatureSwitchValueDidChange()
        }
    }

    @objc private func remoteLogChanged(_ notification: Notification) {
        KXMain { [self] in
            guard !isFromSelf(notification), let db, db.isOpen else { return }
            readLogs()
            NotificationCenter.default.post(name: .owlLogChange, object: nil)
        }
    }

    // MARK: - Events (port of processEvent:)

    private func processEvent(_ event: OWLEvent) {
        if event.deviceType == .camera || event.deviceType == .microphone {
            guard event.device?.manufacturer.contains("Apple") == true else { return }
        }
        let client = event.client
        let pid = client.pid?.intValue ?? 0
        switch event.deviceType {
        case .microphone:
            if pid > 0 {
                // Complete information: start.
                let dicItem = makeDictItem(event)
                owlAudioItemDic[dicItem[OWLKey.procID] as! NSNumber] = dicItem
                notificationDetailArray.append(dicItem)
                analyseDeviceInfoForNotification([dicItem])
            } else {
                processDictItem(&owlAudioItemDic, offEvent: event)
            }
        case .camera:
            if pid > 0 {
                let dicItem = makeDictItem(event)
                owlVideoItemDic[dicItem[OWLKey.procID] as! NSNumber] = dicItem
                notificationDetailArray.append(dicItem)
                analyseDeviceInfoForNotification([dicItem])
            } else {
                processDictItem(&owlVideoItemDic, offEvent: event)
            }
        case .systemAudio:
            if pid > 0 {
                let dicItem = makeDictItem(event)
                owlSystemAudioItemDic[dicItem[OWLKey.procID] as! NSNumber] = dicItem
                notificationDetailArray.append(dicItem)
                analyseDeviceInfoForNotification([dicItem])
            } else {
                processDictItem(&owlSystemAudioItemDic, offEvent: event)
            }
        case .screen:
            if pid > 0 {
                let dicItem = makeDictItem(event)
                if event.deviceExtra != 0 {
                    consumeScreenItem(dicItem, screenShot: true)
                } else {
                    owlScreenItemArray.append(dicItem)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [self] in
                        // No end event within one second: it is a recording.
                        if let index = owlScreenItemArray.firstIndex(where: { $0 === dicItem }) {
                            owlScreenItemArray.remove(at: index)
                            processScreenCaptureAndShotConflicts(event)
                            consumeScreenItem(dicItem, screenShot: false)
                        }
                    }
                }
            } else {
                var shot: NSMutableDictionary?
                for item in owlScreenItemArray where client.processBundleID != nil
                    && (item[OWLKey.bundleID] as? String) == client.processBundleID {
                    // Ended within one second: it was a screenshot.
                    shot = item
                    consumeScreenItem(item, screenShot: true)
                    break
                }
                if let shot {
                    owlScreenItemArray.removeAll { $0 === shot }
                } else {
                    processScreenCaptureAndShotConflicts(event)
                    processDictItem(&owlScreenItemDic, offEvent: event)
                }
            }
        case .automatic:
            let dicItem = makeDictItem(event)
            notificationDetailArray.append(dicItem)
            analyseDeviceInfoForNotification([dicItem])
        default:
            break
        }
        if notificationDetailArray.count > 200 { notificationDetailArray.removeFirst(notificationDetailArray.count - 200) }
    }

    private func makeDictItem(_ event: OWLEvent) -> NSMutableDictionary {
        let client = event.client
        let dic = NSMutableDictionary()
        dic[OWLKey.procID] = client.pid ?? NSNumber(value: 0)
        dic[OWLKey.procName] = client.name
        dic[OWLKey.procPath] = client.path
        dic[OWLKey.deviceType] = NSNumber(value: event.deviceType.rawValue)
        dic[OWLKey.deviceName] = event.device?.localizedName
        dic[OWLKey.bundleID] = client.processBundleID
        dic[OWLKey.procDelta] = NSNumber(value: event.state == .on ? 1 : -1)
        dic[OWLKey.targetProcID] = client.targetPid
        dic[OWLKey.targetProcName] = client.targetName ?? ""
        dic[OWLKey.targetProcPath] = client.targetPath ?? ""
        return dic
    }

    private func consumeScreenItem(_ dicItem: NSMutableDictionary, screenShot: Bool) {
        if screenShot {
            let bundleID = dicItem[OWLKey.bundleID] as? String ?? ""
            let last = appEventTimeDict[bundleID]
            appEventTimeDict[bundleID] = Date()
            if let last, -last.timeIntervalSinceNow < 5 { return } // drop burst screenshots
            dicItem[OWLKey.deviceExtra] = NSNumber(value: true)
            processScreenShotEvent(dicItem)
        } else {
            owlScreenItemDic[dicItem[OWLKey.procID] as! NSNumber] = dicItem
            notificationDetailArray.append(dicItem)
            analyseDeviceInfoForNotification([dicItem])
        }
    }

    private func processScreenCaptureAndShotConflicts(_ event: OWLEvent) {
        // Recording and screenshot notifications at once: prefer the recording one.
        dispatchedScreenCaptureEventArray.append(event)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [self] in
            dispatchedScreenCaptureEventArray.removeAll { $0 === event }
        }
    }

    /// Wait until the app's screenshot overlay is gone before notifying.
    private func processScreenShotEvent(_ dictItem: NSMutableDictionary) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [self] in
            let pid = pid_t(OWLInt(dictItem[OWLKey.procID]))
            if screenShotFrameWindow(pid: pid) == nil {
                dispatchScreenShotEvent(dictItem)
            } else {
                if screenShotTimer == nil {
                    screenShotTimer = Timer.scheduledTimer(withTimeInterval: Self.checkScreenShotFrameWindowTimeInterval, repeats: true) { [weak self] _ in
                        MainActor.assumeIsolated { self?.checkScreenShotFrameWindowDisappear() }
                    }
                }
                screenShotEventArray.append(dictItem)
            }
        }
    }

    private func checkScreenShotFrameWindowDisappear() {
        let frameCountKey = "__frame_count"
        var updated: [NSMutableDictionary] = []
        for item in screenShotEventArray {
            let pid = pid_t(OWLInt(item[OWLKey.procID]))
            let count = OWLInt(item[frameCountKey]) + 1
            item[frameCountKey] = NSNumber(value: count)
            if screenShotFrameWindow(pid: pid) != nil {
                if Double(count) <= 3600 / Self.checkScreenShotFrameWindowTimeInterval { updated.append(item) }
            } else {
                item.removeObject(forKey: frameCountKey)
                dispatchScreenShotEvent(item)
            }
        }
        if updated.isEmpty {
            screenShotTimer?.invalidate()
            screenShotTimer = nil
        }
        screenShotEventArray = updated
    }

    private func dispatchScreenShotEvent(_ item: NSMutableDictionary) {
        let bundleID = item[OWLKey.bundleID] as? String
        if dispatchedScreenCaptureEventArray.contains(where: { $0.client.processBundleID == bundleID }) { return }
        notificationDetailArray.append(item)
        analyseDeviceInfoForNotification([item])
    }

    /// Guesses the screenshot overlay: a full-screen, unnamed window of the process.
    private func screenShotFrameWindow(pid: pid_t) -> [String: Any]? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return nil }
        let mainSize = NSScreen.main?.frame.size ?? .zero
        for window in list {
            let level = OWLInt(window[kCGWindowLayer as String])
            if level == Int(CGWindowLevelForKey(.statusWindow)) || level == Int(CGWindowLevelForKey(.dockWindow)) { continue }
            guard OWLInt(window[kCGWindowOwnerPID as String]) == Int(pid),
                  let boundsDict = window[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) else { continue }
            let name = window[kCGWindowName as String] as? String ?? ""
            if bounds.size == mainSize && name.isEmpty { return window }
        }
        return nil
    }

    private func processDictItem(_ dict: inout [NSNumber: NSMutableDictionary], offEvent event: OWLEvent) {
        var result: [NSMutableDictionary] = []
        if let bundleID = event.client.processBundleID {
            // No pid but a bundle id: the user blocked it, pair by bundle id.
            for item in dict.values where (item[OWLKey.bundleID] as? String) == bundleID {
                item[OWLKey.procDelta] = NSNumber(value: -1)
                result.append(item)
            }
        } else {
            for item in dict.values {
                item[OWLKey.procDelta] = NSNumber(value: -1)
                result.append(item)
            }
        }
        analyseDeviceInfoForNotification(result)
    }

    func killApp(dictItem: [String: Any]) {
        if OWLInt(dictItem[OWLKey.deviceType]) == OWLDeviceType.screen.rawValue {
            avMonitor?.killScreenCaptureApp(bundleID: dictItem[OWLKey.bundleID] as? String)
        }
    }

    /// May be nil; reads the offline log asynchronously.
    func getFrontMostAppBundleId(completion: @escaping @MainActor @Sendable (String?) -> Void) {
        if let avMonitor { avMonitor.updateFrontMostWindow(completion: completion) } else { completion(nil) }
    }

    // MARK: - Notifications (port of Owl2Manager+Notification)

    private func analyseDeviceInfoForNotification(_ itemArray: [NSMutableDictionary]) {
        guard anyWatchOn else { return }
        for originDic in filterDuplicateAudio(itemArray) {
            let processItem = OWLLogProcessItem(processDic: originDic as? [String: Any] ?? [:])
            guard isValidData(processItem) else {
                NSLog("Owl invalid item: \(processItem.name ?? "-") pid \(processItem.pid ?? 0)")
                continue
            }
            if isWhitelisted(processItem) { continue }
            if !isSwitchStateMatch(processItem) { continue }
            if !startOrStopMatch(processItem) { continue }
            createAndDeliverNotification(processItem)
        }
    }

    /// One-shot audio sometimes comes three or more times: drop the audio entries then.
    private func filterDuplicateAudio(_ itemArray: [NSMutableDictionary]) -> [NSMutableDictionary] {
        let audioCount = itemArray.filter { OWLInt($0[OWLKey.deviceType]) == OWLLogHardware.audio.rawValue }.count
        guard audioCount >= 3 else { return itemArray }
        return itemArray.filter { OWLInt($0[OWLKey.deviceType]) != OWLLogHardware.audio.rawValue }
    }

    private func isValidData(_ item: OWLLogProcessItem) -> Bool {
        guard let name = item.name, !name.isEmpty, name != "corespeechd", name != "replayd",
              (item.pid?.intValue ?? 0) >= 0 else { return false }
        switch item.convenientHardware {
        case .video, .audio, .systemAudio, .screen, .automation: return true
        default: return false
        }
    }

    private func isWhitelisted(_ item: OWLLogProcessItem) -> Bool {
        item.convenientMainAppItem?.syncUpdateWL(wlDic)
        return item.convenientHitWhiteList
    }

    private func isSwitchStateMatch(_ item: OWLLogProcessItem) -> Bool {
        switch item.convenientHardware {
        case .video: return isWatchVideo
        case .audio, .systemAudio: return isWatchAudio
        case .screen: return isWatchScreen
        case .automation: return isWatchAutomatic
        default: return false
        }
    }

    private func startOrStopMatch(_ item: OWLLogProcessItem) -> Bool {
        switch item.convenientHardware {
        case .video: return startOrStopMatch(&owlVideoItemDic, item)
        case .audio: return startOrStopMatch(&owlAudioItemDic, item)
        case .systemAudio: return startOrStopMatch(&owlSystemAudioItemDic, item)
        case .screen: return startOrStopMatch(&owlScreenItemDic, item)
        case .automation: return true
        default: return false
        }
    }

    private func startOrStopMatch(_ itemDic: inout [NSNumber: NSMutableDictionary], _ item: OWLLogProcessItem) -> Bool {
        guard let pid = item.pid else { return (item.delta?.intValue ?? 0) > 0 }
        let count = item.delta?.intValue ?? 0
        if count > 0 { return true }
        if count < 0 {
            // An end without a start is noise.
            guard itemDic[pid] != nil else { return false }
            itemDic[pid] = nil
            return true
        }
        return false
    }

    private func createAndDeliverNotification(_ item: OWLLogProcessItem) {
        var appName = item.convenientName ?? ""
        var actionText = ""
        var deviceName = item.deviceName
        var isUnknownAppName = false
        if appName.isEmpty, let pid = item.pid { appName = "\(pid)" }
        if appName.isEmpty {
            appName = OWLL("未知应用")
            isUnknownAppName = true
        }
        let hardware = item.convenientHardware
        let isScreenshot = item.deviceExtra?.boolValue ?? false
        switch item.convenientThirdAppAction {
        case .start:
            switch hardware {
            case .systemAudio: actionText = OWLL("开始录制")
            case .screen: actionText = isScreenshot ? OWLL("已截取") : OWLL("开始录制")
            case .automation: actionText = OWLL("正在自动操作电脑")
            default: actionText = OWLL("开始使用")
            }
        case .stop:
            switch hardware {
            case .systemAudio, .screen: actionText = OWLL("结束录制")
            default: actionText = OWLL("结束使用")
            }
        default:
            break
        }
        switch hardware {
        case .video: deviceName = deviceName ?? OWLL("摄像头")
        case .audio: deviceName = deviceName ?? OWLL("麦克风")
        case .systemAudio: deviceName = OWLL("扬声器音频")
        case .screen: deviceName = OWLL("屏幕内容")
        default: break
        }
        if let name = deviceName, name.count > 25 { deviceName = String(name.prefix(25)) + "..." }

        var title = OWLL("隐私保护提示")
        let body: String
        if hardware != .automation {
            let device = deviceName ?? ""
            body = isUnknownAppName ? "\(appName) \(actionText)\(device)\n\(OWLL("若需阻止请手动检查并关闭"))"
                                    : "\(appName) \(actionText)\(device)"
        } else {
            title = "\(appName) \(actionText)"
            body = OWLL("可能修改设置或访问隐私数据")
        }
        let identifier = "\(Bundle.main.bundleIdentifier ?? "").TimeUpNotification type:\(item.hardwareRaw) count:\(notificationCount) time:\(Date())"
        notificationCount += 1

        // Siri cannot be killed, so no block button for it.
        let noActions = item.name == "Siri"
        var actions: [OWLNotificationAction] = []
        if item.convenientThirdAppAction == .start && !noActions && !isUnknownAppName {
            actions.append(OWLNotificationAction(identifier: OWLNotificationKey.actionButton, title: OWLL("本次允许"), options: .foreground))
            actions.append(OWLNotificationAction(identifier: OWLNotificationKey.otherButton, title: OWLL("永久允许"), options: .foreground))
            if !(hardware == .screen && isScreenshot) {
                actions.append(OWLNotificationAction(identifier: OWLNotificationKey.preventButton, title: OWLL("阻止"), options: .foreground))
            }
        } else if item.convenientThirdAppAction == .stop || noActions || isUnknownAppName {
            actions.append(OWLNotificationAction(identifier: OWLNotificationKey.actionButton, title: OWLL("关闭"), options: .foreground))
        }

        let key: String
        switch hardware {
        case .video: key = OWLNotificationKey.video
        case .audio: key = OWLNotificationKey.audio
        case .systemAudio: key = OWLNotificationKey.systemAudio
        case .screen: key = OWLNotificationKey.screen
        case .automation: key = OWLNotificationKey.automatic
        default: return
        }
        let notificationItem = OWLNotificationItem(logProcessItem: item, key: key)
        OWLUserNotificationCenter.shared.deliver(identifier: identifier, title: title, body: body,
                                                 userInfo: notificationItem.userInfo, key: key, actions: actions)
        // Safety net when notifications are off: drop requests not delivered within 60 s.
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) {
            OWLUserNotificationCenter.shared.removePending(identifier: identifier)
        }
    }

    private func didDeliverNotification(_ identifier: String, _ userInfo: [AnyHashable: Any]) {
        KXMain { [self] in
            let item = OWLNotificationItem(dic: userInfo)
            guard let key = item.notificationKey, OWLNotificationKey.all.contains(key) else { return }
            let process = item.processItem
            if process.convenientThirdAppAction == .start {
                notificationInsertLogList[item.uuid] = { [weak self] in
                    self?.updateLogItem(uuid: item.uuid, appName: process.convenientName, appPath: process.convenientAppPath,
                                        appAction: process.convenientThirdAppActionForLog, userAction: .defaultAllow,
                                        hardware: process.hardwareRaw)
                }
                countdownDidDismiss(identifier: identifier, uuid: item.uuid, duration: 20)
            } else if process.convenientThirdAppAction == .stop {
                notificationInsertLogList[item.uuid] = {}
                countdownDidDismiss(identifier: identifier, uuid: item.uuid, duration: 5)
            }
            addLogItem(uuid: item.uuid, appName: process.convenientName, appPath: process.convenientAppPath,
                       appAction: process.convenientThirdAppActionForLog, userAction: .none, hardware: process.hardwareRaw)
        }
    }

    private func didActivateNotification(_ identifier: String, _ userInfo: [AnyHashable: Any]) {
        KXMain { [self] in
            let item = OWLNotificationItem(dic: userInfo)
            guard let key = item.notificationKey, OWLNotificationKey.all.contains(key) else { return }
            item.parseUserAction(actionId: nil)
            let userAction = item.userAction
            let process = item.processItem
            if process.convenientThirdAppAction == .start {
                if userAction == .alwaysAllowed {
                    addWhiteList(processItem: process)
                } else if userAction == .prevent {
                    kill(processItem: process) { [weak self] prevent in
                        self?.updateLogItem(uuid: item.uuid, appName: process.convenientName, appPath: process.convenientAppPath,
                                            appAction: process.convenientThirdAppActionForLog,
                                            userAction: prevent ? userAction : .allow, hardware: process.hardwareRaw)
                        self?.killApp(dictItem: process.originalDic)
                    }
                }
                switch userAction {
                case .allow, .close, .defaultAllow, .alwaysAllowed:
                    updateLogItem(uuid: item.uuid, appName: process.convenientName, appPath: process.convenientAppPath,
                                  appAction: process.convenientThirdAppActionForLog, userAction: userAction,
                                  hardware: process.hardwareRaw)
                case .content:
                    updateLogItem(uuid: item.uuid, appName: process.convenientName, appPath: process.convenientAppPath,
                                  appAction: process.convenientThirdAppActionForLog, userAction: .defaultAllow,
                                  hardware: process.hardwareRaw)
                default:
                    break
                }
            }
            if userAction != .none { notificationInsertLogList[item.uuid] = nil }
            OWLUserNotificationCenter.shared.removeDelivered(identifier: identifier)
        }
    }

    private func countdownDidDismiss(identifier: String, uuid: String, duration: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [self] in
            OWLUserNotificationCenter.shared.removeDelivered(identifier: identifier)
            notificationInsertLogList[uuid]?()
        }
    }

    private func addWhiteList(processItem: OWLLogProcessItem) {
        guard let app = processItem.convenientMainAppItem, let hardware = processItem.convenientHardware else { return }
        app.setWatchValue(true, forHardware: hardware)
        addWhite(appItem: app)
    }

    private func kill(processItem item: OWLLogProcessItem, completion: @escaping (Bool) -> Void) {
        let messages: [OWLLogHardware: String] = [
            .video: "App会被强制退出，以防继续使用摄像头",
            .audio: "App会被强制退出，以防继续使用麦克风",
            .systemAudio: "App会被强制退出，以防继续使用扬声器",
            .screen: "App会被强制退出，以防继续使用屏幕内容",
            .automation: "App会被强制退出，以防继续自动操作电脑",
        ]
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = item.convenientHardware.flatMap { messages[$0] }.map(OWLL) ?? ""
        alert.informativeText = OWLL("确定要阻止吗？")
        alert.addButton(withTitle: OWLL("确定"))
        alert.addButton(withTitle: OWLL("取消"))
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            completion(true)
            if let pid = item.pid?.int32Value, pid > 0 { Darwin.kill(pid, SIGKILL) }
        } else {
            completion(false)
        }
    }

    // MARK: - Guide (port of Owl2Manager+Guide)

    private static let guideClosedKeyOld1 = "kOwl2ManagerOneClickGuideViewClosedKey"
    private static let guideClosedKeyOld2 = "kOwl2ManagerOneClickGuideViewClosedKey_5.1.15"
    private static let guideClickedKeyOld1 = "kOwl2ManagerOneClickGuideViewClickedKey"
    private static let guideClickedKeyOld2 = "kOwl2ManagerOneClickGuideViewClickedKey_5.1.15"
    private static let guideClosedKey = "kOwl2ManagerOneClickGuideViewClosedKey_5.1.16"
    private static let guideClickedKey = "kOwl2ManagerOneClickGuideViewClickedKey_5.1.16"

    private func initCurrentUserDidShowGuideInOldVersionCached() {
        let keys = [Self.guideClosedKeyOld1, Self.guideClosedKeyOld2, Self.guideClickedKeyOld1, Self.guideClickedKeyOld2]
        currentUserDidShowGuideInOldVersionCached = keys.contains {
            KXSharedDefaults.bool($0) || UserDefaults.standard.bool(forKey: $0)
        }
    }

    var oneClickGuideViewClosed: Bool {
        get { KXSharedDefaults.bool(Self.guideClosedKey) }
        set { KXSharedDefaults.set(newValue, Self.guideClosedKey) }
    }

    var oneClickGuideViewClicked: Bool {
        get { KXSharedDefaults.bool(Self.guideClickedKey) }
        set { KXSharedDefaults.set(newValue, Self.guideClickedKey) }
    }

    func guideViewShowType() -> OWLShowGuideViewType {
        if oneClickGuideViewClosed || oneClickGuideViewClicked { return .none }
        if isWatchAudio && isWatchVideo && isWatchScreen && isWatchAutomatic { return .none }
        return currentUserDidShowGuideInOldVersionCached ? .special : .normal
    }

    // MARK: - Local files (port of Owl2Manager+LocaFile)

    private static var supportPath: String {
        (NSHomeDirectory() as NSString).appendingPathComponent("Library/Application Support/org.koix.cleaner/Owl")
    }

    private func iconLocalPath(appPath: String?) -> String? {
        guard let appPath else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: appPath)
        let target = NSSize(width: 32, height: 32)
        let scale = min(target.width / max(icon.size.width, 1), target.height / max(icon.size.height, 1))
        let scaled = NSSize(width: icon.size.width * scale, height: icon.size.height * scale)
        let thumbnail = NSImage(size: target, flipped: false) { _ in
            NSGraphicsContext.current?.imageInterpolation = .high
            icon.draw(in: NSRect(x: (target.width - scaled.width) / 2, y: (target.height - scaled.height) / 2,
                                 width: scaled.width, height: scaled.height))
            return true
        }
        let folder = (Self.supportPath as NSString).appendingPathComponent("Image")
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let hash = Insecure.MD5.hash(data: Data(appPath.utf8)).map { String(format: "%02x", $0) }.joined()
        let filePath = (folder as NSString).appendingPathComponent(hash)
        guard let data = thumbnail.tiffRepresentation else { return nil }
        return (try? data.write(to: URL(fileURLWithPath: filePath), options: .atomic)) != nil ? filePath : nil
    }

    // MARK: - Database (port of Owl2Manager+Database)

    private func loadDB() {
        let fm = FileManager.default
        let support = Self.supportPath
        let dbPath = (support as NSString).appendingPathComponent("owl.db")
        if !fm.fileExists(atPath: support) {
            try? fm.createDirectory(atPath: support, withIntermediateDirectories: true)
        }
        let isNew = !fm.fileExists(atPath: dbPath)
        let database = OWLDatabase(path: dbPath)
        guard database.open() else {
            NSLog("Owl: open db failed \(database.lastErrorMessage) path: \(dbPath)")
            return
        }
        db = database
        if isNew {
            createVersionTable()
            createLogTableNew()
            createProfileTable()
            createWhiteAppTable()
            insertCurrentVersion(changeLog: "First time creation")
        } else {
            updateTable()
            readLogs()
            readProfile()
        }
    }

    private func closeDB() {
        db?.close()
        db = nil
    }

    private func readLogs() {
        guard let db else { return }
        let sql = "select * from \(OWLKey.procLogTableNew) ORDER BY \(OWLKey.time) DESC, \(OWLKey.appAction) DESC LIMIT 10000"
        guard let rows = db.query(sql) else {
            NSLog("Owl db error \(db.lastErrorCode): \(db.lastErrorMessage)")
            createLogTableNew()
            return
        }
        var logs: [[String: Any]] = []
        for row in rows {
            guard let uuid = row[OWLKey.uuid] as? String, let time = row[OWLKey.time] as? String,
                  let appName = row[OWLKey.appName] as? String, let iconPath = row[OWLKey.appIconPath] as? String else { continue }
            var dic: [String: Any] = [OWLKey.uuid: uuid, OWLKey.time: time, OWLKey.appName: appName, OWLKey.appIconPath: iconPath]
            if let value = row[OWLKey.appAction] { dic[OWLKey.appAction] = value }
            if let value = row[OWLKey.userAction] { dic[OWLKey.userAction] = value }
            if let value = row[OWLKey.hardware] { dic[OWLKey.hardware] = value }
            logs.append(dic)
        }
        logArray = logs
    }

    private func readProfile() {
        guard let db else { return }
        guard let rows = db.query("select * from \(OWLKey.procProfileTable)") else {
            NSLog("Owl db error \(db.lastErrorCode): \(db.lastErrorMessage)")
            createProfileTable()
            return
        }
        if let first = rows.first {
            isWatchVideo = OWLBool(first[OWLKey.watchCamera])
            isWatchAudio = OWLBool(first[OWLKey.watchAudio])
            isWatchScreen = OWLBool(first[OWLKey.watchScreen])
            isWatchAutomatic = OWLBool(first[OWLKey.watchAutomatic])
        }
        if rows.count > 1 {
            db.execute("delete from \(OWLKey.procProfileTable)")
            updateAllWatch()
        }
    }

    private func createVersionTable() {
        let sql = "CREATE TABLE IF NOT EXISTS \(OWLKey.versionTable) (id INTEGER PRIMARY KEY AUTOINCREMENT, version INTEGER NOT NULL, change_log TEXT, updated_at DATETIME DEFAULT CURRENT_TIMESTAMP);"
        if db?.execute(sql) != true { NSLog("Owl: create version table failed: \(db?.lastErrorMessage ?? "")") }
    }

    private func createProfileTable() {
        let sql = "CREATE TABLE IF NOT EXISTS \(OWLKey.procProfileTable) (id integer PRIMARY KEY AUTOINCREMENT, \(OWLKey.watchCamera) integer DEFAULT 0, \(OWLKey.watchAudio) integer DEFAULT 0, \(OWLKey.watchScreen) integer DEFAULT 0, \(OWLKey.watchAutomatic) integer DEFAULT 0);"
        if db?.execute(sql) != true { NSLog("Owl: create proc_profile failed: \(db?.lastErrorMessage ?? "")") }
    }

    private func createLogTableNew() {
        let sql = "CREATE TABLE IF NOT EXISTS \(OWLKey.procLogTableNew) (id integer PRIMARY KEY AUTOINCREMENT, \(OWLKey.uuid) text NOT NULL, \(OWLKey.time) text NOT NULL, \(OWLKey.appName) text NOT NULL,  \(OWLKey.appIconPath) text, \(OWLKey.appAction) integer NOT NULL, \(OWLKey.userAction) integer NOT NULL, \(OWLKey.hardware) integer NOT NULL);"
        if db?.execute(sql) != true { NSLog("Owl: create proc_log failed: \(db?.lastErrorMessage ?? "")") }
    }

    private func createWhiteAppTable() {
        let sql = "CREATE TABLE IF NOT EXISTS \(OWLKey.appWhiteTable) (\(OWLKey.appName) text NOT NULL, \(OWLKey.executableName) text NOT NULL, \(OWLKey.bubblePath) text NOT NULL, \(OWLKey.identifier) text PRIMARY KEY NOT NULL, \(OWLKey.appIcon) text NOT NULL, \(OWLKey.appleApp) integer NOT NULL, \(OWLKey.watchCamera) integer NOT NULL, \(OWLKey.watchAudio) integer NOT NULL, \(OWLKey.watchSpeaker) integer NOT NULL, \(OWLKey.watchScreen) integer NOT NULL, \(OWLKey.watchAutomatic) integer NOT NULL);"
        guard db?.execute(sql) == true else {
            NSLog("Owl: create app_white failed: \(db?.lastErrorMessage ?? "")")
            return
        }
        // Siri, Photo Booth and FaceTime are allowed by default.
        guard let appsPath = NSSearchPathForDirectoriesInDomains(.applicationDirectory, .systemDomainMask, true).first,
              let names = try? FileManager.default.contentsOfDirectory(atPath: appsPath) else { return }
        for name in names where ["Siri.app", "Photo Booth.app", "FaceTime.app"].contains(name) {
            let item = OWLAppItem(appPath: (appsPath as NSString).appendingPathComponent(name))
            item.enableAllWatchSwitch()
            addAppWhiteItemToDB(item.toDictionary())
        }
    }

    private func insertCurrentVersion(changeLog: String) {
        let ok = db?.execute("INSERT INTO \(OWLKey.versionTable) (version, change_log) VALUES (?, ?);", Self.databaseVersion, changeLog) ?? false
        if !ok { NSLog("Owl: insertCurrentVersion failed: \(db?.lastErrorMessage ?? "")") }
    }

    private func fetchLatestVersion() -> Int {
        guard let row = db?.query("SELECT version FROM \(OWLKey.versionTable) ORDER BY id DESC LIMIT 1")?.first else { return -1 }
        return OWLInt(row["version"])
    }

    private func updateTable() {
        while true {
            let result: Bool
            switch fetchLatestVersion() {
            case -1:
                result = updateToVersion1()
            case 1:
                result = upgradeTable(OWLKey.procProfileTable, create: createProfileTable, column: OWLKey.watchScreen, type: "integer DEFAULT 0", value: 0)
                    && upgradeTable(OWLKey.appWhiteTable, create: createWhiteAppTable, column: OWLKey.watchScreen, type: "integer NOT NULL", value: 0)
                if result { insertCurrentVersion(changeLog: "1.开关新增'屏幕'字段 ；2.白名单新增'截屏&录屏'字段") }
            case 2:
                result = upgradeTable(OWLKey.procProfileTable, create: createProfileTable, column: OWLKey.watchAutomatic, type: "integer DEFAULT 0", value: 0)
                    && upgradeTable(OWLKey.appWhiteTable, create: createWhiteAppTable, column: OWLKey.watchAutomatic, type: "integer NOT NULL", value: 0)
                if result { insertCurrentVersion(changeLog: "1.开关新增'自动操作'字段 ；2.白名单新增'自动操作'字段") }
            default:
                result = false
            }
            if !result { return }
        }
    }

    private func updateToVersion1() -> Bool {
        createVersionTable()
        let changeLog = "白名单(app_white)新增'扬声器'字段"
        let table = OWLKey.appWhiteTable
        let backup = table + "_backup"
        if !isTableExists(table) {
            insertCurrentVersion(changeLog: changeLog)
            createWhiteAppTable()
            return true
        }
        if isTableExists(backup) {
            deleteTable(table)
            backupTable(backup, to: table)
        } else if !backupTable(table, to: backup) {
            return false
        }
        let success = addColumn(table, column: OWLKey.watchSpeaker, type: "integer NOT NULL", value: 0)
        addColumn(table, column: OWLKey.watchAudio, type: "integer NOT NULL", value: 1)
        addColumn(table, column: OWLKey.watchCamera, type: "integer NOT NULL", value: 1)
        if success {
            insertCurrentVersion(changeLog: changeLog)
            deleteTable(backup)
        } else {
            deleteTable(table)
            restoreTable(table, fromBackup: backup)
        }
        return success
    }

    private func upgradeTable(_ table: String, create: () -> Void, column: String, type: String, value: Int) -> Bool {
        if !isTableExists(table) {
            create()
            return true
        }
        if doesTable(table, containField: column) { return true }
        let backup = table + "_backup"
        if isTableExists(backup) {
            deleteTable(table)
            backupTable(backup, to: table)
        } else if !backupTable(table, to: backup) {
            return false
        }
        let success = addColumn(table, column: column, type: type, value: value)
        if success {
            deleteTable(backup)
        } else {
            deleteTable(table)
            restoreTable(table, fromBackup: backup)
        }
        return success
    }

    @discardableResult
    private func addColumn(_ table: String, column: String, type: String, value: Int) -> Bool {
        guard !doesTable(table, containField: column) else { return false }
        return db?.execute("ALTER TABLE \(table) ADD COLUMN \(column) \(type) DEFAULT \(value);") ?? false
    }

    private func doesTable(_ table: String, containField field: String) -> Bool {
        db?.query("PRAGMA table_info(\(table));")?.contains { ($0["name"] as? String) == field } ?? false
    }

    @discardableResult
    private func backupTable(_ table: String, to backup: String) -> Bool {
        db?.execute("CREATE TABLE \(backup) AS SELECT * FROM \(table);") ?? false
    }

    @discardableResult
    private func restoreTable(_ table: String, fromBackup backup: String) -> Bool {
        db?.execute("ALTER TABLE \(backup) RENAME TO \(table);") ?? false
    }

    private func isTableExists(_ table: String) -> Bool {
        guard let row = db?.query("SELECT EXISTS (SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?);", table)?.first else { return false }
        return OWLInt(row.values.first) != 0
    }

    @discardableResult
    private func deleteTable(_ table: String) -> Bool {
        db?.execute("DROP TABLE IF EXISTS \(table);") ?? false
    }

    private static let logDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy.MM.dd  HH:mm:ss"
        return formatter
    }()

    private func addLogItem(uuid: String, appName: String?, appPath: String?, appAction: OWLLogThirdAppAction,
                            userAction: OWLLogUserAction, hardware: Int) {
        let time = Self.logDateFormatter.string(from: Date())
        let iconPath = iconLocalPath(appPath: appPath)
        if let appName, let iconPath {
            var dic: [String: Any] = [OWLKey.uuid: uuid, OWLKey.time: time, OWLKey.appName: appName, OWLKey.appIconPath: iconPath]
            if appAction != .none { dic[OWLKey.appAction] = appAction.rawValue }
            if userAction != .none { dic[OWLKey.userAction] = userAction.rawValue }
            if hardware != 0 { dic[OWLKey.hardware] = hardware }
            logArray.insert(dic, at: 0)
        }
        let sql = "INSERT INTO \(OWLKey.procLogTableNew) (\(OWLKey.uuid),\(OWLKey.time),\(OWLKey.appName),\(OWLKey.appIconPath),\(OWLKey.appAction),\(OWLKey.userAction),\(OWLKey.hardware)) VALUES  (?,?,?,?,?,?,?);"
        if db?.execute(sql, uuid, time, appName, iconPath, appAction.rawValue, userAction.rawValue, hardware) != true {
            NSLog("Owl addLogItem failed: \(db?.lastErrorMessage ?? "")")
        }
        logChanged()
    }

    private func updateLogItem(uuid: String, appName: String?, appPath: String?, appAction: OWLLogThirdAppAction,
                               userAction: OWLLogUserAction, hardware: Int) {
        let iconPath = iconLocalPath(appPath: appPath)
        guard let index = logArray.firstIndex(where: { ($0[OWLKey.uuid] as? String) == uuid }) else { return }
        var dic = logArray[index]
        dic[OWLKey.uuid] = uuid
        if let appName { dic[OWLKey.appName] = appName }
        if let iconPath { dic[OWLKey.appIconPath] = iconPath }
        if appAction != .none { dic[OWLKey.appAction] = appAction.rawValue }
        if userAction != .none { dic[OWLKey.userAction] = userAction.rawValue }
        if hardware != 0 { dic[OWLKey.hardware] = hardware }
        logArray[index] = dic
        let sql = "UPDATE \(OWLKey.procLogTableNew) SET \(OWLKey.appName) = ?, \(OWLKey.appIconPath) = ?, \(OWLKey.appAction) = ?, \(OWLKey.userAction) = ?, \(OWLKey.hardware) = ? WHERE \(OWLKey.uuid) = ? AND \(OWLKey.userAction) = ?;"
        if db?.execute(sql, appName, iconPath, appAction.rawValue, userAction.rawValue, hardware, uuid, OWLLogUserAction.none.rawValue) != true {
            NSLog("Owl updateLogItem failed: \(db?.lastErrorMessage ?? "")")
        }
        logChanged()
    }

    private func logChanged() {
        broadcast(OWLDistributed.logChanged)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            NotificationCenter.default.post(name: .owlLogChange, object: nil)
        }
    }

    private func updateAllWatch() {
        let sql = "REPLACE INTO \(OWLKey.procProfileTable) (id,\(OWLKey.watchCamera),\(OWLKey.watchAudio),\(OWLKey.watchScreen),\(OWLKey.watchAutomatic)) VALUES  (?,?,?,?,?);"
        db?.execute(sql, 1, isWatchVideo, isWatchAudio, isWatchScreen, isWatchAutomatic)
    }

    private func addAppWhiteItemToDB(_ dic: [String: Any]) {
        let k = OWLKey.self
        let sql = "REPLACE INTO \(k.appWhiteTable) (\(k.appName),\(k.executableName),\(k.bubblePath),\(k.identifier),\(k.appIcon),\(k.appleApp),\(k.watchCamera),\(k.watchAudio),\(k.watchSpeaker),\(k.watchScreen),\(k.watchAutomatic)) VALUES  (?,?,?,?,?,?,?,?,?,?,?);"
        let ok = db?.execute(sql, dic[k.appName] as? String ?? "", dic[k.executableName] as? String ?? "",
                             dic[k.bubblePath] as? String ?? "", dic[k.identifier] as? String ?? "",
                             dic[k.appIcon] as? String ?? "", OWLBool(dic[k.appleApp]), OWLBool(dic[k.watchCamera]),
                             OWLBool(dic[k.watchAudio]), OWLBool(dic[k.watchSpeaker]), OWLBool(dic[k.watchScreen]),
                             OWLBool(dic[k.watchAutomatic])) ?? false
        if !ok { NSLog("Owl addAppWhiteItemToDB failed: \(db?.lastErrorMessage ?? "")") }
    }

    private func removeAppWhiteItemFromDB(_ dic: [String: Any]) {
        db?.execute("DELETE FROM \(OWLKey.appWhiteTable) WHERE \(OWLKey.identifier) = ?", dic[OWLKey.identifier] as? String)
    }

    private func getWhiteList() -> [[String: Any]] {
        guard let rows = db?.query("SELECT * FROM \(OWLKey.appWhiteTable) ORDER BY \(OWLKey.appName) ASC") else { return [] }
        return rows.map { row in
            var dic: [String: Any] = [:]
            for key in [OWLKey.appName, OWLKey.executableName, OWLKey.bubblePath, OWLKey.identifier, OWLKey.appIcon] {
                if let value = row[key] as? String { dic[key] = value }
            }
            if let value = row[OWLKey.appleApp] { dic[OWLKey.appleApp] = value }
            for key in [OWLKey.watchCamera, OWLKey.watchAudio, OWLKey.watchSpeaker, OWLKey.watchScreen, OWLKey.watchAutomatic] {
                dic[key] = OWLInt(row[key])
            }
            return dic
        }
    }
}

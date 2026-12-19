// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
@preconcurrency import AVFoundation
import CoreAudio
import CoreMediaIO
import OSLog

/// Port of Client (Objective-See).
final class OWLClient {
    var pid: NSNumber?
    var path: String?
    var name: String?
    var processBundleID: String?
    // Controlled process (automation)
    var targetPid: NSNumber?
    var targetPath: String?
    var targetName: String?
}

/// Port of Event (Objective-See).
final class OWLEvent {
    let client: OWLClient
    let device: AVCaptureDevice?
    let deviceType: OWLDeviceType
    var deviceExtra = 0
    var state: NSControl.StateValue
    let timestamp = Date()

    init(client: OWLClient, device: AVCaptureDevice?, deviceType: OWLDeviceType, state: NSControl.StateValue) {
        self.client = client
        self.device = device
        self.deviceType = deviceType
        self.state = state
    }
}

/// Port of KXControlCenterLogStatus.
private struct OWLControlCenterStatus {
    enum Kind { case unknown, systemAudio, microphone, camera, screen }
    var type: Kind
    var displayName: String?
    var name: String
}

/// Port of AVMonitor (Owl2). On macOS 13+ attribution comes from the Control Center
/// log (`com.apple.controlcenter`), screen capture from the 15+ capture logs, and
/// automation from TCC logs. CoreAudio / CoreMediaIO property listeners track which
/// physical device is running, as in the original. No root privileges are needed.
///
/// Listener callbacks run on `eventQueue` / `deviceAccessQueue` and hop to the main queue for
/// shared state, as in the original.
final class OWLAVMonitor: @unchecked Sendable {
    private static let sendAutomaticEventMinInterval: TimeInterval = 60
    private static let automationExecutionTime: TimeInterval = 1
    private static let storeLogDelayTimeInSeconds: TimeInterval = 6

    var eventCallback: ((OWLEvent) -> Void)?

    private(set) var builtInMic: AVCaptureDevice?
    private(set) var builtInCamera: AVCaptureDevice?

    private var controlCenterLogMonitor = OWLLogMonitor()
    private var screenLogMonitor: OWLLogMonitor?
    private var automaticLogMonitor: OWLLogMonitor?
    private var happenedAutomaticEventInfo: [String: Date] = [:]

    private var audioListeners: [String: (AudioObjectID, AudioObjectPropertyListenerBlock)] = [:]
    private var cameraListeners: [String: (CMIOObjectID, CMIOObjectPropertyListenerBlock)] = [:]

    private let eventQueue = DispatchQueue(label: "org.koix.cleaner.owl.eventQueue", attributes: .concurrent)
    private let deviceAccessQueue = DispatchQueue(label: "org.koix.cleaner.device.access")

    private var lastPrivacyResult: [OWLControlCenterStatus] = []
    private var lastPrivacyResultDate: Date?
    private var lastSystemAudioResult: [OWLControlCenterStatus]?
    private var lastCameraResult: [OWLControlCenterStatus]?
    private var lastMicResult: [OWLControlCenterStatus]?
    private var activeCamera: AVCaptureDevice?
    private var activeMic: AVCaptureDevice?
    private var lastScreenEventDate: Date?
    private var lastScreenEventEndDate: Date?
    private var observers: [NSObjectProtocol] = []

    /// True when the live log stream could not be started (e.g. a standard, non-admin
    /// account): microphone attribution then falls back to CoreAudio process objects.
    private(set) var usesCoreAudioFallback = false
    private var audioProcessTimer: DispatchSourceTimer?
    private var lastAudioInputPIDs: Set<pid_t> = []

    init() {
        builtInMic = Self.findBuiltInMic()
        NSLog("Owl built-in mic: \(builtInMic?.localizedName ?? "-")")
        builtInCamera = Self.findBuiltInCamera()
        NSLog("Owl built-in camera: \(builtInCamera?.localizedName ?? "-")")
    }

    deinit { stop() }

    // MARK: - Devices

    static func devices(_ media: AVMediaType) -> [AVCaptureDevice] {
        var types: [AVCaptureDevice.DeviceType]
        if #available(macOS 14.0, *) {
            types = media == .video ? [.builtInWideAngleCamera, .external, .continuityCamera, .deskViewCamera]
                                    : [.microphone, .external]
        } else {
            types = media == .video ? [.builtInWideAngleCamera, .externalUnknown] : [.builtInMicrophone, .externalUnknown]
        }
        return AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: media, position: .unspecified).devices
    }

    private static func findBuiltInMic() -> AVCaptureDevice? {
        for mic in devices(.audio) where mic.manufacturer == "Apple Inc." {
            if mic.uniqueID == "BuiltInMicrophoneDevice" || mic.localizedName == "Built-in Microphone" { return mic }
        }
        return AVCaptureDevice.default(for: .audio)
    }

    private static func findBuiltInCamera() -> AVCaptureDevice? {
        for camera in devices(.video) where camera.manufacturer == "Apple Inc." {
            if camera.uniqueID == "FaceTime HD Camera" || camera.localizedName == "FaceTime-HD-camera"
                || camera.localizedName == "FaceTime HD Camera" { return camera }
        }
        return AVCaptureDevice.default(for: .video)
    }

    /// `getAVObjectID`: the private `connectionID` of AVCaptureDevice.
    private func objectID(_ device: AVCaptureDevice) -> UInt32 {
        let selector = NSSelectorFromString("connectionID")
        guard device.responds(to: selector) else { return 0 }
        typealias GetID = @convention(c) (AnyObject, Selector) -> UInt32
        return unsafeBitCast(device.method(for: selector), to: GetID.self)(device, selector)
    }

    private func micState(_ device: AVCaptureDevice) -> Int {
        let deviceID = objectID(device)
        guard deviceID != 0 else { return -1 }
        var running: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &running) == noErr else { return -1 }
        return Int(running)
    }

    private func isDeviceValid(_ device: AVCaptureDevice?) -> Bool {
        guard let device, device.isConnected else { return false }
        return Self.devices(.video).contains { $0.uniqueID == device.uniqueID }
    }

    private func cameraState(_ device: AVCaptureDevice) -> Int {
        guard isDeviceValid(device) else { return 0 }
        let deviceID = objectID(device)
        guard deviceID != 0 else { return -1 }
        var running: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var used: UInt32 = 0
        var address = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kAudioDevicePropertyDeviceIsRunningSomewhere),
                                                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                                mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
        let status = CMIOObjectGetPropertyData(deviceID, &address, 0, nil, size, &used, &running)
        size = used
        if status != noErr {
            if status == OSStatus(kCMIOHardwareUnknownPropertyError) || status == OSStatus(kCMIOHardwareBadObjectError) { return 0 }
            return -1
        }
        return Int(running)
    }

    // MARK: - Start / stop

    func start() {
        NSLog("Owl: starting AV monitoring")
        startControlCenterLogMonitor()
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVCaptureDevice.wasConnectedNotification, object: nil, queue: .main) { [weak self] note in
            guard let device = note.object as? AVCaptureDevice else { return }
            if device.hasMediaType(.audio) { self?.watchAudioDevice(device) }
            else if device.hasMediaType(.video) { self?.watchVideoDevice(device) }
        })
        observers.append(center.addObserver(forName: AVCaptureDevice.wasDisconnectedNotification, object: nil, queue: .main) { [weak self] note in
            guard let device = note.object as? AVCaptureDevice else { return }
            if device.hasMediaType(.audio) { self?.unwatchAudioDevice(device) }
            else if device.hasMediaType(.video) { self?.unwatchVideoDevice(device) }
        })
    }

    func stop() {
        controlCenterLogMonitor?.stop()
        unwatchAllAudioDevice()
        unwatchAllVideoDevice()
        unwatchAllScreen()
        unwatchAutomatic()
        stopAudioProcessPolling()
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.removeAll()
        lastSystemAudioResult = nil
        lastCameraResult = nil
        lastMicResult = nil
    }

    func watchAllAudioDevice() {
        Self.devices(.audio).forEach { watchAudioDevice($0) }
        if usesCoreAudioFallback { startAudioProcessPolling() }
    }

    func watchAllVideoDevice() {
        Self.devices(.video).forEach { watchVideoDevice($0) }
    }

    func watchAllScreen() {
        if #available(macOS 15.0, *) {
            if screenLogMonitor == nil { screenLogMonitor = OWLLogMonitor() }
            monitor15Screen()
        }
    }

    func watchAutomatic() {
        if automaticLogMonitor == nil {
            automaticLogMonitor = OWLLogMonitor()
            happenedAutomaticEventInfo = [:]
        }
        monitorAutomatic()
    }

    func unwatchAllAudioDevice() {
        for (uid, entry) in audioListeners {
            var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
                                                     mScope: kAudioObjectPropertyScopeGlobal,
                                                     mElement: kAudioObjectPropertyElementMain)
            AudioObjectRemovePropertyListenerBlock(entry.0, &address, eventQueue, entry.1)
            audioListeners[uid] = nil
        }
        stopAudioProcessPolling()
    }

    func unwatchAllVideoDevice() {
        for (uid, entry) in cameraListeners {
            var address = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kAudioDevicePropertyDeviceIsRunningSomewhere),
                                                    mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                                    mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
            CMIOObjectRemovePropertyListenerBlock(entry.0, &address, eventQueue, entry.1)
            cameraListeners[uid] = nil
        }
    }

    func unwatchAllScreen() {
        screenLogMonitor?.stop()
        screenLogMonitor = nil
    }

    func unwatchAutomatic() {
        automaticLogMonitor?.stop()
        automaticLogMonitor = nil
    }

    // MARK: - Device listeners

    @discardableResult
    private func watchAudioDevice(_ device: AVCaptureDevice) -> Bool {
        guard audioListeners[device.uniqueID] == nil else { return true }
        let deviceID = objectID(device)
        guard deviceID != 0 else {
            NSLog("Owl: failed to find \(device.localizedName)'s object id")
            return false
        }
        let listener: AudioObjectPropertyListenerBlock = { [weak self, weak device] _, _ in
            guard let self, let device else { return }
            let state = self.micState(device)
            NSLog("Owl mic: \(device.localizedName) changed state to \(state)")
            if state == 1 {
                nonisolated(unsafe) let mic = device
                DispatchQueue.main.async { self.activeMic = mic }
            }
        }
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectAddPropertyListenerBlock(deviceID, &address, eventQueue, listener) == noErr else { return false }
        audioListeners[device.uniqueID] = (deviceID, listener)
        return true
    }

    @discardableResult
    private func watchVideoDevice(_ device: AVCaptureDevice) -> Bool {
        guard cameraListeners[device.uniqueID] == nil else { return true }
        let deviceID = objectID(device)
        guard deviceID != 0 else {
            NSLog("Owl: failed to find \(device.localizedName)'s object id")
            return false
        }
        let listener: CMIOObjectPropertyListenerBlock = { [weak self, weak device] _, _ in
            guard let self, let device, self.isDeviceValid(device) else { return }
            self.deviceAccessQueue.async {
                guard self.isDeviceValid(device) else { return }
                let state = self.cameraState(device)
                NSLog("Owl camera: \(device.localizedName) changed state to \(state)")
                if state == 1 {
                    nonisolated(unsafe) let camera = device
                    DispatchQueue.main.async { self.activeCamera = camera }
                }
            }
        }
        var address = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kAudioDevicePropertyDeviceIsRunningSomewhere),
                                                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                                mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
        guard CMIOObjectAddPropertyListenerBlock(deviceID, &address, eventQueue, listener) == noErr else { return false }
        cameraListeners[device.uniqueID] = (deviceID, listener)
        return true
    }

    private func unwatchAudioDevice(_ device: AVCaptureDevice) {
        guard let entry = audioListeners[device.uniqueID] else { return }
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        AudioObjectRemovePropertyListenerBlock(entry.0, &address, eventQueue, entry.1)
        audioListeners[device.uniqueID] = nil
    }

    private func unwatchVideoDevice(_ device: AVCaptureDevice) {
        guard let entry = cameraListeners[device.uniqueID] else { return }
        var address = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kAudioDevicePropertyDeviceIsRunningSomewhere),
                                                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                                mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
        CMIOObjectRemovePropertyListenerBlock(entry.0, &address, eventQueue, entry.1)
        cameraListeners[device.uniqueID] = nil
    }

    // MARK: - Control Center log (macOS 13+)

    private func startControlCenterLogMonitor() {
        if #available(macOS 14.0, *) {
        } else {
            // macOS 13 logs are not continuous: start from an empty state.
            lastSystemAudioResult = []
            lastMicResult = []
            lastCameraResult = []
        }
        let started = controlCenterLogMonitor?.start(predicate: NSPredicate(format: "subsystem=='com.apple.controlcenter'")) { [weak self] event in
            guard let self, let message = event.composedMessage else { return }
            var result: [OWLControlCenterStatus]?
            if #available(macOS 14.0, *) {
                if message.contains("SystemStatus update: ") { result = Self.parseAttributions(message) }
            } else if message.contains("Active activity attributions changed to") {
                result = Self.parseMacOS13Attributions(message)
            }
            guard let result else { return }
            DispatchQueue.main.async {
                self.lastPrivacyResult = result
                // Coalesce changes within one second to drop permission jitter.
                if let last = self.lastPrivacyResultDate, -last.timeIntervalSinceNow < 1 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                        if let date = self.lastPrivacyResultDate, -date.timeIntervalSinceNow > 1 {
                            self.lastPrivacyResultDate = Date()
                            self.consume(self.lastPrivacyResult)
                        }
                    }
                } else {
                    self.lastPrivacyResultDate = Date()
                    self.consume(self.lastPrivacyResult)
                }
            }
        } ?? false
        usesCoreAudioFallback = !started
        if !started { NSLog("Owl: live log stream unavailable, using CoreAudio process attribution for the microphone") }
    }

    private func consume(_ result: [OWLControlCenterStatus]) {
        processPrivacyStatusChange(result, type: .camera)
        processPrivacyStatusChange(result, type: .systemAudio)
        processPrivacyStatusChange(result, type: .microphone)
    }

    private func processPrivacyStatusChange(_ result: [OWLControlCenterStatus], type: OWLControlCenterStatus.Kind) {
        let current = result.filter { $0.type == type }
        let last: [OWLControlCenterStatus]
        switch type {
        case .systemAudio:
            guard let previous = lastSystemAudioResult else { lastSystemAudioResult = current; return }
            last = previous
            lastSystemAudioResult = current
        case .camera:
            guard let previous = lastCameraResult else { lastCameraResult = current; return }
            last = previous
            lastCameraResult = current
        case .microphone:
            guard let previous = lastMicResult else { lastMicResult = current; return }
            last = previous
            lastMicResult = current
        default:
            return
        }
        if current.isEmpty && last.isEmpty { return }
        for old in last where !current.contains(where: { $0.name == old.name }) {
            processPrivacyEvent(old, state: .off, type: type)
        }
        for new in current where !last.contains(where: { $0.name == new.name }) {
            NSLog("Owl privacy status new event \(new.name) \(type)")
            processPrivacyEvent(new, state: .on, type: type)
        }
    }

    private func processPrivacyEvent(_ status: OWLControlCenterStatus, state: NSControl.StateValue, type: OWLControlCenterStatus.Kind) {
        let client = OWLClient()
        client.processBundleID = status.name
        if state == .off {
            // Pair with the start event: the pid may be gone already.
            client.pid = nil
        } else {
            let pid = OWLGUIApplicationPid(bundleIdentifier: status.name)
            client.pid = NSNumber(value: pid)
            client.path = OWLValue(OWLProcessPath(pid))
            client.name = OWLValue(OWLProcessName(client.path))
        }
        let event: OWLEvent
        switch type {
        case .systemAudio: event = OWLEvent(client: client, device: nil, deviceType: .systemAudio, state: state)
        case .camera: event = OWLEvent(client: client, device: activeCamera, deviceType: .camera, state: state)
        case .microphone: event = OWLEvent(client: client, device: activeMic, deviceType: .microphone, state: state)
        case .screen: event = OWLEvent(client: client, device: nil, deviceType: .screen, state: state)
        case .unknown: return
        }
        eventCallback?(event)
    }

    private static func kind(_ type: String) -> OWLControlCenterStatus.Kind {
        switch type {
        case "mic": return .microphone
        case "aud": return .systemAudio
        case "scr": return .screen
        case "cam": return .camera
        default: return .unknown
        }
    }

    private static let caredKinds: [OWLControlCenterStatus.Kind] = [.systemAudio, .camera, .microphone]

    private static func parseAttributions(_ log: String) -> [OWLControlCenterStatus] {
        guard let regex = try? NSRegularExpression(pattern: "\\[([a-zA-Z0-9_]+)\\]\\s*(.*?)\\s*\\(([^)]+)\\)",
                                                   options: .dotMatchesLineSeparators) else { return [] }
        let ns = log as NSString
        return regex.matches(in: log, range: NSRange(location: 0, length: ns.length)).compactMap { match in
            guard match.numberOfRanges >= 4 else { return nil }
            let status = OWLControlCenterStatus(type: kind(ns.substring(with: match.range(at: 1))),
                                                displayName: ns.substring(with: match.range(at: 2)).trimmingCharacters(in: .whitespaces),
                                                name: ns.substring(with: match.range(at: 3)))
            return caredKinds.contains(status.type) ? status : nil
        }
    }

    private static func parseMacOS13Attributions(_ log: String) -> [OWLControlCenterStatus] {
        guard let regex = try? NSRegularExpression(pattern: "\"([^:]+):([^\"]+)\"", options: .dotMatchesLineSeparators) else { return [] }
        let ns = log as NSString
        return regex.matches(in: log, range: NSRange(location: 0, length: ns.length)).compactMap { match in
            guard match.numberOfRanges >= 3 else { return nil }
            let status = OWLControlCenterStatus(type: kind(ns.substring(with: match.range(at: 1))), displayName: nil,
                                                name: ns.substring(with: match.range(at: 2)))
            return caredKinds.contains(status.type) ? status : nil
        }
    }

    // MARK: - Automation (TCC)

    private func monitorAutomatic() {
        let predicate = NSPredicate(format: "subsystem == 'com.apple.TCC' AND message CONTAINS 'TCCAccessRequestIndirect: TCCAccessRequestIndirect with pid'")
        automaticLogMonitor?.start(predicate: predicate) { [weak self] logEvent in
            guard let message = logEvent.composedMessage else { return }
            let ns = message as NSString
            var targetPid = 0
            if let regex = try? NSRegularExpression(pattern: "pid (\\d+)"),
               let match = regex.firstMatch(in: message, range: NSRange(location: 0, length: ns.length)), match.numberOfRanges > 1 {
                targetPid = Int(ns.substring(with: match.range(at: 1))) ?? 0
            }
            var callerBundleID: String?
            if let regex = try? NSRegularExpression(pattern: "kTCCCodeIdentityIdentifier = \"([^\"]+)\""),
               let match = regex.firstMatch(in: message, range: NSRange(location: 0, length: ns.length)), match.numberOfRanges > 1 {
                callerBundleID = ns.substring(with: match.range(at: 1))
            }
            guard let callerBundleID, !callerBundleID.lowercased().hasPrefix("com.apple."), targetPid > 0 else { return }
            DispatchQueue.main.async {
                guard let self else { return }
                let client = OWLClient()
                let event = OWLEvent(client: client, device: nil, deviceType: .automatic, state: .on)
                client.processBundleID = callerBundleID
                let callerPid = OWLGUIApplicationPid(bundleIdentifier: callerBundleID)
                guard callerPid > 0 else { return }
                client.pid = NSNumber(value: callerPid)
                client.path = OWLValue(OWLProcessPath(callerPid))
                client.name = OWLValue(OWLProcessName(client.path))
                client.targetPid = NSNumber(value: targetPid)
                client.targetPath = OWLValue(OWLProcessPath(pid_t(targetPid)))
                client.targetName = OWLValue(OWLProcessName(client.targetPath))

                let savedKey = "\(callerBundleID)_\(targetPid)"
                if let last = self.happenedAutomaticEventInfo[savedKey],
                   Date().timeIntervalSince(last) < Self.sendAutomaticEventMinInterval { return }
                NSLog("Owl automatic message: \(message)")
                self.happenedAutomaticEventInfo[savedKey] = Date()
                self.eventCallback?(event)
            }
        }
    }

    // MARK: - Screen capture (macOS 15+)

    private func monitor15Screen() {
        let predicate = NSPredicate(format: "sender == 'replayd' OR sender == 'screencapture' OR sender == 'ScreenCaptureKit' OR sender == 'AVFCapture' OR sender == 'ReplayKit'")
        screenLogMonitor?.start(predicate: predicate) { [weak self] logEvent in
            guard let message = logEvent.composedMessage else { return }
            DispatchQueue.main.async {
                guard let self else { return }
                if self.lastScreenEventDate == nil || -self.lastScreenEventDate!.timeIntervalSinceNow > 1 {
                    if message.contains("SLSHWCaptureDesktopProxying_block_invoke") || message == "Capturing image" {
                        self.lastScreenEventDate = Date()
                        self.handleScreenLogEvent(logEvent, isScreenShot: true, isFinish: false)
                    } else if message.contains("[RPDaemonProxy proxyCoreGraphicsWithMethodType:") {
                        self.lastScreenEventDate = Date()
                        self.handleScreenLogEvent(logEvent, isScreenShot: true, isFinish: false)
                    } else if message.contains("[SCStreamManager registerStream:]") {
                        self.lastScreenEventDate = Date()
                        self.handleScreenLogEvent(logEvent, isScreenShot: false, isFinish: false)
                    } else if message.contains("[AVCaptureSession_Tundra addInput:]") && message.contains("AVCaptureScreenInput") {
                        self.lastScreenEventDate = Date()
                        self.handleScreenLogEvent(logEvent, isScreenShot: false, isFinish: false)
                    }
                }
                if self.lastScreenEventEndDate == nil || -self.lastScreenEventEndDate!.timeIntervalSinceNow > 1 {
                    if message.contains("[SCStreamManager deregisterStream:]")
                        || message.contains("[AVCaptureSession_Tundra removeInput:]")
                        || message.contains("Recording stop requested at") {
                        self.lastScreenEventEndDate = Date()
                        self.handleScreenLogEvent(logEvent, isScreenShot: false, isFinish: true)
                    }
                }
            }
        }
    }

    private func handleScreenLogEvent(_ logEvent: OWLLogEvent, isScreenShot: Bool, isFinish: Bool) {
        let client = OWLClient()
        let event = OWLEvent(client: client, device: nil, deviceType: .screen, state: .on)
        var pid = logEvent.processIdentifier
        client.path = OWLValue(OWLProcessPath(pid))
        if client.path?.hasSuffix("sbin/screencapture") == true {
            // The system screenshot tool: its parent is the real initiator.
            let ppid = OWLParentProcessID(pid)
            if ppid > 0 {
                pid = ppid
                client.path = OWLValue(OWLProcessPath(ppid))
            }
        }
        client.pid = NSNumber(value: pid)
        client.processBundleID = OWLGUIApplicationBundleIdentifier(pid: pid)
        if isFinish {
            event.state = .off
            client.pid = NSNumber(value: 0)
        } else {
            client.name = OWLValue(OWLProcessName(client.path))
        }
        if isScreenShot { event.deviceExtra = 1 }
        eventCallback?(event)
    }

    /// The user blocked a screen capture app: emit the matching end event.
    func killScreenCaptureApp(bundleID: String?) {
        let client = OWLClient()
        client.pid = NSNumber(value: 0)
        client.processBundleID = bundleID
        eventCallback?(OWLEvent(client: client, device: nil, deviceType: .screen, state: .off))
    }

    // MARK: - Front-most app (offline log store)

    func updateFrontMostWindow(completion: (@MainActor @Sendable (String?) -> Void)?) {
        let startDate = Date(timeIntervalSinceNow: Self.automationExecutionTime)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.storeLogDelayTimeInSeconds) {
            guard let store = try? OSLogStore.local() else { completion?(nil); return }
            let position = store.position(date: startDate)
            let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
                NSPredicate(format: "process == 'runningboardd'"),
                NSPredicate(format: "message MATCHES[c] '^Acquiring assertion targeting \\\\[(app<application|osservice).*'"),
                NSPredicate(format: "message CONTAINS[c] 'frontmost:'"),
            ])
            guard let entries = try? store.getEntries(with: .reverse, at: position, matching: predicate) else {
                completion?(nil)
                return
            }
            var count = 0
            var bundleID: String?
            for entry in entries {
                if let found = Self.extractBundleID(entry.composedMessage), !found.isEmpty {
                    bundleID = found
                    break
                }
                count += 1
                if count >= 100 { break }
            }
            completion?(bundleID)
        }
    }

    private static func extractBundleID(_ message: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: "(?:app<application\\.([\\w\\.]+)\\.\\d+\\.\\d+|osservice<([\\w\\.]+))") else { return nil }
        let ns = message as NSString
        guard let match = regex.firstMatch(in: message, range: NSRange(location: 0, length: ns.length)) else { return nil }
        if match.range(at: 1).location != NSNotFound { return ns.substring(with: match.range(at: 1)) }
        if match.range(at: 2).location != NSNotFound { return ns.substring(with: match.range(at: 2)) }
        return nil
    }

    // MARK: - CoreAudio process attribution (fallback without the live log stream)

    private func startAudioProcessPolling() {
        guard #available(macOS 14.2, *), audioProcessTimer == nil else { return }
        lastAudioInputPIDs = Self.audioInputPIDs()
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + 1, repeating: 1)
        timer.setEventHandler { [weak self] in self?.pollAudioProcesses() }
        timer.resume()
        audioProcessTimer = timer
    }

    private func stopAudioProcessPolling() {
        audioProcessTimer?.cancel()
        audioProcessTimer = nil
        lastAudioInputPIDs = []
    }

    private func pollAudioProcesses() {
        guard #available(macOS 14.2, *) else { return }
        let current = Self.audioInputPIDs()
        for pid in current.subtracting(lastAudioInputPIDs) where pid != getpid() {
            let client = OWLClient()
            client.pid = NSNumber(value: pid)
            client.path = OWLValue(OWLProcessPath(pid))
            client.name = OWLValue(OWLProcessName(client.path))
            client.processBundleID = OWLGUIApplicationBundleIdentifier(pid: pid) ?? OWLFindAppBundle(client.path ?? "")?.bundleIdentifier
            eventCallback?(OWLEvent(client: client, device: activeMic ?? builtInMic, deviceType: .microphone, state: .on))
        }
        for pid in lastAudioInputPIDs.subtracting(current) where pid != getpid() {
            let client = OWLClient()
            client.pid = nil
            client.processBundleID = OWLGUIApplicationBundleIdentifier(pid: pid) ?? OWLFindAppBundle(OWLProcessPath(pid) ?? "")?.bundleIdentifier
            eventCallback?(OWLEvent(client: client, device: activeMic ?? builtInMic, deviceType: .microphone, state: .off))
        }
        lastAudioInputPIDs = current
    }

    @available(macOS 14.2, *)
    private static func audioInputPIDs() -> Set<pid_t> {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &objects) == noErr else { return [] }
        var result = Set<pid_t>()
        for object in objects {
            var running: UInt32 = 0
            var runningSize = UInt32(MemoryLayout<UInt32>.size)
            var runningAddress = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyIsRunningInput,
                                                            mScope: kAudioObjectPropertyScopeGlobal,
                                                            mElement: kAudioObjectPropertyElementMain)
            guard AudioObjectGetPropertyData(object, &runningAddress, 0, nil, &runningSize, &running) == noErr, running != 0 else { continue }
            var pid: pid_t = 0
            var pidSize = UInt32(MemoryLayout<pid_t>.size)
            var pidAddress = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyPID,
                                                        mScope: kAudioObjectPropertyScopeGlobal,
                                                        mElement: kAudioObjectPropertyElementMain)
            if AudioObjectGetPropertyData(object, &pidAddress, 0, nil, &pidSize, &pid) == noErr, pid > 0 { result.insert(pid) }
        }
        return result
    }
}

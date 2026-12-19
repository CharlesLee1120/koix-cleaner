// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import UserNotifications

private func owlAppName(_ bundle: Bundle) -> String? {
    if let name = bundle.localizedInfoDictionary?["CFBundleDisplayName"] as? String { return name }
    if let name = bundle.localizedInfoDictionary?["CFBundleName"] as? String { return name }
    if let name = bundle.infoDictionary?["CFBundleName"] as? String { return name }
    return bundle.infoDictionary?["CFBundleExecutable"] as? String
}

/// Port of Owl2AppItem.
/// `@unchecked Sendable`: created and updated on the main thread (the language observer uses the main queue); not compiler-checked.
class OWLAppItem: @unchecked Sendable {
    private(set) var name: String?
    private(set) var executableName: String?
    private(set) var iconPath: String?
    private(set) var identifier: String?
    private(set) var appPath: String?
    private(set) var sysApp = false

    // Allow list
    private(set) var isWatchAudio = false
    private(set) var isWatchCamera = false
    private(set) var isWatchSpeaker = false
    private(set) var isWatchScreen = false
    private(set) var isWatchAutomatic = false

    private var watchModifyRecords: [OWLLogHardware: Bool] = [:]
    private var languageObserver: NSObjectProtocol?

    init(appPath: String?) {
        updateAppInfo(appPath: appPath)
        addNotificationObserver()
    }

    init(dic: [String: Any]) {
        name = dic[OWLKey.appName] as? String
        executableName = dic[OWLKey.executableName] as? String
        iconPath = dic[OWLKey.appIcon] as? String
        identifier = dic[OWLKey.identifier] as? String
        appPath = dic[OWLKey.bubblePath] as? String
        sysApp = OWLBool(dic[OWLKey.appleApp])
        isWatchAudio = OWLBool(dic[OWLKey.watchAudio])
        isWatchCamera = OWLBool(dic[OWLKey.watchCamera])
        isWatchSpeaker = OWLBool(dic[OWLKey.watchSpeaker])
        isWatchScreen = OWLBool(dic[OWLKey.watchScreen])
        isWatchAutomatic = OWLBool(dic[OWLKey.watchAutomatic])
        addNotificationObserver()
    }

    /// Copy (used by the allow-list / selection subclasses).
    init(copying other: OWLAppItem) {
        name = other.name
        executableName = other.executableName
        iconPath = other.iconPath
        identifier = other.identifier
        appPath = other.appPath
        sysApp = other.sysApp
        isWatchAudio = other.isWatchAudio
        isWatchCamera = other.isWatchCamera
        isWatchSpeaker = other.isWatchSpeaker
        isWatchScreen = other.isWatchScreen
        isWatchAutomatic = other.isWatchAutomatic
    }

    deinit {
        if let languageObserver { DistributedNotificationCenter.default().removeObserver(languageObserver) }
    }

    func toDictionary() -> [String: Any] {
        var dic: [String: Any] = [:]
        if let name { dic[OWLKey.appName] = name }
        if let executableName { dic[OWLKey.executableName] = executableName }
        if let iconPath { dic[OWLKey.appIcon] = iconPath }
        if let identifier { dic[OWLKey.identifier] = identifier }
        if let appPath { dic[OWLKey.bubblePath] = appPath }
        dic[OWLKey.appleApp] = sysApp
        dic[OWLKey.watchAudio] = isWatchAudio
        dic[OWLKey.watchCamera] = isWatchCamera
        dic[OWLKey.watchSpeaker] = isWatchSpeaker
        dic[OWLKey.watchScreen] = isWatchScreen
        dic[OWLKey.watchAutomatic] = isWatchAutomatic
        return dic
    }

    private func addNotificationObserver() {
        languageObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("user_language_change"), object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.updateAppInfo(appPath: self.appPath)
        }
    }

    private func updateAppInfo(appPath: String?) {
        guard let appPath, FileManager.default.fileExists(atPath: appPath),
              let bundle = Bundle(path: appPath) else { return }
        var icon: String?
        if let iconFile = bundle.infoDictionary?["CFBundleIconFile"] as? String, let resourcePath = bundle.resourcePath {
            icon = (resourcePath as NSString).appendingPathComponent(iconFile)
            if (icon! as NSString).pathExtension.isEmpty { icon = (icon! as NSString).appendingPathExtension("icns") }
        }
        iconPath = icon
        name = owlAppName(bundle)
        identifier = bundle.infoDictionary?["CFBundleIdentifier"] as? String
        executableName = bundle.infoDictionary?["CFBundleExecutable"] as? String
        sysApp = identifier?.hasPrefix("com.apple") ?? false
        self.appPath = appPath
    }

    func syncUpdateWL(_ dic: [String: OWLAppItem]) {
        guard let identifier, !identifier.isEmpty else { return }
        let appItem = dic[identifier]
        isWatchAudio = appItem?.isWatchAudio ?? false
        isWatchCamera = appItem?.isWatchCamera ?? false
        isWatchSpeaker = appItem?.isWatchSpeaker ?? false
        isWatchScreen = appItem?.isWatchScreen ?? false
        isWatchAutomatic = appItem?.isWatchAutomatic ?? false
    }

    func setWatchValue(_ value: Bool, forHardware hardware: OWLLogHardware) {
        watchModifyRecords[hardware] = true
        switch hardware {
        case .audio: isWatchAudio = value
        case .video: isWatchCamera = value
        case .systemAudio: isWatchSpeaker = value
        case .screen: isWatchScreen = value
        case .automation: isWatchAutomatic = value
        default: break
        }
    }

    func merge(with another: OWLAppItem) {
        if let identifier, let otherID = another.identifier, identifier != otherID { return }
        name = another.name
        executableName = another.executableName
        iconPath = another.iconPath
        appPath = another.appPath
        sysApp = another.sysApp
        if another.watchModifyRecords[.audio] == true { isWatchAudio = another.isWatchAudio }
        if another.watchModifyRecords[.video] == true { isWatchCamera = another.isWatchCamera }
        if another.watchModifyRecords[.systemAudio] == true { isWatchSpeaker = another.isWatchSpeaker }
        if another.watchModifyRecords[.screen] == true { isWatchScreen = another.isWatchScreen }
        if another.watchModifyRecords[.automation] == true { isWatchAutomatic = another.isWatchAutomatic }
    }

    func enableAllWatchSwitch() {
        setWatchValue(true, forHardware: .audio)
        setWatchValue(true, forHardware: .video)
        setWatchValue(true, forHardware: .systemAudio)
        setWatchValue(true, forHardware: .screen)
        setWatchValue(true, forHardware: .automation)
    }
}

/// Bool from NSNumber / Int / String (database rows).
func OWLBool(_ value: Any?) -> Bool {
    switch value {
    case let b as Bool: return b
    case let n as NSNumber: return n.boolValue
    case let i as Int: return i != 0
    case let i as Int64: return i != 0
    case let s as String: return (s as NSString).boolValue
    default: return false
    }
}

func OWLInt(_ value: Any?) -> Int {
    switch value {
    case let n as NSNumber: return n.intValue
    case let i as Int: return i
    case let i as Int64: return Int(i)
    case let i as Int32: return Int(i)
    case let s as String: return Int(s) ?? 0
    default: return 0
    }
}

private let kSuffixApp = ".app/"
private let kSuffixAppex = ".appex/"

/// Port of Owl2LogProcessItem (+KXConvenient).
final class OWLLogProcessItem {
    let originalDic: [String: Any]
    let pid: NSNumber?
    let name: String?
    let executablePath: String?
    let deviceType: NSNumber?
    let deviceExtra: NSNumber?
    let deviceName: String?
    let identifier: String?
    let delta: NSNumber?
    private(set) var appItem: OWLAppItem?
    private(set) var parentAppItem: OWLAppItem?

    init(processDic dic: [String: Any]) {
        originalDic = dic
        pid = dic[OWLKey.procID] as? NSNumber
        name = dic[OWLKey.procName] as? String
        executablePath = dic[OWLKey.procPath] as? String
        deviceType = dic[OWLKey.deviceType] as? NSNumber
        deviceExtra = dic[OWLKey.deviceExtra] as? NSNumber
        deviceName = dic[OWLKey.deviceName] as? String
        identifier = dic[OWLKey.bundleID] as? String
        delta = dic[OWLKey.procDelta] as? NSNumber
        updateAppInfo(executablePath: executablePath)
    }

    func toDictionary() -> [String: Any] {
        var dic: [String: Any] = [:]
        if let pid { dic[OWLKey.procID] = pid }
        if let name { dic[OWLKey.procName] = name }
        if let executablePath { dic[OWLKey.procPath] = executablePath }
        if let deviceType { dic[OWLKey.deviceType] = deviceType }
        if let deviceExtra { dic[OWLKey.deviceExtra] = deviceExtra }
        if let deviceName { dic[OWLKey.deviceName] = deviceName }
        if let identifier { dic[OWLKey.bundleID] = identifier }
        if let delta { dic[OWLKey.procDelta] = delta }
        if let appItem { dic[OWLKey.appItemKey] = appItem.toDictionary() }
        if let parentAppItem { dic[OWLKey.parentAppItemKey] = parentAppItem.toDictionary() }
        return dic
    }

    private func updateAppInfo(executablePath: String?) {
        guard let executablePath else { return }
        let count = countAppAndAppEx(in: executablePath)
        if count == 0 {
            appItem = nil
            parentAppItem = nil
        } else if count == 1 {
            appItem = createAppItem(executablePath, backwards: true)
            parentAppItem = nil
        } else {
            appItem = createAppItem(executablePath, backwards: true)
            parentAppItem = createAppItem(executablePath, backwards: false)
        }
    }

    private func createAppItem(_ executablePath: String, backwards: Bool) -> OWLAppItem {
        let appPath = appPathFrom(executablePath, suffix: kSuffixApp, backwards: backwards)
            ?? appPathFrom(executablePath, suffix: kSuffixAppex, backwards: backwards)
        return OWLAppItem(appPath: appPath)
    }

    private func appPathFrom(_ executablePath: String, suffix: String, backwards: Bool) -> String? {
        let ns = executablePath as NSString
        let range = ns.range(of: suffix, options: backwards ? .backwards : [])
        guard range.location != NSNotFound else { return nil }
        return ns.substring(to: range.location + range.length)
    }

    private func countAppAndAppEx(in string: String) -> Int {
        let ns = string as NSString
        var count = 0
        for ext in [kSuffixApp, kSuffixAppex] {
            var range = ns.range(of: ext)
            while range.location != NSNotFound {
                count += 1
                let start = range.location + range.length
                range = ns.range(of: ext, options: [], range: NSRange(location: start, length: ns.length - start))
            }
        }
        return count
    }

    // MARK: KXConvenient

    var convenientMainAppItem: OWLAppItem? { parentAppItem ?? appItem }

    var convenientIdentifier: String? { parentAppItem?.identifier ?? appItem?.identifier ?? identifier }

    var convenientName: String? { parentAppItem?.name ?? appItem?.name ?? name }

    var convenientAppPath: String? { parentAppItem?.appPath ?? appItem?.appPath ?? executablePath }

    var convenientThirdAppAction: OWLLogThirdAppAction {
        let count = delta?.intValue ?? 0
        if count > 0 { return .start }
        if count < 0 { return .stop }
        return .none
    }

    var convenientThirdAppActionForLog: OWLLogThirdAppAction {
        let action = convenientThirdAppAction
        if convenientHardware == .screen {
            let shot = deviceExtra?.boolValue ?? false
            if action == .start { return shot ? .startForScreenshot : .startForScreenRecording }
            if action == .stop { return shot ? .stopForScreenshot : .stopForScreenRecording }
        }
        return action
    }

    var hardwareRaw: Int { deviceType?.intValue ?? -1 }

    var convenientHardware: OWLLogHardware? { OWLLogHardware(rawValue: hardwareRaw) }

    var convenientHitWhiteList: Bool {
        guard let app = convenientMainAppItem else { return false }
        switch convenientHardware {
        case .video: return app.isWatchCamera
        case .audio: return app.isWatchAudio
        case .systemAudio: return app.isWatchSpeaker
        case .screen: return app.isWatchScreen
        case .automation: return app.isWatchAutomatic
        default: return false
        }
    }
}

/// Notification user-info keys (port of KXUserNotificationCenter constants).
enum OWLNotificationKey {
    static let notificationKey = "_notification_key"
    static let actionIdKey = "ACTION_ID"
    static let logProcessItemKey = "kLogProcessItemKey"

    static let video = "kOwlVedioNotification"
    static let audio = "kOwlAudioNotification"
    static let videoAndAudio = "kOwlVedioAndAudioNotification"
    static let systemAudio = "kOwl2SystemAudioNotification"
    static let screen = "kOwl2ScreenNotification"
    static let automatic = "kOwl2AutomaticNotification"
    static let all: Set<String> = [video, audio, videoAndAudio, systemAudio, screen, automatic]

    /// Action identifiers (UNNotificationActionButtonDidBlock etc.).
    static let actionButton = "UNNotificationActionButtonDidBlock"
    static let otherButton = "UNNotificationActionOtherButtonDidBlock"
    static let preventButton = "kUNNotificationActionPreventButtonDidBlock"
}

/// Port of Owl2NotificationItem.
final class OWLNotificationItem {
    let processItem: OWLLogProcessItem
    private(set) var notificationKey: String?
    let uuid: String
    private(set) var actionId: String?
    private(set) var userAction: OWLLogUserAction = .none

    init(logProcessItem item: OWLLogProcessItem, key: String) {
        processItem = item
        notificationKey = key
        uuid = UUID().uuidString
    }

    init(dic: [AnyHashable: Any]) {
        processItem = OWLLogProcessItem(processDic: dic[OWLNotificationKey.logProcessItemKey] as? [String: Any] ?? [:])
        notificationKey = dic[OWLNotificationKey.notificationKey] as? String
        uuid = dic[OWLKey.uuid] as? String ?? UUID().uuidString
        actionId = dic[OWLNotificationKey.actionIdKey] as? String
    }

    var userInfo: [String: Any] {
        var dic: [String: Any] = [OWLNotificationKey.logProcessItemKey: processItem.originalDic]
        if let notificationKey { dic[OWLNotificationKey.notificationKey] = notificationKey }
        dic[OWLKey.uuid] = uuid
        if let actionId { dic[OWLNotificationKey.actionIdKey] = actionId }
        return dic
    }

    func parseUserAction(actionId: String?) {
        if let actionId { self.actionId = actionId }
        var action = OWLLogUserAction.none
        switch processItem.convenientThirdAppAction {
        case .start:
            switch self.actionId {
            case UNNotificationDismissActionIdentifier: action = .close
            case UNNotificationDefaultActionIdentifier: action = .content
            case OWLNotificationKey.actionButton: action = .allow
            case OWLNotificationKey.otherButton: action = .alwaysAllowed
            case OWLNotificationKey.preventButton: action = .prevent
            default: break
            }
        case .stop:
            action = .close
        default:
            break
        }
        userAction = action
    }
}

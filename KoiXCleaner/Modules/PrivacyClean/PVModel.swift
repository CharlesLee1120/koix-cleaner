// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit


/// Port of PRIVACY_APP_TYPE.
enum PVAppType: Int {
    case safari = 1
    case chrome = 2
    case firefox = 3
    case qqBrowser = 4
    case opera = 5
    case chromium = 6
    case microsoftEdgeBeta = 7
    case microsoftEdgeDev = 8
    case microsoftEdgeCanary = 9
    case microsoftEdge = 10

    /// Port of getAppNameByType.
    var appName: String {
        switch self {
        case .safari: return "Safari"
        case .chrome: return "Chrome"
        case .firefox: return "Firefox"
        case .qqBrowser: return "QQBrowser"
        case .opera: return "Opera"
        case .chromium: return "Chromium"
        case .microsoftEdgeBeta: return "Microsoft Edge Beta"
        case .microsoftEdgeDev: return "Microsoft Edge Dev"
        case .microsoftEdgeCanary: return "Microsoft Edge Canary"
        case .microsoftEdge: return "Microsoft Edge"
        }
    }

    /// Port of getDefaultAppNameByType.
    var defaultAppName: String {
        switch self {
        case .chrome: return "Google Chrome"
        default: return appName
        }
    }

    /// Port of getAppIdentifierByType.
    var bundleIdentifier: String {
        switch self {
        case .safari: return "com.apple.Safari"
        case .chrome: return "com.google.Chrome"
        case .firefox: return "org.mozilla.firefox"
        case .qqBrowser: return "com.tencent.QQBrowser"
        case .opera: return "com.operasoftware.Opera"
        case .chromium: return "org.chromium.Chromium"
        case .microsoftEdgeBeta: return "com.microsoft.edgemac.Beta"
        case .microsoftEdgeDev: return "com.microsoft.edgemac.Dev"
        case .microsoftEdgeCanary: return "com.microsoft.edgemac.Canary"
        case .microsoftEdge: return "com.microsoft.edgemac"
        }
    }
}

/// Port of PRIVACY_CATEGORY_TYPE.
enum PVCategoryType: Int {
    case cookie = 1
    case browserHistory = 2
    case downloadHistory = 3
    case session = 4
    case localStorage = 5
    case savePassword = 6
    case autofill = 7

    /// Port of getCategoryNameByType.
    var name: String {
        switch self {
        case .cookie: return "Cookie"
        case .browserHistory: return KXL("PrivacyData_calculateSubItemsTotalNum_1553135349_1", "Privacy")
        case .downloadHistory: return KXL("PrivacyData_calculateSubItemsTotalNum_1553135349_2", "Privacy")
        case .session: return "Session"
        case .localStorage: return KXL("PrivacyData_calculateSubItemsTotalNum_1553135349_3", "Privacy")
        case .savePassword: return KXL("PrivacyData_calculateSubItemsTotalNum_1553135349_4", "Privacy")
        case .autofill: return KXL("PrivacyData_calculateSubItemsTotalNum_1553135349_5", "Privacy")
        }
    }

    /// Port of getCategoryDescByType.
    var desc: String {
        switch self {
        case .cookie: return KXL("PrivacyData_calculateSubItemsTotalNum_1553135349_6", "Privacy")
        case .browserHistory: return KXL("PrivacyData_calculateSubItemsTotalNum_1553135349_7", "Privacy")
        case .downloadHistory: return KXL("PrivacyData_calculateSubItemsTotalNum_1553135349_8", "Privacy")
        case .session: return KXL("PrivacyData_calculateSubItemsTotalNum_1553135349_9", "Privacy")
        case .savePassword: return KXL("PrivacyData_calculateSubItemsTotalNum_1553135349_10", "Privacy")
        case .localStorage: return KXL("PrivacyData_calculateSubItemsTotalNum_1553135349_11", "Privacy")
        case .autofill: return KXL("PrivacyData_calculateSubItemsTotalNum_1553135349_12", "Privacy")
        }
    }

    /// Port of getCategoryImageByType.
    var image: NSImage? {
        switch self {
        case .cookie: return NSImage(named: "privacy_cookie")
        case .browserHistory: return NSImage(named: "privacy_history")
        case .downloadHistory: return NSImage(named: "privacy_download_history")
        case .session: return NSImage(named: "privacy_session")
        case .savePassword: return NSImage(named: "privacy_save_password")
        case .localStorage: return NSImage(named: "privacy_local_storage")
        case .autofill: return NSImage(named: "privacy_autofill")
        }
    }
}

/// Port of BasePrivacyData. The original observed `state` with KVO; here `didSet` does the same.
/// `@unchecked Sendable`: the privacy scan builds this tree on a background queue and hands it to the main thread when done; not compiler-checked.
class PVBasePrivacyData: NSObject, @unchecked Sendable {
    var totalSubNum = 0
    var selectedSubItemNum = 0
    /// nil and empty differ, as in the original (nil = leaf).
    var subItems: [PVBasePrivacyData]?

    var state: NSControl.StateValue = .off {
        didSet { changeSelectedNum(by: state, old: oldValue) }
    }

    // 通过优先更改 子 item 的 state, 先计算出了 子 item 的 selectNum, 不用继续向下递归.
    private func changeSelectedNum(by newValue: NSControl.StateValue, old oldValue: NSControl.StateValue) {
        if newValue == oldValue && newValue != .mixed { return }
        guard let subItems else {
            selectedSubItemNum = state == .on ? totalSubNum : 0
            return
        }
        selectedSubItemNum = subItems.reduce(0) { $0 + $1.selectedSubItemNum }
    }

    /// 根据子 item 的 state 去决定自己的 state
    func refreshItemStateValue() {
        if subItems == nil { state = state != .off ? .on : .off }

        var totalSub = subItems?.count ?? 0
        var totalMix = 0
        var totalOn = 0
        for sub in subItems ?? [] {
            if sub.totalSubNum == 0 {
                totalSub -= 1
                continue
            }
            if sub.state == .on { totalOn += 1 }
            if sub.state == .mixed { totalMix += 1 }
        }

        if totalSub == 0 {
            state = state != .off ? .on : .off
        } else if totalOn == totalSub {
            state = .on
        } else if totalOn == 0 && totalMix == 0 {
            state = .off
        } else {
            state = .mixed
        }
    }

    @discardableResult
    func resultSelectedCountByRecursive() -> Int {
        var result = 0
        if let subItems {
            for sub in subItems where sub.state != .off {
                result += sub.resultSelectedCountByRecursive()
            }
        } else {
            result = state != .off ? totalSubNum : 0
        }
        selectedSubItemNum = result
        return result
    }

    /// 这个方法也会 recursive, 保证先更改叶子节点 最终更改自己的
    func setStateWithSubItemsIfHave(_ stateValue: NSControl.StateValue) {
        subItems?.forEach { $0.setStateWithSubItemsIfHave(stateValue) }
        state = stateValue
    }

    func calculateSubItemsTotalNum() {
        var total = 0
        for item in subItems ?? [] {
            if item.totalSubNum == 0 { item.calculateSubItemsTotalNum() }
            total += item.totalSubNum
        }
        // 非叶子节点的 item,才需要计算子 item 的数量.
        if totalSubNum == 0 && total > 0 { totalSubNum = total }
    }
}

final class PVPrivacyData: PVBasePrivacyData, @unchecked Sendable {}

final class PVPrivacyAppData: PVBasePrivacyData, @unchecked Sendable {
    var appType: PVAppType = .safari
    var appName = ""
    /// 数据来源的路径
    var dataPath: String?
    var account: String?
    var showAccount: String?
}

final class PVPrivacyCategoryData: PVBasePrivacyData, @unchecked Sendable {
    var categoryType: PVCategoryType = .cookie
    var categoryName = ""
    var tips = ""

    convenience init(_ type: PVCategoryType) {
        self.init()
        categoryType = type
        categoryName = type.name
        tips = type.desc
    }
}

class PVPrivacyItemData: PVBasePrivacyData, @unchecked Sendable {
    var itemName: String?

    convenience init(name: String?, count: Int) {
        self.init()
        itemName = name
        totalSubNum = count
    }
}

final class PVPrivacyFileItemData: PVPrivacyItemData, @unchecked Sendable {
    var path: String?
    var isDirectory = false
}

final class PVPrivacyPlistItemData: PVPrivacyItemData, @unchecked Sendable {
    var path: String?
}

/// Port of BrowserApp.
/// `@unchecked Sendable`: read-only browser description passed to the scan queue; not compiler-checked.
final class PVBrowserApp: @unchecked Sendable {
    var appType: PVAppType = .safari
    var appName = ""
    var bundleIdentifier = ""
    var isRunning = false
    var runningApps: [NSRunningApplication]?
}

/// Port of ScanType.
enum PVScanType: Int {
    case clean = 1
    case get = 2
}

/// Port of ScanDelegate.
protocol PVScanDelegate: AnyObject {
    func scanStart()
    func scanProcess(_ processValue: Double, text progressText: String?)
    func scanEnd(_ privacyData: PVPrivacyData?)
}

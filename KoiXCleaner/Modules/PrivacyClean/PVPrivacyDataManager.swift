// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of PrivacyDataManager: finds installed browsers, scans them on a background queue and
/// cleans the selected data, reporting through `PVScanDelegate`.
/// `@unchecked Sendable`: scans and cleans run on a background queue and report back on the main queue (as in the original); not compiler-checked.
final class PVPrivacyDataManager: @unchecked Sendable {
    weak var delegate: PVScanDelegate?

    private let privilegedLock = NSLock()
    private var privilegedPaths: [(path: String, venue: String)] = []

    // MARK: browsers

    /// Port of +getBrowserIconByType:.
    static func browserIcon(byType type: PVAppType) -> NSImage? {
        let workspace = NSWorkspace.shared
        var applicationPath = workspace.urlForApplication(withBundleIdentifier: type.bundleIdentifier)?.path
        if applicationPath == nil {
            applicationPath = workspace.fullPath(forApplication: type.defaultAppName)
        }
        guard let applicationPath else { return nil }
        return workspace.icon(forFile: applicationPath)
    }

    private static func appRunningArray(_ identifier: String) -> [NSRunningApplication]? {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
        return apps.isEmpty ? nil : apps
    }

    private static func checkAppIfInstalled(_ bundleIdentifier: String) -> Bool {
        !NSWorkspace.shared.urlsForApplications(withBundleIdentifier: bundleIdentifier).isEmpty
    }

    /// 这里如果使用 Set 无法保证 app 的顺序
    private static let needCheckAppTypes: [PVAppType] = [
        .chrome, .chromium, .firefox, .microsoftEdge, .microsoftEdgeBeta, .microsoftEdgeDev,
        .microsoftEdgeCanary, .opera, .qqBrowser, .safari,
    ]

    /// Port of +getInstalledAndRunningBrowserApps.
    static func installedAndRunningBrowserApps() -> [PVBrowserApp] {
        needCheckAppTypes.compactMap { type in
            let identifier = type.bundleIdentifier
            guard checkAppIfInstalled(identifier) else { return nil }
            let app = PVBrowserApp()
            app.appType = type
            app.bundleIdentifier = identifier
            app.appName = type.appName
            app.runningApps = appRunningArray(identifier)
            app.isRunning = app.runningApps != nil
            return app
        }
    }

    @discardableResult
    private static func killBrowserApps(_ apps: [PVBrowserApp]) -> Bool {
        var flagNum = 0
        for app in apps {
            if !app.isRunning || killRunningApplications(app) { flagNum += 1 }
        }
        return flagNum == apps.count
    }

    /// Port of +killRunningApplicationsAt:. Re-reads the processes right before killing (so a
    /// recycled pid is never hit) and only kills a process whose executable still matches.
    private static func killRunningApplications(_ app: PVBrowserApp) -> Bool {
        app.runningApps = appRunningArray(app.bundleIdentifier)
        guard let running = app.runningApps else { return true }
        for item in running {
            let executePath = item.executableURL?.path
            guard let current = NSRunningApplication(processIdentifier: item.processIdentifier),
                  current.executableURL?.path == executePath else { continue }
            if !current.forceTerminate() {
                kill(current.processIdentifier, SIGKILL)
            }
        }
        // Give the browsers a moment to exit so their databases are released before cleaning.
        let deadline = Date().addingTimeInterval(3)
        while Date() < deadline, running.contains(where: { !$0.isTerminated }) {
            Thread.sleep(forTimeInterval: 0.1)
        }
        return true
    }

    // MARK: scan

    func killAppsAndToScan(_ apps: [PVBrowserApp]?, needKill killFlag: Bool) {
        guard let apps else { return }
        browserData(apps, needKill: killFlag)
    }

    private func chromeAppData(running: Bool, processRate: Double, processStart startValue: Double) -> [PVPrivacyAppData] {
        var result: [PVPrivacyAppData] = []
        var appDataAtDefaultPath: PVPrivacyAppData?
        let defaultPath = PVChromeManager.chromeDataDefaultPath()
        for path in PVChromeManager.browserDataPathArray() {
            let manager = PVChromeManager(dataPath: path)
            let data = manager.browserData(manager: self, running: running, processRate: processRate, processStart: startValue)
            if appDataSubItemsCount(data) > 0 { result.append(data) }
            if manager.browserDefaultPath() == defaultPath { appDataAtDefaultPath = data }
        }
        // 当 chrome 没有扫描到任何数据时, 添加 default 目录对应的 appData (防止界面上没有任何数据显示)
        if result.isEmpty, let appDataAtDefaultPath { result.append(appDataAtDefaultPath) }

        // Chrome 多用户时, 获取账户名
        if result.count > 1 {
            for (i, appData) in result.enumerated() {
                var accountName = PVChromeManager.tryGetAccountName(byPath: appData.dataPath)
                if appData.dataPath == defaultPath { accountName = KXL("DefaultAccount", "Privacy") }
                appData.account = accountName
                appData.showAccount = "\(KXL("Account", "Privacy"))\(i + 1): \(accountName ?? "(null)")"
            }
        }
        return result
    }

    private func manager(for type: PVAppType, dataPath: String?) -> PVBaseBrowserManager {
        switch type {
        case .chrome: return PVChromeManager(dataPath: dataPath)
        case .safari: return PVSafariManager.shared
        case .firefox: return PVFirefoxManager.shared
        case .qqBrowser: return PVQQBrowserManager()
        case .opera: return PVOperaManager()
        case .chromium: return PVChromiumManager()
        case .microsoftEdgeBeta: return PVMicrosoftEdgeBetaManager()
        case .microsoftEdgeDev: return PVMicrosoftEdgeDevManager()
        case .microsoftEdgeCanary: return PVMicrosoftEdgeCanaryManager()
        case .microsoftEdge: return PVMicrosoftEdgeManager()
        }
    }

    private func browserData(_ apps: [PVBrowserApp], needKill: Bool) {
        DispatchQueue.global().async {
            if needKill { Self.killBrowserApps(apps) }
            self.delegate?.scanStart()

            var result: [PVBasePrivacyData] = []
            let appProcess = 1.0 / Double(apps.count)
            var processStart = 0.0
            var iteratorIndex = 0
            var countOfFirstAppData = 0

            for app in apps {
                if app.appType == .chrome {
                    for appData in self.chromeAppData(running: app.isRunning, processRate: appProcess, processStart: processStart) {
                        self.insert(appData, in: &result, firstAppItemNum: &countOfFirstAppData, index: iteratorIndex)
                        iteratorIndex += 1
                    }
                } else {
                    let manager = self.manager(for: app.appType, dataPath: nil)
                    let appData = manager.browserData(manager: self, running: app.isRunning, processRate: appProcess, processStart: processStart)
                    self.insert(appData, in: &result, firstAppItemNum: &countOfFirstAppData, index: iteratorIndex)
                    iteratorIndex += 1
                }
                processStart += appProcess
                self.delegate?.scanProcess(processStart, text: nil)
            }

            let data = PVPrivacyData()
            data.subItems = result
            self.delegate?.scanEnd(data)
        }
    }

    /// 第一项展示的 app 需要 expand item 后展示, 所以第一个 app 需要有足够的数据.
    private func insert(_ appData: PVPrivacyAppData, in array: inout [PVBasePrivacyData], firstAppItemNum: inout Int, index: Int) {
        let total = appDataSubItemsCount(appData)
        if index == 0 { firstAppItemNum = total }
        if firstAppItemNum < 50 && total > firstAppItemNum {
            array.insert(appData, at: 0)
            firstAppItemNum = total
        } else {
            array.append(appData)
        }
    }

    private func appDataSubItemsCount(_ appData: PVPrivacyAppData?) -> Int {
        (appData?.subItems ?? []).reduce(0) { $0 + ($1.subItems?.count ?? 0) }
    }

    // MARK: clean

    func killAppAndClean(with privacyData: PVPrivacyData?, runningApps: [PVBrowserApp]?, needKill killFlag: Bool) {
        delegate?.scanStart()
        guard let privacyData, privacyData.selectedSubItemNum != 0 else {
            NSLog("no data need to clean")
            delegate?.scanEnd(privacyData)
            return
        }

        DispatchQueue.global().async {
            if killFlag, let runningApps { Self.killBrowserApps(runningApps) }

            let apps = privacyData.subItems ?? []
            var startProcess = 0.0
            let itemProcess = 1.0 / Double(apps.count)
            var success = true
            for case let appData as PVPrivacyAppData in apps {
                let manager = self.manager(for: appData.appType, dataPath: appData.dataPath)
                success = manager.cleanBrowserData(manager: self, data: appData, processRate: itemProcess, processStart: startProcess) && success
                startProcess += itemProcess
            }
            success = self.flushPrivilegedRemovals() && success
            NSLog(success ? "clean privacy data  success." : "clean privacy data not fully success.")
            self.delegate?.scanEnd(privacyData)
        }
    }

    /// Queues files the user cannot delete (the original removed them through the root daemon).
    func addPrivilegedRemoval(_ paths: [String], venue: String) {
        privilegedLock.lock()
        privilegedPaths.append(contentsOf: paths.map { ($0, venue) })
        privilegedLock.unlock()
    }

    /// Removes every queued path with one administrator prompt.
    private func flushPrivilegedRemovals() -> Bool {
        privilegedLock.lock()
        let pending = privilegedPaths
        privilegedPaths.removeAll()
        privilegedLock.unlock()
        guard !pending.isEmpty else { return true }
        let safe = pending.filter { !PVPathHasUnsafeSymlink($0.path) && PVPathStaysUnderVenue($0.path, $0.venue) }.map(\.path)
        return PVPrivilegedRemove(safe, venue: nil)
    }
}

/// Removes `paths` as administrator with a single authorization prompt (replaces
/// McCoreFunction cleanItemAtPath:array:removeType:McCleanRemoveRoot through the daemon).
/// When `venue` is given every path must stay inside it. Paths with a symlinked component are refused.
@discardableResult
func PVPrivilegedRemove(_ paths: [String], venue: String?) -> Bool {
    let safe = paths.filter { path in
        guard !PVPathHasUnsafeSymlink(path) else { return false }
        if let venue { return PVPathStaysUnderVenue(path, venue) }
        return true
    }
    guard !safe.isEmpty else { return paths.isEmpty }
    func quote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
    let command = "/bin/rm -rf -- " + safe.map(quote).joined(separator: " ")
    let escaped = command.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    let source = "do shell script \"\(escaped)\" with administrator privileges"
    var ok = false
    let run = {
        var error: NSDictionary?
        _ = NSAppleScript(source: source)?.executeAndReturnError(&error)
        if let error { NSLog("[privacy] privileged remove failed: %@", error) }
        ok = error == nil
    }
    if Thread.isMainThread { run() } else { DispatchQueue.main.sync(execute: run) }
    return ok && safe.count == paths.count
}

// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Port of KXLiteCleanerDelegate.
@MainActor
protocol MONLiteCleanerDelegate: AnyObject {
    func scanProgressInfo(_ value: Float, scanPath: String?)
    func scanDidEnd()
    func cleanProgressInfo(_ value: Float)
    func cleanDidEnd(_ size: UInt64)
    /// KXMonitorTrashManager's delegate call.
    func changeTrashViewState()
}

/// The quick junk scan of the popover ("垃圾可清理").
///
/// The monitor requests SmartClean operations from the main app over distributed notifications:
/// - monitor → app `liteScanRequest`; app → monitor `liteScanResult` userInfo["size"] (bytes).
/// - monitor → app `liteCleanRequest`; app → monitor `liteCleanProgress` userInfo["value"] (0…1,
///   scan + clean) and finally `liteCleanResult` userInfo["size"] (bytes removed).
/// When the main app isn't running (or doesn't answer) nothing is scanned or deleted here.
enum MONLiteCleanerBridge {
    static let liteScanRequest = "org.koix.cleaner.monitor.liteScanRequest"
    static let liteScanResult = "org.koix.cleaner.liteScanResult"
    static let liteCleanRequest = "org.koix.cleaner.monitor.liteCleanRequest"
    static let liteCleanProgress = "org.koix.cleaner.liteCleanProgress"
    static let liteCleanResult = "org.koix.cleaner.liteCleanResult"
}

/// Port of KXMonitorTrashPhase.
enum MONTrashPhase {
    case scanNotStart, scanning, scanEnd, needReScan, cleaning
}

/// Port of KXMonitorTrashManager.
@MainActor
final class MONTrashManager {
    static let shared = MONTrashManager()

    /// 1 hour between scans.
    private static let scanInterval: TimeInterval = 60 * 60
    /// How long to wait for the main app's answer.
    private static let replyTimeout: TimeInterval = 120

    weak var delegate: MONLiteCleanerDelegate?
    private(set) var trashPhase: MONTrashPhase = .scanNotStart
    /// -1: not scanned yet.
    private var trashSize: Int = -1
    private var lastCleanTime: TimeInterval = 0
    private var scanTimer: Timer?
    private var scanTimeout: DispatchWorkItem?
    private var cleanTimeout: DispatchWorkItem?

    private init() {
        let center = DistributedNotificationCenter.default()
        center.addObserver(self, selector: #selector(onScanResult(_:)),
                           name: Notification.Name(MONLiteCleanerBridge.liteScanResult), object: nil)
        center.addObserver(self, selector: #selector(onCleanProgress(_:)),
                           name: Notification.Name(MONLiteCleanerBridge.liteCleanProgress), object: nil)
        center.addObserver(self, selector: #selector(onCleanResult(_:)),
                           name: Notification.Name(MONLiteCleanerBridge.liteCleanResult), object: nil)
        // The main app finished a smart clean (MAIN_CLENER_CLEAN_SUCCESS).
        center.addObserver(self, selector: #selector(onReceiveKoiXCleanerTrashClean(_:)),
                           name: Notification.Name(KXConstants.Notification.cleanFinished), object: nil)
    }

    deinit { DistributedNotificationCenter.default().removeObserver(self) }

    func startTrashScan() {
        trashSize = -1
        trashPhase = .scanNotStart
        scanTimer?.invalidate()
        let timer = Timer(timeInterval: Self.scanInterval, repeats: true) { [weak self] _ in
            // Scheduled on RunLoop.main below.
            MainActor.assumeIsolated { self?.onTrashScan() }
        }
        RunLoop.main.add(timer, forMode: .common)
        scanTimer = timer
        onTrashScan()
    }

    private func onTrashScan() {
        guard trashPhase != .cleaning else { return }
        guard MONMainApp.isRunning else {
            // Nothing can scan without the main app; keep the last result.
            if trashSize < 0 { trashPhase = .scanEnd; trashSize = -1 }
            delegate?.changeTrashViewState()
            return
        }
        trashPhase = .scanning
        KXSharedDefaults.post(MONLiteCleanerBridge.liteScanRequest)
        scanTimeout?.cancel()
        let timeout = DispatchWorkItem { [weak self] in
            // Run by DispatchQueue.main.asyncAfter below.
            MainActor.assumeIsolated {
                guard let self, self.trashPhase == .scanning else { return }
                self.trashPhase = .scanEnd
                self.delegate?.changeTrashViewState()
            }
        }
        scanTimeout = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.replyTimeout, execute: timeout)
    }

    @objc nonisolated private func onScanResult(_ note: Notification) {
        let size = (note.userInfo?["size"] as? NSNumber)?.intValue ?? 0
        DispatchQueue.main.async {
            self.scanTimeout?.cancel()
            guard self.trashPhase != .cleaning else { return }
            self.trashSize = size
            self.trashPhase = .scanEnd
            NSLog("[KoiXMonitor] trash scan result size: %ld", size)
            self.delegate?.changeTrashViewState()
        }
    }

    /// True when a quick scan / clean can run (the main app is up).
    var isAvailable: Bool { MONMainApp.isRunning }

    func cleanTrash() {
        guard MONMainApp.isRunning else { return }
        trashPhase = .cleaning
        KXSharedDefaults.post(MONLiteCleanerBridge.liteCleanRequest)
        cleanTimeout?.cancel()
        let timeout = DispatchWorkItem { [weak self] in
            // Run by DispatchQueue.main.asyncAfter below.
            MainActor.assumeIsolated {
                guard let self, self.trashPhase == .cleaning else { return }
                self.trashPhase = .scanEnd
                self.delegate?.cleanDidEnd(0)
            }
        }
        cleanTimeout = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.replyTimeout * 5, execute: timeout)
    }

    @objc nonisolated private func onCleanProgress(_ note: Notification) {
        let value = (note.userInfo?["value"] as? NSNumber)?.floatValue ?? 0
        DispatchQueue.main.async {
            guard self.trashPhase == .cleaning else { return }
            if value <= 0.5 {
                self.delegate?.scanProgressInfo(value * 2, scanPath: nil)
            } else {
                self.delegate?.cleanProgressInfo((value - 0.5) * 2)
            }
        }
    }

    @objc nonisolated private func onCleanResult(_ note: Notification) {
        let size = (note.userInfo?["size"] as? NSNumber)?.uint64Value ?? 0
        DispatchQueue.main.async {
            self.cleanTimeout?.cancel()
            self.lastCleanTime = Date().timeIntervalSince1970
            self.trashSize = 0
            self.trashPhase = .scanEnd
            self.delegate?.cleanDidEnd(size)
        }
    }

    @objc nonisolated private func onReceiveKoiXCleanerTrashClean(_ note: Notification) {
        DispatchQueue.main.async {
            self.trashSize = 0
            self.lastCleanTime = Date().timeIntervalSince1970
            self.delegate?.changeTrashViewState()
        }
    }

    /// -1 = not scanned yet; shown as clean for 10 minutes after a clean.
    func getTrashSize() -> Int {
        if Date().timeIntervalSince1970 - lastCleanTime < 10 * 60 { return 0 }
        return trashSize
    }
}

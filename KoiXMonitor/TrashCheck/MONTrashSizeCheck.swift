// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import CoreServices

/// Port of the monitor's trashSizeCheck() + TrashCheckMonitor.isTrashItemsChanged.
///
/// The original ran from a launchd agent watching ~/.Trash ("trashChanged" argument) and posted
/// NOTIFICATION_TRASH_SIZE_OVER_THRESHOLD to the running monitor. Here an FSEvents stream on
/// ~/.Trash runs the same check inside the monitor and shows the window directly.
///
/// `stream` / `onOverThreshold` are set on the main thread, the checks run on `queue`.
final class MONTrashSizeWatch: @unchecked Sendable {
    static let shared = MONTrashSizeWatch()

    private let queue = DispatchQueue(label: "org.koix.cleaner.monitor.trashSizeCheck")
    private var stream: FSEventStreamRef?
    var onOverThreshold: ((Double) -> Void)?

    private init() {}

    private static var trashPath: String { (NSHomeDirectory() as NSString).appendingPathComponent(".Trash") }

    func start() {
        guard stream == nil else { return }
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, _, _, _, _ in
            guard let info else { return }
            Unmanaged<MONTrashSizeWatch>.fromOpaque(info).takeUnretainedValue().trashSizeCheck()
        }
        guard let created = FSEventStreamCreate(kCFAllocatorDefault, callback, &context, [Self.trashPath] as CFArray,
                                                FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 1.0,
                                                FSEventStreamCreateFlags(kFSEventStreamCreateFlagNone)) else {
            NSLog("[KoiXMonitor] can't watch the Trash size")
            return
        }
        FSEventStreamSetDispatchQueue(created, queue)
        FSEventStreamStart(created)
        stream = created
        // Record the current count so a later "put back" isn't taken for a new item.
        queue.async { _ = self.isTrashItemsChanged() }
    }

    func stop() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }

    /// True when the Trash holds more items than at the last check (count stored in the main domain).
    private func isTrashItemsChanged() -> Bool {
        let old = KXSharedDefaults.integer(MONConst.oldTrashSize)
        let count = (try? FileManager.default.contentsOfDirectory(atPath: Self.trashPath))?.count ?? 0
        KXSharedDefaults.set(count, MONConst.oldTrashSize)
        return count > old
    }

    private func trashSizeCheck() {
        // Putting items back also fires: only check when something was added.
        guard isTrashItemsChanged() else { return }
        CFPreferencesAppSynchronize(KXConstants.mainBundleID as CFString)
        let enabledSet = KXSharedDefaults.object(KXPrefKey.enableTrashSizeWatch) != nil
        var watchStatus = 0
        if !enabledSet {
            watchStatus = MONConst.trashSizeWatchWhenOverSize
        } else if !KXSharedDefaults.bool(KXPrefKey.enableTrashSizeWatch) {
            return
        }
        if watchStatus == 0 {
            watchStatus = KXSharedDefaults.integer(MONConst.trashSizeWatchStatus, default: MONConst.trashSizeWatchWhenOverSize)
        }
        var threshold = 1024 // MB
        if watchStatus == MONConst.trashSizeWatchWhenDeleteFile {
            threshold = 0
        } else if KXSharedDefaults.object(MONConst.trashSizeWatchThreshold) != nil {
            threshold = KXSharedDefaults.integer(MONConst.trashSizeWatchThreshold)
        }

        var size: Double = 0
        let output = KXShellExcuteHelper.executeLaunchPath("/usr/bin/du", arguments: ["-sk", Self.trashPath]) ?? ""
        if let tab = output.firstIndex(of: "\t"), let kb = Double(output[..<tab].trimmingCharacters(in: .whitespaces)) {
            size = kb * 1024
        } else {
            size = Self.directorySize(Self.trashPath)
        }
        guard size >= Double(threshold) * 1024 * 1024 else { return }
        DispatchQueue.main.async { self.onOverThreshold?(size) }
    }

    private static func directorySize(_ path: String) -> Double {
        guard let enumerator = FileManager.default.enumerator(at: URL(fileURLWithPath: path),
                                                              includingPropertiesForKeys: [.totalFileAllocatedSizeKey]) else { return 0 }
        var total: Double = 0
        for case let url as URL in enumerator {
            total += Double((try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey]))?.totalFileAllocatedSize ?? 0)
        }
        return total
    }
}

/// Port of KXKeyWindow: a borderless window that can become key.
final class MONKeyWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

/// Port of KXTrashSizeCheckWindowController (xib rebuilt in code, 340 x 140, top-right corner):
/// "Trash is over X, empty it?" → cleaning progress → "The trash has been cleaned up".
final class MONTrashSizeCheckWindowController: NSWindowController, NSWindowDelegate {
    var trashSize: Double = 0

    private let needCleanView = NSView(frame: NSRect(x: 0, y: 0, width: 340, height: 140))
    private let cleaningView = NSView(frame: NSRect(x: 10, y: 0, width: 340, height: 140))
    private let cleanResultView = NSView(frame: NSRect(x: 0, y: 0, width: 340, height: 140))
    private let needCleanTipsFirst = NSTextField(labelWithString: "")
    private let needCleanTipsSecond = NSTextField(labelWithString: "")
    private let nextRemindButton = KXBorderButton(frame: NSRect(x: 177, y: 13, width: 80, height: 24))
    private let cleanButton = KXRectangleButton(frame: NSRect(x: 267, y: 13, width: 60, height: 24))
    private let progressTitle = NSTextField(labelWithString: "")
    private let progressView = KXProgressView(frame: NSRect(x: 82, y: 77, width: 233, height: 6))
    private let cancelButton = KXRectangleButton(frame: NSRect(x: 256, y: 13, width: 60, height: 24))
    private let cleanCompleteTips = NSTextField(labelWithString: "")
    private let completeBtn = KXRectangleButton(frame: NSRect(x: 267, y: 13, width: 60, height: 24))

    // Shared with the clean worker; the counts are guarded by countLock.
    private nonisolated(unsafe) var isCanceled = false
    private nonisolated(unsafe) var deleteCount = 0
    private nonisolated(unsafe) var totalCount = 0
    private let countLock = NSLock()
    private var timer: Timer?
    private var closeWork: DispatchWorkItem?

    init() {
        let window = MONKeyWindow(contentRect: NSRect(x: 196, y: 240, width: 340, height: 140),
                              styleMask: [.fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        buildViews()
        window.isMovableByWindowBackground = true
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)))
        window.backgroundColor = KXAppThemeHelper.getMainBgColor()
        window.isOpaque = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func titleLabel(_ field: NSTextField, size: CGFloat) {
        field.font = .menuFont(ofSize: size)
        field.textColor = KXAppThemeHelper.getTitleColor()
        field.lineBreakMode = .byClipping
    }

    private func icon(in container: NSView) -> NSImageView {
        let imageView = NSImageView()
        imageView.image = NSImage(named: "icon_koix_cleaner_window")
        imageView.imageScaling = .scaleProportionallyDown
        container.monAdd(imageView)
        MONActivate([
            imageView.widthAnchor.constraint(equalToConstant: 48),
            imageView.heightAnchor.constraint(equalToConstant: 48),
            imageView.topAnchor.constraint(equalTo: container.topAnchor, constant: 26),
            imageView.leftAnchor.constraint(equalTo: container.leftAnchor, constant: 24),
        ])
        return imageView
    }

    private func buildViews() {
        guard let contentView = window?.contentView else { return }
        for view in [needCleanView, cleanResultView, cleaningView] {
            view.autoresizingMask = [.maxXMargin, .minYMargin]
            contentView.addSubview(view)
        }

        // Need clean.
        let icon1 = icon(in: needCleanView)
        titleLabel(needCleanTipsFirst, size: 14)
        needCleanTipsSecond.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        needCleanTipsSecond.textColor = KXAppThemeHelper.getTitleColor()
        needCleanTipsSecond.lineBreakMode = .byClipping
        needCleanView.monAdd(needCleanTipsFirst)
        needCleanView.monAdd(needCleanTipsSecond)
        cleanButton.target = self
        cleanButton.action = #selector(cleanAction(_:))
        nextRemindButton.target = self
        nextRemindButton.action = #selector(nextRemindAction(_:))
        needCleanView.monAdd(cleanButton)
        needCleanView.monAdd(nextRemindButton)
        MONActivate([
            needCleanTipsFirst.leftAnchor.constraint(equalTo: icon1.rightAnchor, constant: 10),
            needCleanTipsFirst.topAnchor.constraint(equalTo: needCleanView.topAnchor, constant: 30),
            needCleanTipsSecond.leftAnchor.constraint(equalTo: icon1.rightAnchor, constant: 10),
            needCleanTipsSecond.topAnchor.constraint(equalTo: needCleanTipsFirst.bottomAnchor, constant: 3),
            cleanButton.widthAnchor.constraint(equalToConstant: 60),
            cleanButton.heightAnchor.constraint(equalToConstant: 24),
            cleanButton.rightAnchor.constraint(equalTo: needCleanView.rightAnchor, constant: -13),
            cleanButton.bottomAnchor.constraint(equalTo: needCleanView.bottomAnchor, constant: -13),
            nextRemindButton.widthAnchor.constraint(equalToConstant: 80),
            nextRemindButton.heightAnchor.constraint(equalToConstant: 24),
            nextRemindButton.bottomAnchor.constraint(equalTo: needCleanView.bottomAnchor, constant: -13),
            cleanButton.leftAnchor.constraint(equalTo: nextRemindButton.rightAnchor, constant: 10),
        ])

        // Result.
        cleanResultView.isHidden = true
        let icon2 = icon(in: cleanResultView)
        titleLabel(cleanCompleteTips, size: 14)
        cleanResultView.monAdd(cleanCompleteTips)
        completeBtn.target = self
        completeBtn.action = #selector(completeAction(_:))
        cleanResultView.monAdd(completeBtn)
        MONActivate([
            cleanCompleteTips.leftAnchor.constraint(equalTo: icon2.rightAnchor, constant: 10),
            cleanCompleteTips.centerYAnchor.constraint(equalTo: icon2.centerYAnchor),
            completeBtn.widthAnchor.constraint(equalToConstant: 60),
            completeBtn.heightAnchor.constraint(equalToConstant: 24),
            completeBtn.bottomAnchor.constraint(equalTo: cleanResultView.bottomAnchor, constant: -13),
            completeBtn.rightAnchor.constraint(equalTo: cleanResultView.rightAnchor, constant: -13),
        ])

        // Cleaning.
        let icon3 = icon(in: cleaningView)
        titleLabel(progressTitle, size: 14)
        cleaningView.monAdd(progressTitle)
        cancelButton.target = self
        cancelButton.action = #selector(cancelCleanAction(_:))
        cleaningView.monAdd(cancelButton)
        cleaningView.monAdd(progressView)
        MONActivate([
            progressTitle.leftAnchor.constraint(equalTo: icon3.rightAnchor, constant: 10),
            progressTitle.topAnchor.constraint(equalTo: cleaningView.topAnchor, constant: 30),
            cancelButton.widthAnchor.constraint(equalToConstant: 60),
            cancelButton.heightAnchor.constraint(equalToConstant: 24),
            cancelButton.rightAnchor.constraint(equalTo: cleaningView.rightAnchor, constant: -24),
            cancelButton.bottomAnchor.constraint(equalTo: cleaningView.bottomAnchor, constant: -13),
            progressView.heightAnchor.constraint(equalToConstant: 6),
            progressView.topAnchor.constraint(equalTo: progressTitle.bottomAnchor, constant: 10),
            progressView.rightAnchor.constraint(equalTo: cleaningView.rightAnchor, constant: -25),
            progressView.leftAnchor.constraint(equalTo: icon3.rightAnchor, constant: 10),
        ])
    }

    func show() {
        guard let window else { return }
        if let frameView = window.contentView?.superview {
            frameView.wantsLayer = true
            frameView.layer?.cornerRadius = KXCommonHelper.isMacOS11() ? 10 : 5
        }
        resetContentView()
        needCleanView.isHidden = false
        initView()
        if window.isVisible {
            closeWork?.cancel()
            return
        }
        guard let screen = NSScreen.main else { return }
        var frame = NSRect(origin: .zero, size: needCleanView.frame.size)
        frame.origin.x = screen.visibleFrame.maxX - frame.width - 20
        frame.origin.y = screen.visibleFrame.maxY - frame.height - 20
        window.alphaValue = 0
        window.setFrame(frame, display: true)
        window.makeKeyAndOrderFront(nil)
        window.animator().alphaValue = 1
    }

    private func resetContentView() {
        needCleanView.isHidden = true
        cleaningView.isHidden = true
        cleanResultView.isHidden = true
    }

    private func initView() {
        CFPreferencesAppSynchronize(KXConstants.mainBundleID as CFString)
        let watchStatus = KXSharedDefaults.integer(MONConst.trashSizeWatchStatus)
        let sizeString: String
        let format: String
        if watchStatus == MONConst.trashSizeWatchWhenOverSize || watchStatus == 0 {
            var threshold = KXSharedDefaults.integer(MONConst.trashSizeWatchThreshold)
            if threshold == 0 { threshold = 1024 }
            sizeString = threshold == 1024 ? "1 GB" : threshold == 2048 ? "2 GB" : "500 MB"
            format = MONL("废纸篓垃圾已超过 %@")
        } else {
            sizeString = String.stringFromDiskSize(UInt64(max(0, trashSize)))
            format = MONL("废纸篓垃圾已占用 %@")
        }
        let source = String(format: format, sizeString)
        let attributed = NSMutableAttributedString(string: source, attributes: [
            .font: NSFont.systemFont(ofSize: 12), .foregroundColor: KXAppThemeHelper.getTitleColor(),
        ])
        attributed.addAttribute(.foregroundColor, value: NSColor(hex: 0x64DFA7), range: (source as NSString).range(of: sizeString))
        needCleanTipsSecond.attributedStringValue = attributed
        needCleanTipsFirst.stringValue = MONL("是否清空废纸篓？")
        nextRemindButton.title = MONL("暂不清理")
        cleanButton.title = MONL("清空")
        progressTitle.stringValue = MONL("正在清理，请稍候...")
        cancelButton.title = MONL("取消")
        cleanCompleteTips.stringValue = MONL("已清空废纸篓")
        completeBtn.title = MONL("完成")
    }

    // MARK: actions

    @objc private func cleanAction(_ sender: Any?) {
        UserDefaults.standard.set(0.0, forKey: MONConst.trashSizeNextRemindTime)
        if KXFullDiskAccessManager.getFullDiskAuthorationStatus() != .authorized {
            openFullDiskAccessSettingGuidePage()
            return
        }
        resetContentView()
        cleaningView.isHidden = false
        progressView.maxValue = 1
        progressView.value = 0
        startClean()
    }

    /// Empties ~/.Trash (permanent, as the original), with the admin prompt for items the user
    /// can't remove.
    private func startClean() {
        isCanceled = false
        let trashPath = (NSHomeDirectory() as NSString).appendingPathComponent(".Trash")
        DispatchQueue.global(qos: .default).async {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: trashPath)) ?? []
            self.setCounts(delete: 0, total: names.count)
            DispatchQueue.main.async { self.startTimer() }
            var failed: [String] = []
            for name in names {
                guard !name.isEmpty, !name.contains("/"), name != ".", name != ".." else { continue }
                let path = (trashPath as NSString).appendingPathComponent(name)
                do {
                    try FileManager.default.removeItem(atPath: path)
                } catch {
                    NSLog("[KoiXMonitor] empty trash: %@", error.localizedDescription)
                    failed.append(path)
                }
                self.incrementDeleteCount()
                if self.isCanceled {
                    self.setCounts(delete: names.count, total: names.count)
                    return
                }
            }
            if !failed.isEmpty { _ = KXPrivileged.removeItems(failed) }
        }
    }

    private nonisolated func setCounts(delete: Int, total: Int) {
        countLock.lock()
        deleteCount = delete
        totalCount = total
        countLock.unlock()
    }

    private nonisolated func incrementDeleteCount() {
        countLock.lock()
        deleteCount += 1
        countLock.unlock()
    }

    private func startTimer() {
        timer?.invalidate()
        let timer = Timer(timeInterval: 0.3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateProgress() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func updateProgress() {
        countLock.lock()
        let done = deleteCount, total = totalCount
        countLock.unlock()
        progressView.value = total > 0 ? Float(done) / Float(total) : 1
        guard done >= total else { return }
        resetContentView()
        cleanResultView.isHidden = false
        let work = DispatchWorkItem { [weak self] in self?.window?.close() }
        closeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
        timer?.invalidate()
        timer = nil
    }

    @objc private func nextRemindAction(_ sender: Any?) {
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: MONConst.trashSizeNextRemindTime)
        window?.close()
    }

    @objc private func cancelCleanAction(_ sender: Any?) {
        isCanceled = true
        window?.close()
    }

    @objc private func completeAction(_ sender: Any?) {
        window?.close()
    }

    private func openFullDiskAccessSettingGuidePage() {
        let controller = GetFullAccessWndController.shareInstance()
        if let screen = NSScreen.main {
            controller.setParaentCenterPos(CGPoint(x: screen.frame.midX, y: screen.frame.midY), suceessSeting: nil)
        }
        NSApp.activate(ignoringOtherApps: true)
        controller.window?.makeKeyAndOrderFront(nil)
    }
}

// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

// Port of KXScanViewController (KoiX status page).

/// Port of FileCheckCanRemove(): existing, deletable, and writable when a folder.
func PCFileCheckCanRemove(_ path: String) -> Bool {
    let fm = FileManager.default
    var isDir: ObjCBool = false
    guard fm.fileExists(atPath: path, isDirectory: &isDir) else { return false }
    if isDir.boolValue && !fm.isWritableFile(atPath: path) { return false }
    return fm.isDeletableFile(atPath: path)
}

final class PCScanViewController: PCBaseViewController {
    private static let collectionPathsProgressTimeInterval: TimeInterval = 0.3
    /// Start of external volume paths.
    private static let externalStoragePathPrefix = "/volumes"

    private var picView: NSImageView!
    private var scanningTitleTextField: NSTextField!
    private var currentPath: NSTextField!
    private var progressIndicator: KXProgressView!
    private var cancelBtn: KXBorderButton!
    private var imageGroupCompare: PCImageGroupCompare?
    private var collectionPathsProgressTimer: Timer?
    private var timerCount = 0
    private var finished = false

    override func viewDidLoad() {
        super.viewDidLoad()
        picView = NSImageView(frame: NSRect(x: 300, y: 200, width: 180, height: 180))
        picView.imageScaling = .scaleProportionallyDown
        picView.image = NSImage(named: "main_logo")
        picView.autoresizingMask = [.maxXMargin, .minYMargin]
        view.addSubview(picView)

        scanningTitleTextField = PCLabel(NSRect(x: 262, y: 123, width: 267, height: 45), "",
                                         font: .systemFont(ofSize: 32), color: NSColor(hex: 0x333333), alignment: .center)
        view.addSubview(scanningTitleTextField)

        progressIndicator = KXProgressView(frame: NSRect(x: 240, y: 80, width: 300, height: 5))
        progressIndicator.autoresizingMask = [.maxXMargin, .minYMargin]
        view.addSubview(progressIndicator)

        cancelBtn = KXBorderButton(frame: NSRect(x: 545, y: 134, width: 50, height: 23))
        cancelBtn.font = NSFontHelper.getLightSystemFont(12)
        cancelBtn.target = self
        cancelBtn.action = #selector(actionCancel(_:))
        view.addSubview(cancelBtn)

        currentPath = PCLabel(NSRect(x: 165, y: 98, width: 460, height: 17), "",
                              font: NSFontHelper.getLightSystemFont(12), color: NSColor(hex: 0x7E7E7E), alignment: .center)
        currentPath.placeholderString = PCL("KXScanViewController_initViewText_currentPath_2")
        view.addSubview(currentPath)

        initViewText()
        setupViews()
        KXToolUI.status(in: view, title: KXLocalized("相似照片", "Similar Photos"))
        timerCount = 0
        let timer = Timer(timeInterval: Self.collectionPathsProgressTimeInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.timerAction() }
        }
        RunLoop.current.add(timer, forMode: .common)
        collectionPathsProgressTimer = timer
        timer.fire()

        currentPath.lineBreakMode = .byTruncatingMiddle
        progressIndicator.value = 0
        progressIndicator.borderColor = .clear
    }

    private func initViewText() {
        scanningTitleTextField.stringValue = PCL("KXScanViewController_initViewText_scanningTitleTextField_1")
        KXAppThemeHelper.setTitleColorForTextField(scanningTitleTextField)
        currentPath.stringValue = PCL("KXScanViewController_initViewText_currentPath_2")
        cancelBtn.setTitle(PCL("KXScanViewController_initViewText_cancelBtn_1"), withColor: NSColor(hex: 0x94979B))
        cancelBtn.focusRingType = .none
    }

    /// Title 36 pt under the picture, centred; the cancel button 20 pt to its right.
    private func setupViews() {
        scanningTitleTextField.translatesAutoresizingMaskIntoConstraints = false
        cancelBtn.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            scanningTitleTextField.topAnchor.constraint(equalTo: picView.bottomAnchor, constant: 36),
            scanningTitleTextField.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            cancelBtn.leadingAnchor.constraint(equalTo: scanningTitleTextField.trailingAnchor, constant: 20),
            cancelBtn.centerYAnchor.constraint(equalTo: scanningTitleTextField.centerYAnchor, constant: 3),
            cancelBtn.widthAnchor.constraint(equalToConstant: 50),
            cancelBtn.heightAnchor.constraint(equalToConstant: 23),
        ])
    }

    /// "Searching for the path" with 1-3 animated dots.
    private func timerAction() {
        timerCount += 1
        var description = PCL("KXScanViewController_timerAction_descriptionString _1")
        let leftTimerCount = 3 - timerCount % 3
        for _ in 0...(timerCount % 3) { description += "." }
        for _ in 0...leftTimerCount { description += " " }
        currentPath.stringValue = description
    }

    /// Port of -cancelAction (SimilatorImageScanCancel, sent when the window closes).
    func cancelAction() {
        finished = true
        collectionPathsProgressTimer?.invalidate()
        collectionPathsProgressTimer = nil
        imageGroupCompare?.cancelScan()
    }

    private func updateProgress(_ value: Float) {
        KXMain { [weak self] in
            guard let self, !self.finished else { return }
            if self.progressIndicator.actionEnd || value >= 1 {
                self.progressIndicator.value = value > 1 ? 1 : value
            }
        }
    }

    private func updateScanPath(_ path: String) {
        KXMain { [weak self] in
            guard let self, !self.finished else { return }
            if let timer = self.collectionPathsProgressTimer {
                timer.invalidate()
                self.collectionPathsProgressTimer = nil
                self.currentPath.frame = NSRect(x: 228, y: 99, width: 324, height: 17)
                self.currentPath.alignment = .center
            }
            self.currentPath.stringValue = path
        }
    }

    func scan(_ scanPaths: [String]) {
        let compare = PCImageGroupCompare()
        compare.onProgress = { [weak self] in self?.updateProgress($0) }
        compare.onScanPath = { [weak self] in self?.updateScanPath($0) }
        compare.onResult = { [weak self] result in
            KXMain { self?.onScanResult(result) }
        }
        imageGroupCompare = compare
        DispatchQueue.global().async {
            compare.photoCompare(withPathArray: scanPaths)
        }
    }

    private func onScanResult(_ result: [[String: Any]]) {
        guard !finished else { return }
        showResultView(result, withCancelAction: false)
    }

    /// Builds the groups and opens the result (or "no similar photos") page.
    private func showResultView(_ result: [[String: Any]], withCancelAction isClickCancelAction: Bool) {
        finished = true
        collectionPathsProgressTimer?.invalidate()
        collectionPathsProgressTimer = nil
        var groupResult: [PCSimilarPhotoGroup] = []
        let fm = FileManager.default
        for dic in result {
            let group = PCSimilarPhotoGroup()
            group.groupName = dic[PCKey.sectionHeader] as? String
            let preferPath = dic[PCKey.preferPath] as? String
            var paths: [String] = []
            if let sourcePath = dic[PCKey.sourcePath] as? String, !sourcePath.isEmpty { paths.append(sourcePath) }
            for child in (dic[PCKey.children] as? [[String: Any]]) ?? [] {
                if let target = child[PCKey.targetPath] as? String { paths.append(target) }
            }
            for path in paths {
                guard fm.fileExists(atPath: path) else { continue }
                let item = PCPhotoItem()
                item.path = path
                item.imageSize = fileSize(atPath: path)
                if !PCFileCheckCanRemove(path) {
                    // Read only.
                    item.isPrefer = false
                    item.isSelected = false
                    item.canRemove = false
                    item.externalStorage = path.lowercased().hasPrefix(Self.externalStoragePathPrefix)
                } else {
                    item.isPrefer = path == preferPath
                    item.isSelected = path != preferPath
                    item.canRemove = true
                }
                group.items.append(item)
            }
            if !group.items.isEmpty { groupResult.append(group) }
        }

        if groupResult.isEmpty {
            let key = isClickCancelAction ? "KXScanViewController_showResultView_1553065843_1" : "KXScanViewController_showResultView_1553065843_2"
            photoWindowController?.showNoSimilarPhotoViewController(PCL(key))
            return
        }
        // Newest day first (the header is "yyyy年MM月dd日" or "yyyy-MM-dd").
        func dayValue(_ group: PCSimilarPhotoGroup) -> Int {
            var name = group.groupName ?? ""
            if KXLanguage.isChinese {
                for mark in ["年", "月", "日"] { name = name.replacingOccurrences(of: mark, with: "") }
            } else {
                name = name.replacingOccurrences(of: "-", with: "")
            }
            return Int((name as NSString).intValue)
        }
        let sorted = groupResult.enumerated().sorted { a, b in
            let va = dayValue(a.element), vb = dayValue(b.element)
            return va != vb ? va > vb : a.offset < b.offset
        }.map { $0.element }
        imageGroupCompare?.cancelScan()
        imageGroupCompare = nil
        photoWindowController?.showResultView(sorted)
    }

    private func fileSize(atPath path: String) -> Int64 {
        guard let attr = try? FileManager.default.attributesOfItem(atPath: path) else { return 0 }
        return (attr[.size] as? NSNumber)?.int64Value ?? 0
    }

    @objc private func actionCancel(_ sender: Any?) {
        let partial = imageGroupCompare?.resultData ?? []
        imageGroupCompare?.cancelScan()
        showResultView(partial, withCancelAction: true)
        imageGroupCompare = nil
    }
}

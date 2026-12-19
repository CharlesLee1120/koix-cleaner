// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Root view that forwards folder drops to its controller (port of
/// NSView+APForwardDraggingDestination as used by the select page).
final class DFDropView: NSView {
    weak var dropTarget: (NSObject & NSDraggingDestination)?

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        dropTarget?.draggingEntered?(sender) ?? []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        dropTarget?.draggingExited?(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        dropTarget?.performDragOperation?(sender) ?? false
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        dropTarget?.draggingEnded?(sender)
    }
}

/// Port of KXDuplicateSelectFoldersViewController: KoiX start page with the folder picker,
/// drag & drop of folders and the start button.
final class DFSelectFoldersViewController: DFBaseViewController, DFFolderSelectorDelegate, NSDraggingDestination {
    private var startScanBtn: NSButton!
    private let pathSelectViewController = DFPathSelectViewController()
    private let dragShadowView = NSView()
    private let dragShadowLayer = CAShapeLayer()

    override func loadView() {
        let view = DFDropView(frame: NSRect(x: 0, y: 0, width: 780, height: 482))
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.white.cgColor
        view.dropTarget = self
        self.view = view
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        initView()
    }

    private func initView() {
        pathSelectViewController.sourceType = 2
        pathSelectViewController.delegate = self
        addChild(pathSelectViewController)
        startScanBtn = KXViewHelper.createNormalGreenButton(15, title: KXLocalized("开始扫描", "Start scan"))
        startScanBtn.isEnabled = false
        startScanBtn.target = self
        startScanBtn.action = #selector(startScan)
        KXToolUI.launch(in: view, title: KXLocalized("重复文件", "Duplicate Files"),
                        headline: KXLocalized("找出内容相同的文件", "Find duplicate files"),
                        description: KXLocalized("添加要比对的文件夹，扫描后可智能选择多余的副本。",
                                                 "Compare folders and automatically select extra copies after scanning."),
                        button: startScanBtn, picker: pathSelectViewController.view, scopes: [])
        initShadowView()
    }

    private func initShadowView() {
        dragShadowView.wantsLayer = true
        view.registerForDraggedTypes([.fileURL, NSPasteboard.PasteboardType("NSFilenamesPboardType")])
        dragShadowView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(dragShadowView)
        dragShadowView.isHidden = true
        NSLayoutConstraint.activate([
            dragShadowView.topAnchor.constraint(equalTo: view.topAnchor, constant: 28),
            dragShadowView.leftAnchor.constraint(equalTo: view.leftAnchor, constant: 28),
            dragShadowView.rightAnchor.constraint(equalTo: view.rightAnchor, constant: -28),
            dragShadowView.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -28),
        ])

        let imageView = NSImageView()
        imageView.image = NSImage(named: "add_folder_drag_view_btn_bg")
        imageView.translatesAutoresizingMaskIntoConstraints = false
        dragShadowView.addSubview(imageView)
        let textField = KXViewHelper.createNormalLabel(12, fontColor: .white, fonttype: .light)
        textField.stringValue = KXL("add_folder_drag_folder_tips", "Duplicate")
        textField.translatesAutoresizingMaskIntoConstraints = false
        dragShadowView.addSubview(textField)
        NSLayoutConstraint.activate([
            imageView.bottomAnchor.constraint(equalTo: dragShadowView.bottomAnchor, constant: -30),
            imageView.centerXAnchor.constraint(equalTo: dragShadowView.centerXAnchor),
            textField.centerYAnchor.constraint(equalTo: imageView.centerYAnchor),
            textField.centerXAnchor.constraint(equalTo: dragShadowView.centerXAnchor),
        ])
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        // Dashed border and tinted background of the drop zone.
        dragShadowLayer.strokeColor = NSColor(hex: 0x027BFF).cgColor
        dragShadowLayer.path = CGPath(rect: dragShadowView.bounds, transform: nil)
        dragShadowLayer.frame = dragShadowView.bounds
        dragShadowLayer.lineWidth = 1
        dragShadowLayer.cornerRadius = 10
        dragShadowLayer.lineCap = .round
        dragShadowLayer.lineDashPattern = [10, 10]
        dragShadowLayer.fillColor = KXAppThemeHelper.getDragShadowViewBgColor().cgColor
        if dragShadowLayer.superlayer == nil {
            dragShadowView.layer?.insertSublayer(dragShadowLayer, at: 0)
        }
    }

    // MARK: drag & drop

    func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        dragShadowView.isHidden = false
        return .copy
    }

    func draggingExited(_ sender: NSDraggingInfo?) {
        dragShadowView.isHidden = true
    }

    func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        dragShadowView.isHidden = true
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                                         options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        let files = urls.map { $0.path }
        return pathSelectViewController.addFilePath(files)
    }

    func draggingEnded(_ sender: NSDraggingInfo) {
        dragShadowView.isHidden = true
    }

    // MARK: actions

    @objc private func startScan() {
        let choosePaths = pathSelectViewController.getChoosePaths()
        if choosePaths.isEmpty { return }
        let scanController = DFScanViewController()
        scanController.pathArray = choosePaths
        scanController.itemManager = dfWindowController?.itemManager
        dfWindowController?.setContentController(scanController)
    }

    // MARK: DFFolderSelectorDelegate

    func duplicateChoosePathChanged(_ path: String, isRemove remove: Bool) {
        startScanBtn.isEnabled = !pathSelectViewController.getChoosePaths().isEmpty
    }

    /// Keeps existing folders (not .app bundles); refuses everything when a protected
    /// system location is among them.
    func duplicateViewAllowFilePaths(_ filePaths: [String]) -> [String]? {
        var retArray: [String] = []
        let protectPaths = DFFileScanManager.systemProtectPath()
        for original in filePaths {
            var path = original
            // macOS 10.15+: the data volume may also appear under /System/Volumes/Data.
            let dataSystemPath = "/System/Volumes/Data"
            if path.hasPrefix(dataSystemPath) {
                path = String(path.dropFirst(dataSystemPath.count))
            }
            guard FileManager.default.fileExists(atPath: path) else {
                NSLog("%@ path not exist: %@", #function, path)
                continue
            }
            // iCloud Drive maps to its container (~/Library/Mobile Documents).
            if KXiCloudPathHelper.isICloudPath(path) {
                path = KXiCloudPathHelper.getICloudContainerPath()
            }
            for protectPath in protectPaths where path.hasPrefix(protectPath) && !KXiCloudPathHelper.isICloudSubPath(path) {
                NSLog("Duplicate: protected system location selected")
                return nil
            }
            let isPackage = (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.isPackageKey]))?.isPackage ?? false
            if isPackage && (path as NSString).lastPathComponent.hasSuffix(".app") {
                continue
            }
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue {
                retArray.append(path)
            }
        }
        return retArray
    }

    func removeAllChoosePath() {
        startScanBtn.isEnabled = false
    }

    func addFolderAction() {}

    func cancelAddAction() {}
}

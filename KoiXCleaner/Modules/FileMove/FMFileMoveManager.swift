// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of KXFileMoveMangerDelegate (all methods optional). Called on the manager's queue.
protocol FMFileMoveManagerDelegate: AnyObject {
    // scanning
    func fileMoveManagerScan(_ path: String?, size: Int64)
    func fileMoveManagerScanFinished()
    // moving
    func fileMoveManager(_ manager: FMFileMoveManager, startMovingAppCategoryType type: FMAppCategoryItemType)
    func fileMoveManager(_ manager: FMFileMoveManager, didFinishMovingAppCategoryType type: FMAppCategoryItemType,
                         appMoveFailedFileSize: Int64)
    func fileMoveManager(_ manager: FMFileMoveManager, updateMovedFileSize movedFileSize: Int64, totalFileSize: Int64)
    func fileMoveManager(_ manager: FMFileMoveManager, movingFileName fileName: String, filePath: String,
                         fileSize: Int64, appCategoryType type: FMAppCategoryItemType)
    func fileMoveManager(_ manager: FMFileMoveManager, didFinishMovingSuccessfully isSucceed: Bool)
}

extension FMFileMoveManagerDelegate {
    func fileMoveManagerScan(_ path: String?, size: Int64) {}
    func fileMoveManagerScanFinished() {}
    func fileMoveManager(_ manager: FMFileMoveManager, startMovingAppCategoryType type: FMAppCategoryItemType) {}
    func fileMoveManager(_ manager: FMFileMoveManager, didFinishMovingAppCategoryType type: FMAppCategoryItemType,
                         appMoveFailedFileSize: Int64) {}
    func fileMoveManager(_ manager: FMFileMoveManager, updateMovedFileSize movedFileSize: Int64, totalFileSize: Int64) {}
    func fileMoveManager(_ manager: FMFileMoveManager, movingFileName fileName: String, filePath: String,
                         fileSize: Int64, appCategoryType type: FMAppCategoryItemType) {}
    func fileMoveManager(_ manager: FMFileMoveManager, didFinishMovingSuccessfully isSucceed: Bool) {}
}

/// Port of KXFileMoveManger: scans the chat apps' media folders and moves the selected ones.
/// `@unchecked Sendable`: scans and moves run on the serial `queue`; the scanner list is guarded by `scanLock`.
final class FMFileMoveManager: FMWeChatScanDelegate, FMWorkWeChatScanDelegate, FMQQScanDelegate, @unchecked Sendable {
    static let shareInstance = FMFileMoveManager()

    private static let kbLevel = 1_000_000.0
    private static let mbLevel = 1_000_000_000.0

    weak var delegate: FMFileMoveManagerDelegate?

    private(set) var appArr: [FMAppCategoryItem] = []
    private(set) var selectedFileSize: Int64 = 0
    /// Export target and its kind.
    private(set) var targetPathType: FMTargetPathType = .unknown
    private(set) var targetPath: String?

    /// Moved size = succeeded + failed (excluding sources that vanished, whose size is unknown).
    private(set) var movedFileSize: Int64 = 0
    /// Size that failed to move (excluding sources that vanished).
    private(set) var moveFailedFileSize: Int64 = 0

    private var isMoving = false
    private var isMoveFailed = false
    private let queue = DispatchQueue(label: "org.koix.cleaner.fileMoveManager")
    private let scanLock = NSLock()
    private var scanningList: [FMBaseScan] = []

    private init() {
        resetData()
    }

    private func resetData() {
        scanLock.lock()
        scanningList = []
        scanLock.unlock()
        appArr = [FMAppCategoryItem(type: .weChat), FMAppCategoryItem(type: .weCom), FMAppCategoryItem(type: .qq)]
        delegate = nil
        selectedFileSize = 0
        movedFileSize = 0
        moveFailedFileSize = 0
        targetPath = nil
        targetPathType = .unknown
        isMoveFailed = false
        isMoving = false
    }

    func stopScan() {
        // Cancel the running scanners right away (the original only flagged them once the
        // serial queue got to this block, i.e. after the scan had finished).
        scanLock.lock()
        scanningList.forEach { $0.cancel = true }
        scanLock.unlock()
        queue.async {
            self.scanLock.lock()
            self.scanningList.forEach { $0.cancel = true }
            self.scanLock.unlock()
            self.resetData()
        }
    }

    func startScan() {
        queue.async { self.doStartScan() }
    }

    private func doStartScan() {
        let weChatScan = FMWeChatScan()
        weChatScan.delegate = self
        let workWeChatScan = FMWorkWeChatScan()
        workWeChatScan.delegate = self
        let qqScan = FMQQScan()
        qqScan.delegate = self
        scanLock.lock()
        scanningList += [weChatScan, workWeChatScan, qqScan]
        scanLock.unlock()

        weChatScan.startScanWeChat()       // WeChat
        workWeChatScan.startScanWorkWeChat() // WeCom
        qqScan.startScanQQ()               // QQ

        // sizes, largest first
        for item in appArr {
            for fileCategory in item.fileCategoryItems {
                item.fileSize += fileCategory.fileSize
                fileCategory.subItems = fileCategory.subItems.sorted { $0.fileSize > $1.fileSize }
            }
        }
        appArr = appArr.sorted { $0.fileSize > $1.fileSize }
        caculateSize()
        delegate?.fileMoveManagerScanFinished()
    }

    @discardableResult
    func caculateSize() -> Int64 {
        var size: Int64 = 0
        for item in appArr {
            for fileCategory in item.fileCategoryItems {
                for result in fileCategory.subItems where result.selecteState == .on {
                    size += result.fileSize
                }
            }
        }
        selectedFileSize = size
        return size
    }

    func sizeNumChangeToStr(_ num: Int64) -> String {
        let value = Double(num)
        if num < 0 {
            return "0KB"
        } else if value < Self.kbLevel {
            return String(format: "%0.1fKB", Float(value / 1000.0))
        } else if value < Self.mbLevel {
            return String(format: "%0.1fMB", Float(value / Self.kbLevel))
        }
        return String(format: "%0.1fGB", Float(value / Self.mbLevel))
    }

    // MARK: - Scan delegates

    func weChatScan(type: FMScanType, resultItem item: FMResultItem) {
        addFileItemToCategory(item, type: type, appCategory: appArr[0])
        delegate?.fileMoveManagerScan(item.path, size: item.fileSize)
    }

    func workWeChatScan(type: FMScanType, resultItem item: FMResultItem) {
        addFileItemToCategory(item, type: type, appCategory: appArr[1])
        delegate?.fileMoveManagerScan(item.path, size: item.fileSize)
    }

    func qqScan(type: FMScanType, resultItem item: FMResultItem) {
        addFileItemToCategory(item, type: type, appCategory: appArr[2])
        delegate?.fileMoveManagerScan(item.originPath, size: item.fileSize)
    }

    private func addFileItemToCategory(_ item: FMResultItem, type: FMScanType, appCategory: FMAppCategoryItem) {
        // Result items are On (older than 90 days) or Off, never mixed.
        let isSelected = item.selecteState == .on
        let categoryIndex: FMFileCategoryItemType
        switch type {
        case .file: categoryIndex = isSelected ? .file90Before : .file90
        case .image: categoryIndex = isSelected ? .image90Before : .image90
        case .video: categoryIndex = isSelected ? .video90Before : .video90
        }
        let index = categoryIndex.rawValue
        guard index < appCategory.subItems.count else { return }
        let fileCategory = appCategory.subItems[index]
        fileCategory.subItems.append(item)
        fileCategory.fileSize += item.fileSize
    }

    // MARK: - Moving

    func didSelectedTargetPath(_ path: String, pathType: FMTargetPathType) {
        targetPath = path
        targetPathType = pathType
    }

    func startMoveFile() {
        queue.async {
            self.isMoving = true
            // targetPath == .../KoiX Cleaner_文件搬家/  →  .../KoiX Cleaner_文件搬家/2022-01-01(1)
            let base = ((self.targetPath ?? "") as NSString).appendingPathComponent(self.dateString())
            let target = FMFileHelper.legalFilePath(base)
            self.targetPath = target
            for appCategoryItem in self.appArr {
                self.delegate?.fileMoveManager(self, startMovingAppCategoryType: appCategoryItem.type)
                let toAppPath = (target as NSString).appendingPathComponent(self.pathComponent(for: appCategoryItem))
                for fileCategoryItem in appCategoryItem.fileCategoryItems {
                    let toFilePath = (toAppPath as NSString).appendingPathComponent(self.pathComponent(for: fileCategoryItem))
                    for resultItem in fileCategoryItem.resultItems {
                        if !self.isMoving { return }
                        if resultItem.selecteState == .on {
                            autoreleasepool {
                                self.moveAllFiles(fromFilePath: resultItem.availableFilePath(), toFilePath: toFilePath,
                                                  appCategoryItem: appCategoryItem, fileCategoryItem: fileCategoryItem,
                                                  resultItem: resultItem)
                            }
                        }
                    }
                }
                self.delegate?.fileMoveManager(self, didFinishMovingAppCategoryType: appCategoryItem.type,
                                               appMoveFailedFileSize: appCategoryItem.moveFailedFileSize)
            }
            self.delegate?.fileMoveManager(self, didFinishMovingSuccessfully: !self.isMoveFailed)
        }
    }

    func stopMoveFile() {
        isMoving = false
    }

    private func moveAllFiles(fromFilePath: String?, toFilePath: String, appCategoryItem: FMAppCategoryItem,
                              fileCategoryItem: FMFileCategoryItem, resultItem: FMResultItem) {
        guard let fromFilePath, !fromFilePath.isEmpty else { return }
        enumAllFiles(inFilePath: fromFilePath, level: enumPathLevel(for: appCategoryItem)) { fromPath, fileName, fileSize in
            guard self.isMoving else { return }
            let toPath = (toFilePath as NSString).appendingPathComponent(fileName)
            self.delegate?.fileMoveManager(self, movingFileName: fileName, filePath: fromPath, fileSize: fileSize,
                                           appCategoryType: resultItem.appType)
            var error: Error?
            FMFileHelper.defaultHelper.moveItem(atPath: fromPath, toPath: toPath, error: &error) { [weak self] moved in
                guard let self else { return }
                self.delegate?.fileMoveManager(self, updateMovedFileSize: self.movedFileSize + moved,
                                               totalFileSize: self.selectedFileSize)
            }
            if error != nil {
                self.moveFailedFileSize += fileSize
                appCategoryItem.moveFailedFileSize += fileSize
                fileCategoryItem.moveFailedFileSize += fileSize
                resultItem.moveFailedFileSize += fileSize

                self.isMoveFailed = true
                appCategoryItem.isMoveFailed = true
                fileCategoryItem.isMoveFailed = true
                resultItem.isMoveFailed = true
            }
            self.movedFileSize += fileSize
            self.delegate?.fileMoveManager(self, updateMovedFileSize: self.movedFileSize, totalFileSize: self.selectedFileSize)
        }
    }

    // MARK: - Helpers

    private func pathComponent(for item: FMAppCategoryItem) -> String {
        switch item.type {
        case .weChat: return "微信"
        case .weCom: return "企业微信"
        case .qq: return "QQ"
        }
    }

    private func pathComponent(for item: FMFileCategoryItem) -> String {
        switch item.type {
        case .image90Before, .image90: return "图片"
        case .file90Before, .file90: return "文件"
        case .video90Before, .video90: return "视频"
        }
    }

    private func enumPathLevel(for item: FMAppCategoryItem) -> Int {
        switch item.type {
        case .weChat: return 1 // Image/xx.jpg
        case .weCom: return 2  // 2022-02/somebody/xx.jpg
        case .qq: return 0     // xx.jpg
        }
    }

    private func dateString() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }

    /// Walks the files under `filePath`; folders are descended `level` levels (max 2).
    private func enumAllFiles(inFilePath filePath: String, level: Int, block: (String, String, Int64) -> Void) {
        let fileManager = FileManager.default
        var isDirectory = false
        _ = FMFileHelper.fileExists(atPath: filePath, isDirectory: &isDirectory)
        let name = (filePath as NSString).lastPathComponent
        if !isDirectory || level == 0 {
            block(filePath, name, FMFileHelper.size(forFilePath: filePath, isDirectory: isDirectory))
            return
        }
        let paths = (try? fileManager.contentsOfDirectory(atPath: filePath)) ?? []
        for path in paths {
            if !isMoving { return }
            let resultPath = (filePath as NSString).appendingPathComponent(path)
            _ = FMFileHelper.fileExists(atPath: resultPath, isDirectory: &isDirectory)
            if !isDirectory || level == 1 {
                block(resultPath, (resultPath as NSString).lastPathComponent,
                      FMFileHelper.size(forFilePath: resultPath, isDirectory: isDirectory))
            } else {
                // level == 2: one more level
                let subPaths = (try? fileManager.contentsOfDirectory(atPath: resultPath)) ?? []
                for subPath in subPaths {
                    let resultSubPath = (resultPath as NSString).appendingPathComponent(subPath)
                    _ = FMFileHelper.fileExists(atPath: resultSubPath, isDirectory: &isDirectory)
                    block(resultSubPath, (resultSubPath as NSString).lastPathComponent,
                          FMFileHelper.size(forFilePath: resultSubPath, isDirectory: isDirectory))
                }
            }
        }
    }
}

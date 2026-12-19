// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import Quartz
import QuickLookThumbnailing

/// Port of KXUICommon `KXFilePreviewView`: Quick Look preview of a file.
/// Uses `QLPreviewView` (compact style; plays video) up to macOS 15 and a 300×300
/// `QLThumbnailGenerator` thumbnail on macOS 26+, like the original.
class KXFilePreviewView: NSView {
    private var previewView: QLPreviewView?
    private var thumbnailImageView: NSImageView?
    // NSCache is thread-safe; the thumbnail callback fills it off the main thread.
    private nonisolated(unsafe) let previewCache = NSCache<NSString, NSImage>()
    private let thumbnailQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 2
        queue.name = "KXFilePreviewThumbnailQueue"
        return queue
    }()
    private(set) var currentFilePath: String?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupPreviewComponents()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupPreviewComponents()
    }

    deinit {
        thumbnailQueue.cancelAllOperations()
    }

    /// true: thumbnail API, false: QLPreviewView.
    func shouldUseModernThumbnailAPI() -> Bool {
        if #available(macOS 26.0, *) { return true }
        return false
    }

    private func setupPreviewComponents() {
        previewCache.countLimit = 50
        if shouldUseModernThumbnailAPI() {
            let imageView = NSImageView(frame: bounds)
            imageView.imageScaling = .scaleProportionallyUpOrDown
            imageView.imageAlignment = .alignCenter
            imageView.autoresizingMask = [.width, .height]
            addSubview(imageView)
            thumbnailImageView = imageView
        } else if let preview = QLPreviewView(frame: bounds, style: .compact) {
            preview.autoresizingMask = [.width, .height]
            addSubview(preview)
            previewView = preview
        }
    }

    func showPreviewForFilePath(_ filePath: String?) {
        guard let filePath, !filePath.isEmpty, FileManager.default.fileExists(atPath: filePath) else {
            clearPreview()
            return
        }
        currentFilePath = filePath
        if shouldUseModernThumbnailAPI() {
            generateThumbnail(filePath)
        } else {
            previewView?.previewItem = URL(fileURLWithPath: filePath) as NSURL
            previewView?.refreshPreviewItem()
        }
    }

    func clearPreview() {
        currentFilePath = nil
        if shouldUseModernThumbnailAPI() {
            thumbnailImageView?.image = nil
            thumbnailQueue.cancelAllOperations()
        } else {
            previewView?.previewItem = nil
        }
    }

    func cancelAllOperations() {
        if shouldUseModernThumbnailAPI() { thumbnailQueue.cancelAllOperations() }
    }

    private func generateThumbnail(_ filePath: String) {
        let fileURL = URL(fileURLWithPath: filePath)
        if let cached = previewCache.object(forKey: filePath as NSString) {
            thumbnailImageView?.image = cached
            return
        }
        thumbnailImageView?.image = NSImage(named: NSImage.refreshTemplateName)

        thumbnailQueue.addOperation { [weak self] in
            guard let self else { return }
            var stillCurrent = false
            DispatchQueue.main.sync { stillCurrent = self.currentFilePath == filePath }
            guard stillCurrent else { return }
            let request = QLThumbnailGenerator.Request(fileAt: fileURL, size: CGSize(width: 300, height: 300),
                                                       scale: 1, representationTypes: .all)
            QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] thumbnail, error in
                let image = thumbnail?.nsImage
                if let image { self?.previewCache.setObject(image, forKey: filePath as NSString) }
                if let error { NSLog("KXFilePreviewView: thumbnail failed - %@", error.localizedDescription) }
                DispatchQueue.main.async {
                    guard let self, self.currentFilePath == filePath else { return }
                    if let image {
                        self.thumbnailImageView?.image = image
                    } else {
                        self.thumbnailImageView?.image = NSWorkspace.shared.icon(forFile: fileURL.path)
                    }
                }
            }
        }
    }

    override func resizeSubviews(withOldSize oldSize: NSSize) {
        super.resizeSubviews(withOldSize: oldSize)
        thumbnailImageView?.frame = bounds
        previewView?.frame = bounds
    }
}

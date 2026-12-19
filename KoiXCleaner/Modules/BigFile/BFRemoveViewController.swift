// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of KXRemoveViewController (+ KXRemoveViewController.xib): moves the selected files to
/// the Trash and shows the "clean finished" page.
final class BFRemoveViewController: BFBaseViewController {
    private let table = "BigFile"
    private var removedSize: UInt64 = 0

    private var cleaningView: NSView!
    private var doneView: NSView!
    private var pathText: NSTextField!
    private var removedDescText: NSTextField!
    private var titleLabel: NSTextField!
    private var scanProgressView: KXProgressView!
    private var doneTitleTextView: NSTextField!
    private var doneBtn: KXRectangleButton!

    override func loadView() {
        let view = NSView(frame: NSRect(origin: .zero, size: KXToolPage.size))
        self.view = view
        // Both pages are laid out for the 780 × 482 window and centred in the tool in viewDidLoad.
        let native = NSRect(x: 0, y: 0, width: 780, height: 482)
        let fixed: NSView.AutoresizingMask = [.maxXMargin, .minYMargin]
        let titleColor = NSColor(calibratedWhite: 0.2, alpha: 1)

        cleaningView = NSView(frame: native)
        cleaningView.autoresizingMask = fixed
        view.addSubview(cleaningView)
        let cleaningImage = NSImageView(frame: NSRect(x: 300, y: 200, width: 180, height: 180))
        cleaningImage.image = NSImage(named: "big_file_icon")
        cleaningImage.imageScaling = .scaleProportionallyDown
        cleaningImage.autoresizingMask = fixed
        cleaningView.addSubview(cleaningImage)
        titleLabel = BFMakeLabel(NSRect(x: 273, y: 128, width: 234, height: 39), "", font: .systemFont(ofSize: 32),
                                 color: titleColor, alignment: .center)
        cleaningView.addSubview(titleLabel)
        pathText = BFMakeLabel(NSRect(x: 240, y: 96, width: 300, height: 17), "", font: .systemFont(ofSize: 12),
                               color: NSColor(hex: 0x7E7E7E), alignment: .center, lineBreak: .byTruncatingMiddle)
        cleaningView.addSubview(pathText)
        scanProgressView = KXProgressView(frame: NSRect(x: 240, y: 77, width: 300, height: 5))
        scanProgressView.autoresizingMask = fixed
        cleaningView.addSubview(scanProgressView)

        doneView = NSView(frame: native)
        doneView.autoresizingMask = fixed
        let doneImage = NSImageView(frame: NSRect(x: 300, y: 211, width: 180, height: 180))
        doneImage.image = NSImage(named: "big_file_result_icon")
        doneImage.imageScaling = .scaleProportionallyDown
        doneImage.autoresizingMask = fixed
        doneView.addSubview(doneImage)
        doneBtn = KXRectangleButton(frame: NSRect(x: 317, y: 58, width: 148, height: 48))
        doneBtn.focusRingType = .none
        doneBtn.bezelStyle = .shadowlessSquare
        doneBtn.imagePosition = .imageOverlaps
        doneBtn.font = .systemFont(ofSize: 20)
        doneBtn.target = self
        doneBtn.action = #selector(doneAction(_:))
        doneBtn.autoresizingMask = fixed
        doneView.addSubview(doneBtn)
        removedDescText = BFMakeLabel(NSRect(x: 207, y: 131, width: 366, height: 18), "", font: .systemFont(ofSize: 14),
                                      color: titleColor, alignment: .center)
        doneView.addSubview(removedDescText)
        doneTitleTextView = BFMakeLabel(NSRect(x: 226, y: 157, width: 329, height: 39), "", font: .systemFont(ofSize: 32),
                                        color: titleColor, alignment: .center)
        doneView.addSubview(doneTitleTextView)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        titleLabel.stringValue = KXL("KXRemoveViewController_viewDidLoad_titleLabel_1", table)
        setTitleColorForTextField(titleLabel)
        doneTitleTextView.stringValue = KXL("KXRemoveViewController_viewDidLoad_doneTitleTextView_1", table)
        setTitleColorForTextField(doneTitleTextView)
        doneBtn.title = KXL("KXRemoveViewController_viewDidLoad_doneBtn_3", table)
        setProgressViewStyle()
        view.addSubview(doneView)
        pathText.font = NSFontHelper.getLightSystemFont(12)
        removedDescText.font = NSFontHelper.getLightSystemFont(14)
        removedDescText.textColor = NSColor(hex: 0x94979b)
        KXToolPage.fitCentered(cleaningView)
        KXToolPage.fitCentered(doneView)
    }

    private func setProgressViewStyle() {
        scanProgressView.backColor = NSColor(srgbRed: 230 / 255.0, green: 236 / 255.0, blue: 241 / 255.0, alpha: 1)
        scanProgressView.fillColor = NSColor(srgbRed: 123 / 255.0, green: 207 / 255.0, blue: 140 / 255.0, alpha: 1)
        scanProgressView.borderColor = .clear
        scanProgressView.minValue = 0
        scanProgressView.maxValue = 1
        scanProgressView.value = 0
        scanProgressView.wantsLayer = true
    }

    func showCleaningView() {
        let array = BFLargeOldManager.sharedManager().needRemoveItem()
        if array.isEmpty { return }
        // The original goes straight to the finished page.
        cleaningView.isHidden = true
        doneView.isHidden = false
        removedDescText.stringValue = ""
        startRemoveResult()
    }

    private func showDoneView() {
        cleaningView.isHidden = true
        doneView.isHidden = false
        let removedSizeStr = String.stringFromDiskSize(removedSize)
        let sizeString = KXLF("KXRemoveViewController_viewDidLoad_removedDescText_2", table, removedSizeStr)
        let attr = NSMutableAttributedString(string: sizeString)
        attr.addAttribute(.foregroundColor, value: NSColor(hex: 0x04D999),
                          range: NSRange(location: 0, length: (removedSizeStr as NSString).length))
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        attr.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: (sizeString as NSString).length))
        removedDescText.attributedStringValue = attr
    }

    private func startRemoveResult() {
        removedSize = 0
        let manager = BFLargeOldManager.sharedManager()
        let array = manager.needRemoveItem()
        if array.isEmpty { return }
        removedSize = array.reduce(UInt64(0)) { $0 + $1.fileSize }
        DispatchQueue.global().async { [weak self] in
            manager.removeResultItem(array) { value, path in
                guard let self else { return }
                if value >= self.scanProgressView.value {
                    self.scanProgressView.value = value
                    self.pathText.stringValue = path
                }
            }
            DispatchQueue.main.async { self?.showDoneView() }
        }
    }

    @objc private func doneAction(_ sender: Any?) {
        bfTool?.showMainView()
    }
}

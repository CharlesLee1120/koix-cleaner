// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

// Ports of KXFileMoveMask, KXCircleDiskView, KXDiskCollectionViewItem and KXFileCustomPathView
// (the cards on the destination page). Item size 140×202, non-flipped.

private let fmHoverBorder = NSColor(hex: 0x9A9A9A, alpha: 0.2)
private let fmHoverFill = NSColor(hex: 0xC0C0C0, alpha: 0.05)
private let fmSelectedBorder = NSColor(hex: 0xFFD500, alpha: 1)
private let fmSelectedFill = NSColor(hex: 0xFFD500, alpha: 0.1)
private let fmSelectedText = NSColor(hex: 0xFFAA00, alpha: 1)

@MainActor private func fmStyleMask(_ mask: NSView, border: NSColor, width: CGFloat, fill: NSColor) {
    mask.wantsLayer = true
    mask.layer?.borderColor = border.cgColor
    mask.layer?.borderWidth = width
    mask.layer?.backgroundColor = fill.cgColor
}

@MainActor private func fmCardLabel(_ text: String, size: CGFloat, color: NSColor) -> NSTextField {
    let label = NSTextField()
    label.stringValue = text
    label.isBordered = false
    label.isEditable = false
    label.isSelectable = false
    label.alignment = .center
    label.font = .systemFont(ofSize: size)
    label.textColor = color
    label.backgroundColor = .clear
    label.lineBreakMode = .byTruncatingTail
    label.cell?.usesSingleLineMode = true
    return label
}

@MainActor

protocol FMFileMoveMaskDelegate: AnyObject {
    func fileMoveMaskMoveIn()
    func fileMoveMaskMoveOut()
    func fileMoveMaskSelect(_ select: Bool)
}

/// Port of KXFileMoveMask: the collection item's root view, reporting hover and selection.
final class FMFileMoveMask: NSView {
    weak var delegate: FMFileMoveMaskDelegate?
    private var trackingArea: NSTrackingArea?

    var isSelected = false {
        didSet { delegate?.fileMoveMaskSelect(isSelected) }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .mouseMoved, .activeAlways, .mouseEnteredAndExited],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) { delegate?.fileMoveMaskMoveIn() }
    override func mouseExited(with event: NSEvent) { delegate?.fileMoveMaskMoveOut() }
}

/// Port of KXCircleDiskView: the used-space arc around the disk icon (flipped).
final class FMCircleDiskView: NSView {
    private var usedFullSize: UInt64 = 0
    private var totalFullSize: UInt64 = 0
    private var color = NSColor(hex: 0x9A9A9A, alpha: 0.2)

    override var isFlipped: Bool { true }

    func setSysFullSize(_ sysFullSize: UInt64, alreadySize: UInt64) {
        usedFullSize = alreadySize
        totalFullSize = sysFullSize
        color = NSColor(hex: 0x9A9A9A, alpha: 0.2)
        needsDisplay = true
    }

    func setCircleColor(_ color: NSColor) {
        self.color = color
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard totalFullSize != 0 else { return }
        let usedProgress = CGFloat(usedFullSize) / CGFloat(totalFullSize)
        let radius = (bounds.width - 8) / 2
        let center = NSPoint(x: bounds.width / 2, y: bounds.width / 2)
        guard usedProgress > 0 else { return }
        let path = NSBezierPath()
        path.lineWidth = 5
        path.appendArc(withCenter: center, radius: radius, startAngle: -90, endAngle: usedProgress * 360 - 90, clockwise: false)
        color.setStroke()
        path.stroke()
    }
}

@MainActor

protocol FMDiskCollectionViewItemDelegate: AnyObject {
    func collectionViewItemBeSelect(_ model: FMDisk?)
}

/// Port of KXDiskCollectionViewItem: one external volume card.
final class FMDiskCollectionViewItem: NSCollectionViewItem, FMFileMoveMaskDelegate {
    static let identifier = NSUserInterfaceItemIdentifier("KXDiskCollectionViewItem")

    let diskImageBgView = NSImageView()
    let diskImageView = NSImageView()
    let diskImageCircleView = FMCircleDiskView()
    let diskNameLabel = fmCardLabel("DiskName1", size: 15, color: KXAppThemeHelper.getFixedTitleColor())
    let diskSizeLabel = fmCardLabel("999.9TB", size: 13, color: NSColor(hex: 0x989A9E))
    let maskView = NSView(frame: NSRect(x: 0, y: 0, width: 140, height: 202))
    var isNone = false
    var noEnough = false
    var model: FMDisk?
    weak var delegate: FMDiskCollectionViewItemDelegate?

    override func loadView() {
        let view = FMFileMoveMask(frame: NSRect(x: 0, y: 0, width: 140, height: 202))
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.clear.cgColor
        view.layer?.borderWidth = 0
        view.delegate = self
        self.view = view
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        initView()
    }

    override var isSelected: Bool {
        didSet { (view as? FMFileMoveMask)?.isSelected = isSelected }
    }

    private func initView() {
        // icon area: 96×96, 16 from the top, 22 from the left
        let iconFrame = NSRect(x: 22, y: 202 - 16 - 96, width: 96, height: 96)
        diskImageBgView.frame = iconFrame
        diskImageBgView.imageScaling = .scaleProportionallyUpOrDown
        diskImageBgView.imageAlignment = .alignCenter
        diskImageBgView.image = NSImage(named: "circle_icon")
        view.addSubview(diskImageBgView)

        diskImageCircleView.frame = iconFrame
        diskImageCircleView.setSysFullSize(100, alreadySize: 80)
        view.addSubview(diskImageCircleView)

        diskImageView.frame = iconFrame
        diskImageView.imageScaling = .scaleProportionallyUpOrDown
        diskImageView.imageAlignment = .alignCenter
        diskImageView.image = NSImage(named: "disk_icon_hight")
        view.addSubview(diskImageView)

        // name: 20 below the icon, 17 high; size: 8 below the name
        diskNameLabel.frame = NSRect(x: 0, y: iconFrame.minY - 20 - 17, width: 140, height: 17)
        view.addSubview(diskNameLabel)
        diskSizeLabel.frame = NSRect(x: 0, y: diskNameLabel.frame.minY - 8 - 17, width: 140, height: 17)
        view.addSubview(diskSizeLabel)

        maskView.wantsLayer = true
        maskView.layer?.cornerRadius = 4
        view.addSubview(maskView, positioned: .below, relativeTo: diskImageBgView)
    }

    func fileMoveMaskMoveIn() {
        if !isSelected && !isNone && !noEnough {
            fmStyleMask(maskView, border: fmHoverBorder, width: 1, fill: fmHoverFill)
        }
    }

    func fileMoveMaskMoveOut() {
        if !isSelected && !isNone && !noEnough {
            fmStyleMask(maskView, border: .clear, width: 0, fill: .clear)
        }
    }

    func fileMoveMaskSelect(_ select: Bool) {
        guard !isNone && !noEnough else { return }
        if isSelected {
            delegate?.collectionViewItemBeSelect(model)
            fmStyleMask(maskView, border: fmSelectedBorder, width: 1, fill: fmSelectedFill)
            diskImageCircleView.setCircleColor(fmSelectedBorder)
            diskNameLabel.textColor = fmSelectedText
        } else {
            fmStyleMask(maskView, border: .clear, width: 0, fill: .clear)
            diskImageCircleView.setCircleColor(NSColor(hex: 0x9A9A9A, alpha: 0.2))
            diskNameLabel.textColor = KXAppThemeHelper.getFixedTitleColor()
        }
    }

    func setNoneDisk() {
        _ = view
        isNone = true
        model = nil
        diskNameLabel.stringValue = FML("No external device found")
        diskNameLabel.textColor = KXAppThemeHelper.getFixedTitleColor()
        diskSizeLabel.stringValue = FML("Please check whether it’s connected")
        diskImageCircleView.setSysFullSize(0, alreadySize: 0)
        diskImageView.image = NSImage(named: "disk_icon_gray")
    }

    func setDiskModel(_ model: FMDisk) {
        _ = view
        self.model = model
        isNone = false
        let name = (model.diskDescription["DAVolumeName"] as? String) ?? (model.diskDescription["DAMediaName"] as? String) ?? ""
        diskNameLabel.stringValue = name

        let leftDiskSize = Self.allUsableBytes(model.volumeURL)
        let allDiskSize = (model.diskDescription[kDADiskDescriptionMediaSizeKeyString] as? NSNumber)?.int64Value ?? 0
        let usedDiskSize = leftDiskSize > allDiskSize ? 0 : allDiskSize - leftDiskSize
        diskImageCircleView.setSysFullSize(UInt64(max(allDiskSize, 0)), alreadySize: UInt64(max(usedDiskSize, 0)))

        let selected = FMFileMoveManager.shareInstance.selectedFileSize
        if selected >= leftDiskSize {
            noEnough = true
            diskSizeLabel.stringValue = FML("Not enough space")
        } else {
            noEnough = false
            diskSizeLabel.stringValue = String(format: FML("%@ available"),
                                               FMFileMoveManager.shareInstance.sizeNumChangeToStr(leftDiskSize))
        }
        diskImageView.image = NSImage(named: "disk_icon_hight")
    }

    private static func allUsableBytes(_ url: URL?) -> Int64 {
        guard let url, let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityKey]),
              let capacity = values.volumeAvailableCapacity else {
            NSLog("Error retrieving resource keys")
            return 0
        }
        return Int64(capacity)
    }
}

/// kDADiskDescriptionMediaSizeKey ("DAMediaSize").
private let kDADiskDescriptionMediaSizeKeyString = "DAMediaSize"

@MainActor

protocol FMFileCustomPathViewDelegate: AnyObject {
    func fileCustomPathViewDidClick()
}

/// Port of KXFileCustomPathView: the "Custom path" card.
final class FMFileCustomPathView: NSView {
    let diskImageBgView = NSImageView()
    let diskImageView = NSImageView()
    let diskNameLabel = fmCardLabel(FML("Custom Path"), size: 15, color: KXAppThemeHelper.getFixedTitleColor())
    let diskSizeLabel = fmCardLabel(FML("Local"), size: 14, color: NSColor(hex: 0x989A9E))
    let maskView = NSView(frame: NSRect(x: 0, y: 0, width: 140, height: 202))
    var selected = false
    weak var delegate: FMFileCustomPathViewDelegate?
    private var trackingArea: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        initView()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func initView() {
        let h: CGFloat = 202
        let bgFrame = NSRect(x: 22, y: h - 16 - 96, width: 96, height: 96)
        diskImageBgView.frame = bgFrame
        diskImageBgView.imageScaling = .scaleProportionallyUpOrDown
        diskImageBgView.imageAlignment = .alignCenter
        diskImageBgView.image = NSImage(named: "circle_icon")
        addSubview(diskImageBgView)

        diskImageView.frame = NSRect(x: bgFrame.midX - 18, y: bgFrame.midY - 4, width: 36, height: 8)
        diskImageView.imageScaling = .scaleProportionallyUpOrDown
        diskImageView.imageAlignment = .alignCenter
        diskImageView.image = NSImage(named: "dot_icon")
        addSubview(diskImageView)

        diskNameLabel.frame = NSRect(x: 0, y: bgFrame.minY - 20 - 17, width: 140, height: 17)
        diskNameLabel.autoresizingMask = .width
        addSubview(diskNameLabel)
        diskSizeLabel.frame = NSRect(x: 0, y: diskNameLabel.frame.minY - 8 - 17, width: 140, height: 17)
        diskSizeLabel.autoresizingMask = .width
        addSubview(diskSizeLabel)

        maskView.wantsLayer = true
        maskView.layer?.backgroundColor = NSColor.clear.cgColor
        maskView.layer?.cornerRadius = 4
        addSubview(maskView, positioned: .below, relativeTo: diskImageBgView)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .mouseMoved, .activeAlways, .mouseEnteredAndExited],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        if !selected { fmStyleMask(maskView, border: fmHoverBorder, width: 1, fill: fmHoverFill) }
    }

    override func mouseExited(with event: NSEvent) {
        if !selected { fmStyleMask(maskView, border: .clear, width: 0, fill: .clear) }
    }

    override func mouseDown(with event: NSEvent) {
        delegate?.fileCustomPathViewDidClick()
    }

    func changeMaskLightColor(_ needChange: Bool) {
        selected = needChange
        if needChange {
            fmStyleMask(maskView, border: fmSelectedBorder, width: 1, fill: fmSelectedFill)
            diskNameLabel.textColor = fmSelectedText
        } else {
            fmStyleMask(maskView, border: .clear, width: 0, fill: .clear)
            diskNameLabel.textColor = KXAppThemeHelper.getFixedTitleColor()
        }
    }
}

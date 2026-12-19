// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of QMUICommon `SortOrderType`.
enum SortOrderType: Int {
    case descending = 0
    case ascending
}

/// Port of `LMSortableButtonCell`: keeps the title readable when disabled and nudges the
/// sort arrow 6pt right of the title.
class LMSortableButtonCell: NSButtonCell {
    override func drawTitle(_ title: NSAttributedString, withFrame frame: NSRect, in controlView: NSView) -> NSRect {
        if !isEnabled {
            return super.drawTitle(state == .on ? attributedAlternateTitle : attributedTitle, withFrame: frame, in: controlView)
        }
        return super.drawTitle(title, withFrame: frame, in: controlView)
    }

    override func drawImage(_ image: NSImage, withFrame frame: NSRect, in controlView: NSView) {
        var frame = frame
        frame.origin.x += 6
        super.drawImage(image, withFrame: frame, in: controlView)
    }
}

/// Port of `LMSortableButton`: list header button with an ascending / descending arrow.
/// Programmatic instances get the nib configuration used by every original header
/// (square, shadowless, image right, left aligned, system font).
class LMSortableButton: NSButton {
    override class var cellClass: AnyClass? {
        get { LMSortableButtonCell.self }
        set {}
    }

    private let ascendingImage = NSImage(named: "sortAscending")
    private let descendingImage = NSImage(named: "sortDescending")

    var sortOrderType: SortOrderType = .descending {
        didSet { image = sortOrderType == .ascending ? ascendingImage : descendingImage }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setButtonType(.momentaryChange)
        bezelStyle = .shadowlessSquare
        isBordered = false
        imagePosition = .imageRight
        imageHugsTitle = true
        alignment = .left
        font = .systemFont(ofSize: NSFont.systemFontSize)
        image = ascendingImage
    }

    convenience init() {
        self.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    func setSortOrderType(_ sortOrderType: SortOrderType) {
        self.sortOrderType = sortOrderType
    }

    func toggleSortType() {
        sortOrderType = sortOrderType == .ascending ? .descending : .ascending
    }

    /// true hides the arrow ("refresh" state), false shows it for the current order.
    func setRefreshType(_ isRefresh: Bool) {
        if isRefresh {
            image = nil
        } else {
            image = sortOrderType == .ascending ? ascendingImage : descendingImage
        }
    }
}

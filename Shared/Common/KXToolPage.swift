// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Layout of a tool page shown in the main window, right of the sidebar and below the header.
@MainActor enum KXToolPage {
    /// The content area a tool fills.
    static let size = NSSize(width: 798, height: 566)
    /// Space above the first banner, matching the overview hero.
    static let top: CGFloat = 26
    /// Top of the content in the 780 × 482 tool windows, below their title row.
    static let windowTop: CGFloat = 50
    /// How far content that was centred in a 780 × 482 tool window moves up to stay centred here.
    static let lift: CGFloat = (size.height - 482 + windowTop - top) / 2

    /// Resizes `page`, laid out for a smaller window, to `size`. Direct subviews move by their
    /// autoresizing masks; those pinned to the top also move up by `raise` (the old title row).
    /// Subviews placed with constraints are left to them.
    static func fit(_ page: NSView, to size: NSSize = size, raise: CGFloat = 0) {
        let dx = size.width - page.frame.width, dy = size.height - page.frame.height
        page.autoresizesSubviews = false
        page.setFrameSize(size)
        page.autoresizesSubviews = true
        for child in page.subviews where child.translatesAutoresizingMaskIntoConstraints {
            let mask = child.autoresizingMask
            var frame = child.frame
            if mask.contains(.width) {
                frame.size.width += dx
            } else if mask.contains(.minXMargin) {
                frame.origin.x += mask.contains(.maxXMargin) ? dx / 2 : dx
            }
            if mask.contains(.height) {
                frame.size.height += dy + raise
            } else if mask.contains(.minYMargin) {
                frame.origin.y += mask.contains(.maxYMargin) ? (dy + raise) / 2 : dy + raise
            }
            child.frame = frame
        }
    }

    /// Fits a status page built for a 780 × 482 window: content centred below the header and a
    /// banner, if any, filling the page as `KXToolUI.status` lays it out.
    /// Subviews placed with constraints to the page's bottom move up the same way.
    static func fitCentered(_ page: NSView, to size: NSSize = size) {
        let shift = (size.height - page.frame.height + windowTop - top) / 2
        for constraint in page.constraints {
            if constraint.secondItem === page && constraint.secondAttribute == .bottom { constraint.constant -= shift }
            if constraint.firstItem === page && constraint.firstAttribute == .bottom { constraint.constant += shift }
        }
        page.subviews.forEach { $0.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin, .maxYMargin] }
        fit(page, to: size, raise: windowTop - top)
        for case let banner as KXBanner in page.subviews {
            banner.frame = NSRect(x: 20, y: 22, width: size.width - 40, height: size.height - top - 22)
        }
    }
}

/// Root view of a tool shown in the main window. Pages reach their tool through it.
final class KXToolHostView: NSView {
    weak var owner: AnyObject?
}

extension NSView {
    /// The tool host this view is placed in, if any.
    var kxToolHost: KXToolHostView? {
        var view: NSView? = self
        while let current = view {
            if let host = current as? KXToolHostView { return host }
            view = current.superview
        }
        return nil
    }
}

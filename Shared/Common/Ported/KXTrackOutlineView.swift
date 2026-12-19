// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import QuartzCore

/// Posted by `KXTrackOutlineView` when the hovered row changes
/// (userInfo: "offset": CGFloat, "width": CGFloat).
let KXTrackRowDidChangedNotification = Notification.Name("KXTrackRowDidChangedNotification")

/// Port of KXUICommon `KXBaseOutlineView`.
class KXBaseOutlineView: NSOutlineView {
    /// Hides the disclosure triangle.
    var hideGroupMark = false

    override func frameOfOutlineCell(atRow row: Int) -> NSRect {
        hideGroupMark ? .zero : super.frameOfOutlineCell(atRow: row)
    }
}

/// Port of `KXTrackOutlineView`: shows `overView` (e.g. a row action button) vertically
/// centered on the hovered row, fading it in.
class KXTrackOutlineView: KXBaseOutlineView {
    var overView: NSView? {
        didSet {
            guard oldValue !== overView else { return }
            oldValue?.removeFromSuperview()
            if let overView {
                addSubview(overView)
                overView.isHidden = true
            }
        }
    }
    /// Only rows whose level is in this set show `overView` (nil = all levels).
    var showLevel: IndexSet?
    private var lastOverRow = -1

    var trackRow: Int { lastOverRow }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setUp()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setUp()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func setUp() {
        hideOverView()
        NotificationCenter.default.addObserver(self, selector: #selector(selectionDidChange(_:)),
                                               name: NSOutlineView.selectionDidChangeNotification, object: self)
    }

    @objc private func selectionDidChange(_ notification: Notification) {
        trackMouse(nil)
    }

    override func updateTrackingAreas() {
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways], owner: self, userInfo: nil))
    }

    private func trackMouse(_ event: NSEvent?) {
        let point: NSPoint
        if let event {
            point = convert(event.locationInWindow, from: nil)
        } else {
            point = NSEvent.mouseLocationInView(self)
        }
        let row = self.row(at: point)
        if row == -1 { hideOverView() } else { showOverView(row) }
    }

    override func mouseMoved(with event: NSEvent) { trackMouse(event) }
    override func mouseEntered(with event: NSEvent) { trackMouse(event) }
    override func mouseExited(with event: NSEvent) { hideOverView() }

    func showOverView(_ row: Int) {
        guard let overView else { return }
        if let showLevel, !showLevel.contains(level(forRow: row)) {
            hideOverView()
            return
        }
        if row == lastOverRow { return }

        let rect = rect(ofRow: row)
        var overRect = overView.frame
        overView.removeFromSuperview()
        overRect.origin.y = rect.midY - overRect.height / 2
        overView.frame = overRect
        overView.alphaValue = 0
        overView.isHidden = false
        super.addSubview(overView)
        overView.animator().alphaValue = 1
        lastOverRow = row

        NotificationCenter.default.post(name: KXTrackRowDidChangedNotification, object: self,
                                        userInfo: ["offset": overView.frame.origin.x, "width": rect.width])
    }

    func hideOverView() {
        lastOverRow = -1
        guard let overView, !overView.isHidden else { return }
        overView.isHidden = true
        let rect = numberOfRows > 0 ? rect(ofRow: 0) : .zero
        NotificationCenter.default.post(name: KXTrackRowDidChangedNotification, object: self,
                                        userInfo: ["offset": CGFloat(0), "width": rect.width])
    }

    override func addSubview(_ view: NSView) {
        super.addSubview(view)
        if let overView, view !== overView {
            super.addSubview(overView, positioned: .above, relativeTo: nil)
        }
    }

    override func reloadData() {
        super.reloadData()
        trackMouse(nil)
    }

    /// Called by `KXTrackScrollView` while scrolling.
    func scrollDidChange(_ point: NSPoint) {
        let row = self.row(at: point)
        if row == -1 { hideOverView() } else { showOverView(row) }
    }
}

/// Port of `KXTrackScrollView`: keeps the `KXTrackOutlineView` hover row in sync while scrolling.
class KXTrackScrollView: NSScrollView {
    override func scrollWheel(with event: NSEvent) {
        super.scrollWheel(with: event)
        guard let outlineView = documentView as? KXTrackOutlineView else { return }
        let bound = contentView.bounds
        var eventPoint = convert(event.locationInWindow, from: nil)
        eventPoint.y += bound.minY
        if (bound.minY < 0 || bound.maxY > outlineView.bounds.height) && event.phase == .ended {
            eventPoint = NSEvent.mouseLocationInView(self)
        }
        outlineView.scrollDidChange(eventPoint)
    }
}

// MARK: - KXMoveOutlineView

/// Port of `KXMoveOutlineViewDelegate`.
@objc protocol KXMoveOutlineViewDelegate: AnyObject {
    func outlineViewMoveButton() -> NSButton?
    @objc optional func moveButtonPoint(_ row: Int) -> NSPoint
    @objc optional func canShowMoveButton(_ row: Int) -> Bool
    @objc optional func outlineViewWillShowMenu(_ row: Int)
}

/// Port of `KXMoveOutlineView`: shows the delegate's "move"/action button on the hovered row.
class KXMoveOutlineView: NSOutlineView {
    weak var moveOutlineViewDelegate: KXMoveOutlineViewDelegate?
    var needAnimation = true
    var m_lastRow = -1

    override func removeItems(at indexes: IndexSet, inParent parent: Any?, withAnimation animationOptions: NSTableView.AnimationOptions = []) {
        super.removeItems(at: indexes, inParent: parent, withAnimation: animationOptions)
        hiddenMoveButton()
    }

    override func updateTrackingAreas() {
        guard moveOutlineViewDelegate?.outlineViewMoveButton() != nil else {
            super.updateTrackingAreas()
            return
        }
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways], owner: self, userInfo: nil))
    }

    func resetMoveButton() {
        showMoveButton(m_lastRow)
    }

    private func showMoveButton(_ row: Int) {
        guard let delegate = moveOutlineViewDelegate, delegate.canShowMoveButton?(row) == true,
              let moveButton = delegate.outlineViewMoveButton() else {
            hiddenMoveButton()
            return
        }
        addSubview(moveButton)
        moveButton.setFrameOrigin(delegate.moveButtonPoint?(row) ?? .zero)
        moveButton.isHidden = false
        if needAnimation {
            moveButton.alphaValue = 0
            NSAnimationContext.current.duration = 0.5
            NSAnimationContext.current.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            moveButton.animator().alphaValue = 1
        }
        moveButton.tag = row
    }

    func hiddenMoveButton() {
        guard let moveButton = moveOutlineViewDelegate?.outlineViewMoveButton() else { return }
        m_lastRow = -1
        moveButton.isHidden = true
    }

    override func mouseMoved(with event: NSEvent) {
        scrollDidChange(convert(event.locationInWindow, from: nil))
    }

    override func mouseExited(with event: NSEvent) {
        m_lastRow = -1
        hiddenMoveButton()
    }

    func scrollDidChange(_ point: NSPoint) {
        let row = self.row(at: point)
        if row == -1 {
            hiddenMoveButton()
            return
        }
        if row == m_lastRow { return }
        showMoveButton(row)
        m_lastRow = row
    }

    override func rightMouseDown(with event: NSEvent) {
        let row = self.row(at: convert(event.locationInWindow, from: nil))
        moveOutlineViewDelegate?.outlineViewWillShowMenu?(row)
        super.rightMouseDown(with: event)
    }
}

/// Port of `KXMoveScrollView` (the original IBOutlet `outlineView` is a property here;
/// defaults to the document view when it is a KXMoveOutlineView).
class KXMoveScrollView: NSScrollView {
    weak var outlineView: KXMoveOutlineView?

    override func reflectScrolledClipView(_ cView: NSClipView) {
        var point = NSEvent.mouseLocationInView(self)
        point.y += contentView.documentVisibleRect.origin.y
        (outlineView ?? documentView as? KXMoveOutlineView)?.scrollDidChange(point)
        super.reflectScrolledClipView(cView)
    }
}

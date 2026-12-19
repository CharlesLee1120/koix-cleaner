// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of BFPageControlDelegate.
@MainActor
protocol SPLPageControlDelegate: AnyObject {
    func pageControl(_ pageControl: SPLPageControl, didSelectPageAt index: Int)
}

/// Port of BFPageControl: a row of dots (NSMatrix in the original, plain buttons here).
final class SPLPageControl: NSView {
    typealias DrawingBlock = (NSRect, NSView, Bool, Bool) -> Void

    weak var delegate: SPLPageControlDelegate?
    var indicatorDiameterSize: CGFloat = 10 { didSet { updateCurrentPageDisplay() } }
    var indicatorMargin: CGFloat = 5 { didSet { updateCurrentPageDisplay() } }
    var hidesForSinglePage = false { didSet { updateCurrentPageDisplay() } }
    var useHandCursor = false { didSet { updateCurrentPageDisplay() } }
    var selectedColor: NSColor = .darkGray { didSet { updateCurrentPageDisplay() } }
    var highlightColor: NSColor = .gray { didSet { updateCurrentPageDisplay() } }
    var unselectedColor: NSColor = .lightGray { didSet { updateCurrentPageDisplay() } }
    var currentPage = 0 { didSet { updateCurrentPageDisplay() } }
    var numberOfPages = 0 {
        didSet {
            updateCurrentPageDisplay()
            invalidateIntrinsicContentSize()
        }
    }

    private var drawingBlock: DrawingBlock?
    private var container: NSView?

    func setDrawingBlock(_ block: @escaping DrawingBlock) {
        drawingBlock = block
        updateCurrentPageDisplay()
    }

    override var frame: NSRect {
        didSet { updateCurrentPageDisplay() }
    }

    func sizeForNumberOfPages(_ count: Int) -> NSSize {
        NSSize(width: CGFloat(count) * indicatorDiameterSize + CGFloat(count - 1) * indicatorMargin,
               height: indicatorDiameterSize)
    }

    override var intrinsicContentSize: NSSize { sizeForNumberOfPages(numberOfPages) }
    override var fittingSize: NSSize { intrinsicContentSize }

    func updateCurrentPageDisplay() {
        container?.removeFromSuperview()
        container = nil
        if hidesForSinglePage && numberOfPages < 2 { return }
        guard numberOfPages > 0 else { return }
        let size = sizeForNumberOfPages(numberOfPages)
        let x = floor((bounds.width - size.width) / 2)
        let y = floor((bounds.height - size.height) / 2)
        let holder = NSView(frame: NSRect(x: x, y: y, width: size.width, height: size.height))
        for index in 0..<numberOfPages {
            let dot = SPLPageDot(frame: NSRect(x: CGFloat(index) * (indicatorDiameterSize + indicatorMargin), y: 0,
                                               width: indicatorDiameterSize, height: indicatorDiameterSize))
            dot.isSelected = index == currentPage
            dot.useHandCursor = useHandCursor
            dot.drawingBlock = drawingBlock ?? { [weak self] frame, _, selected, highlighted in
                guard let self else { return }
                var color = selected ? self.selectedColor : self.unselectedColor
                if highlighted { color = self.highlightColor }
                color.set()
                NSBezierPath(ovalIn: frame).fill()
            }
            dot.onClick = { [weak self] in self?.clickedItem(index) }
            holder.addSubview(dot)
        }
        addSubview(holder)
        container = holder
        needsDisplay = true
    }

    private func clickedItem(_ page: Int) {
        // Radio matrix semantics: the clicked dot becomes selected immediately.
        currentPage = page
        delegate?.pageControl(self, didSelectPageAt: page)
    }
}

/// One dot (port of BFPageControlCell).
private final class SPLPageDot: NSView {
    var isSelected = false
    var isHighlighted = false { didSet { needsDisplay = true } }
    var useHandCursor = false
    var drawingBlock: SPLPageControl.DrawingBlock?
    var onClick: (() -> Void)?

    override func draw(_ dirtyRect: NSRect) {
        guard let drawingBlock else { return }
        NSGraphicsContext.saveGraphicsState()
        drawingBlock(bounds, self, isSelected, isHighlighted)
        NSGraphicsContext.restoreGraphicsState()
    }

    override func resetCursorRects() {
        if useHandCursor { addCursorRect(bounds, cursor: .pointingHand) } else { super.resetCursorRects() }
    }

    override func mouseDown(with event: NSEvent) { isHighlighted = true }

    override func mouseUp(with event: NSEvent) {
        isHighlighted = false
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?() }
    }
}

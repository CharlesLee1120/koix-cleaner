// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

// MARK: - MMDrawingUtils

func MMFillRoundedRect(_ rect: NSRect, _ x: CGFloat, _ y: CGFloat) {
    NSBezierPath(roundedRect: rect, xRadius: x, yRadius: y).fill()
}

func MMStrokeRoundedRect(_ rect: NSRect, _ x: CGFloat, _ y: CGFloat) {
    let path = NSBezierPath(roundedRect: rect, xRadius: x, yRadius: y)
    path.lineWidth = 1
    path.stroke()
}

private func MMAddRoundRectPath(_ context: CGContext, _ rect: CGRect, _ ovalWidth: CGFloat, _ ovalHeight: CGFloat) {
    if ovalWidth == 0 || ovalHeight == 0 {
        context.addRect(rect)
        return
    }
    context.saveGState()
    context.translateBy(x: rect.minX, y: rect.minY)
    context.scaleBy(x: ovalWidth, y: ovalHeight)
    let fw = rect.width / ovalWidth
    let fh = rect.height / ovalHeight
    context.move(to: CGPoint(x: fw, y: fh / 2))
    context.addArc(tangent1End: CGPoint(x: fw, y: fh), tangent2End: CGPoint(x: fw / 2, y: fh), radius: 1)
    context.addArc(tangent1End: CGPoint(x: 0, y: fh), tangent2End: CGPoint(x: 0, y: fh / 2), radius: 1)
    context.addArc(tangent1End: CGPoint(x: 0, y: 0), tangent2End: CGPoint(x: fw / 2, y: 0), radius: 1)
    context.addArc(tangent1End: CGPoint(x: fw, y: 0), tangent2End: CGPoint(x: fw, y: fh / 2), radius: 1)
    context.closePath()
    context.restoreGState()
}

func MMCGContextFillRoundRect(_ context: CGContext, _ rect: CGRect, _ ovalWidth: CGFloat, _ ovalHeight: CGFloat) {
    MMAddRoundRectPath(context, rect, ovalWidth, ovalHeight)
    context.fillPath(using: .evenOdd)
}

func MMCGContextStrokeRoundRect(_ context: CGContext, _ rect: CGRect, _ ovalWidth: CGFloat, _ ovalHeight: CGFloat) {
    MMAddRoundRectPath(context, rect, ovalWidth, ovalHeight)
    context.strokePath()
}

// MARK: - MMScroller

/// Port of KXUICommon `MMScroller`: legacy-style scroller that draws only a 6pt rounded knob
/// (scrollbar_color) on a transparent track.
class MMScroller: NSScroller {
    private static let frameCount = 10
    private static let disappearDelay = 0.3

    var shouldClearBackground = true

    private var animationStep = 0
    private var oldValue: Float = 0
    private var scheduled = false
    private var disableFade = false
    private var trackingArea: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
    }

    convenience init() {
        self.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    deinit {
        NSObject.cancelPreviousPerformRequests(withTarget: self)
    }

    override class var isCompatibleWithResponsiveScrolling: Bool { true }

    override var scrollerStyle: NSScroller.Style {
        get { .legacy }
        set { super.scrollerStyle = .legacy }
    }

    override func drawKnobSlot(in slotRect: NSRect, highlight flag: Bool) {
        drawKnob()
    }

    override func drawKnob() {
        if shouldClearBackground {
            NSColor.clear.set()
            bounds.fill(using: .clear)
        }
        KXAppThemeHelper.getScrollbarColor().setFill()
        var rect = self.rect(for: .knob)
        if bounds.width < bounds.height {
            rect.size.width = 6
            rect.origin.x = 6
        } else {
            rect.size.height = 6
            rect.origin.y = 6
        }
        MMFillRoundedRect(rect, 4, 4)
    }

    override func draw(_ dirtyRect: NSRect) {
        drawKnob()
    }

    override var floatValue: Float {
        get { super.floatValue }
        set {
            super.floatValue = newValue
            if oldValue != newValue {
                showKnob()
                oldValue = newValue
            }
        }
    }

    override var doubleValue: Double {
        get { super.doubleValue }
        set {
            super.doubleValue = newValue
            if oldValue != Float(newValue) {
                showKnob()
                oldValue = Float(newValue)
            }
        }
    }

    func showScroller() {
        showKnob()
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        if oldValue == 0 { return }
        animationStep = Self.frameCount
        disableFade = true
        updateKnob()
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        if oldValue == 0 { return }
        showKnob()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if trackingArea == nil {
            trackingArea = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeAlways, .mouseEnteredAndExited], owner: self, userInfo: nil)
        }
        if let trackingArea, !trackingAreas.contains(trackingArea) {
            addTrackingArea(trackingArea)
        }
    }

    private func showKnob() {
        animationStep = Self.frameCount
        disableFade = true
        updateKnob()
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(showKnobAfterDelay), object: nil)
        perform(#selector(showKnobAfterDelay), with: nil, afterDelay: 0.5, inModes: [.default, .modalPanel])
    }

    @objc private func showKnobAfterDelay() {
        disableFade = false
        animationStep = Self.frameCount
        if !scheduled { updateKnob() }
    }

    private func updateKnob() {
        needsDisplay = true
        if animationStep > 0, !disableFade, !scheduled {
            scheduled = true
            perform(#selector(updateKnobAfterDelay), with: nil,
                    afterDelay: Self.disappearDelay / Double(Self.frameCount), inModes: [.default, .modalPanel])
            animationStep -= 1
        }
    }

    @objc private func updateKnobAfterDelay() {
        scheduled = false
        updateKnob()
    }
}

// MARK: - MMScrollView

/// Port of `MMScrollView`: 15pt scrollers laid over the content, shown only when the
/// document is larger than the view.
class MMScrollView: NSScrollView {
    override func tile() {
        var rect = contentView.frame
        if rect.width != bounds.width {
            rect.size.width = bounds.width
            contentView.frame = rect
        }
        if rect.height != bounds.height {
            rect.size.height = bounds.height
            contentView.frame = rect
        }

        if hasVerticalScroller {
            var frame = NSRect(x: bounds.width - 15, y: 0, width: 15, height: bounds.height)
            if contentView.documentRect.height > bounds.height + 1 {
                frame.origin.y = 0
            } else {
                frame.size.height = 0
            }
            verticalScroller?.frame = frame
        }

        if hasHorizontalScroller {
            var frame = NSRect(x: 0, y: 0, width: bounds.width, height: 15)
            if contentView.documentRect.width > bounds.width + 1 {
                frame.origin.y = 0
            } else {
                frame.size.width = 0
            }
            horizontalScroller?.frame = frame
        }
    }
}

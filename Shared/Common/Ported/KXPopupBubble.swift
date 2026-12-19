// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

enum KXPopupBubbleTitleMode {
    case arrow
    case titleBar
}

/// `TopLeft` means: arrow on the top side, near the left.
struct KXArrowDirection: OptionSet, Hashable {
    let rawValue: UInt
    init(rawValue: UInt) { self.rawValue = rawValue }

    static let top = KXArrowDirection(rawValue: 1 << 0)
    static let bottom = KXArrowDirection(rawValue: 1 << 1)
    static let left = KXArrowDirection(rawValue: 1 << 2)
    static let right = KXArrowDirection(rawValue: 1 << 3)

    static let sideTop = KXArrowDirection(rawValue: 1 << 4)
    static let sideLeft = KXArrowDirection(rawValue: 1 << 5)
    static let sideBottom = KXArrowDirection(rawValue: 1 << 6)
    static let sideRight = KXArrowDirection(rawValue: 1 << 7)

    static let cornerTopLeft: KXArrowDirection = [.top, .left]
    static let cornerTopRight: KXArrowDirection = [.top, .right]
    static let cornerBottomLeft: KXArrowDirection = [.bottom, .left]
    static let cornerBottomRight: KXArrowDirection = [.bottom, .right]

    static let topLeft: KXArrowDirection = [.cornerTopLeft, .sideTop]
    static let topRight: KXArrowDirection = [.cornerTopRight, .sideTop]
    static let bottomLeft: KXArrowDirection = [.cornerBottomLeft, .sideBottom]
    static let bottomRight: KXArrowDirection = [.cornerBottomRight, .sideBottom]

    static let leftTop: KXArrowDirection = [.cornerTopLeft, .sideLeft]
    static let leftBottom: KXArrowDirection = [.cornerBottomLeft, .sideLeft]
    static let rightTop: KXArrowDirection = [.cornerTopRight, .sideRight]
    static let rightBottom: KXArrowDirection = [.cornerBottomRight, .sideRight]
}

/// Draws the bubble (rounded rect + arrow) with border.
class KXPopupBubbleView: NSView {
    var direction: KXArrowDirection = .right { didSet { needsDisplay = true } }
    var drawArrow = true { didSet { needsDisplay = true } }
    var arrowHeight: Double = 10 { didSet { needsDisplay = true } }
    var arrowWidth: Double = 10 { didSet { needsDisplay = true } }
    var arrowDistance: Double = 0 { didSet { needsDisplay = true } }
    var cornerRadius: Double = 4 { didSet { needsDisplay = true } }
    var borderWidth: Double = 0 { didSet { needsDisplay = true } }
    var borderColor: NSColor? { didSet { needsDisplay = true } }
    var backgroudColor: NSColor? = .white { didSet { needsDisplay = true } }
    var distance: Double = 0
    var draggable = false

    var titleMode: KXPopupBubbleTitleMode = .arrow {
        didSet {
            guard oldValue != titleMode else { return }
            drawArrow = titleMode == .arrow
            shouldRefreshShadow = true
            needsDisplay = true
        }
    }

    private var shouldRefreshShadow = false
    private var bezierPath = NSBezierPath()
    private var dragStartPoint = NSPoint.zero
    private var inRubberForce = true

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
    }

    convenience init() {
        self.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    func refreshShadow() {
        shouldRefreshShadow = true
        needsDisplay = true
    }

    func mouseInPath() -> Bool {
        bezierPath.contains(NSEvent.mouseLocationInView(self))
    }

    var faceDirection: KXArrowDirection {
        switch direction {
        case .top, .topLeft, .topRight, .sideTop: return .top
        case .bottom, .bottomLeft, .bottomRight, .sideBottom: return .bottom
        case .left, .leftTop, .leftBottom, .sideLeft: return .left
        case .right, .rightTop, .rightBottom, .sideRight: return .right
        default: return []
        }
    }

    var offsetDirection: KXArrowDirection {
        switch direction {
        case .left, .right, .leftTop, .rightTop, .sideTop: return .top
        case .leftBottom, .rightBottom, .sideBottom: return .bottom
        case .top, .bottom, .topLeft, .bottomLeft, .sideLeft: return .left
        case .topRight, .bottomRight, .sideRight: return .right
        default: return []
        }
    }

    /// Bounds inset by half the border.
    func drawingRect() -> NSRect {
        bounds.insetBy(dx: borderWidth / 2, dy: borderWidth / 2)
    }

    var drawDistance: Double {
        let rect = drawingRect()
        var d = max(arrowDistance, arrowWidth / 2)
        if direction == .top || direction == .bottom { d = Double(rect.width / 2) }
        if direction == .left || direction == .right { d = Double(rect.height / 2) }
        if faceDirection == .top || faceDirection == .bottom { d = min(d, Double(rect.width / 2)) }
        if faceDirection == .left || faceDirection == .right { d = min(d, Double(rect.height / 2)) }
        return d
    }

    func resetDragStartToCurrentPosition() {
        if let window {
            dragStartPoint = window.convertFromScreen(NSRect(origin: NSEvent.mouseLocation, size: .zero)).origin
        }
        inRubberForce = true
    }

    func arrowPoint() -> NSPoint {
        let rect = drawingRect()
        var point = NSPoint.zero
        if direction.contains(.sideTop) {
            point.y = rect.maxY
        } else if direction.contains(.sideBottom) {
            point.y = rect.minY
        }
        if direction.contains(.left) {
            point.x = rect.minX + arrowDistance + arrowWidth
        } else if direction.contains(.right) {
            point.x = rect.maxX - arrowDistance - arrowWidth
        } else {
            point.x = rect.midX
        }
        return point
    }

    private func resetBezierPath() {
        var rect = drawingRect()
        let cr = CGFloat(cornerRadius)
        let ah = CGFloat(arrowHeight)
        let aw = CGFloat(arrowWidth)

        if !drawArrow {
            if titleMode == .titleBar {
                if direction.contains(.sideTop) {
                    rect.size.height -= ah
                } else if direction.contains(.sideLeft) {
                    rect.origin.x += ah
                    rect.size.width -= ah
                } else if direction.contains(.sideBottom) {
                    rect.size.height -= ah
                    rect.origin.y += ah
                } else if direction.contains(.sideRight) {
                    rect.size.width -= ah
                }
            }
            bezierPath = NSBezierPath(roundedRect: rect, xRadius: cr, yRadius: cr)
            return
        }

        let dd = CGFloat(drawDistance)
        let path = NSBezierPath()
        let topOrBottom = direction.contains(.sideTop) || direction.contains(.sideBottom)
        if topOrBottom {
            // 绘制上左角的图形, 其它上下方向形状通过变换得到
            if dd < aw / 2 + cr {
                path.move(to: NSPoint(x: rect.minX, y: rect.maxY - ah - cr / 2))
            } else {
                path.move(to: NSPoint(x: rect.minX, y: rect.maxY - ah - cr))
                path.appendArc(from: NSPoint(x: rect.minX, y: rect.maxY - ah), to: NSPoint(x: rect.minX + cr, y: rect.maxY - ah), radius: cr)
                path.line(to: NSPoint(x: rect.minX + dd - aw / 2, y: rect.maxY - ah))
            }
            path.line(to: NSPoint(x: rect.minX + dd, y: rect.maxY))
            path.line(to: NSPoint(x: rect.minX + dd + aw / 2, y: rect.maxY - ah))
            path.line(to: NSPoint(x: rect.maxX - cr, y: rect.maxY - ah))
            path.appendArc(from: NSPoint(x: rect.maxX, y: rect.maxY - ah), to: NSPoint(x: rect.maxX, y: rect.maxY - ah - cr), radius: cr)
            path.line(to: NSPoint(x: rect.maxX, y: rect.minY + cr))
            path.appendArc(from: NSPoint(x: rect.maxX, y: rect.minY), to: NSPoint(x: rect.maxX - cr, y: rect.minY), radius: cr)
            path.line(to: NSPoint(x: rect.minX + cr, y: rect.minY))
            path.appendArc(from: NSPoint(x: rect.minX, y: rect.minY), to: NSPoint(x: rect.minX, y: rect.minY + cr), radius: cr)
            path.close()
        } else {
            // 绘制左上角的图形, 其它左右方向形状通过变换得到
            if ah > 0 && dd < aw / 2 + cr {
                path.move(to: NSPoint(x: rect.minX + ah + cr / 2, y: rect.maxY))
            } else {
                path.move(to: NSPoint(x: rect.minX + ah + cr, y: rect.maxY))
                path.appendArc(from: NSPoint(x: rect.minX + ah, y: rect.maxY), to: NSPoint(x: rect.minX + ah, y: rect.maxY - cr), radius: cr)
                path.line(to: NSPoint(x: rect.minX + ah, y: rect.maxY - dd + aw / 2))
            }
            path.line(to: NSPoint(x: rect.minX, y: rect.maxY - dd))
            path.line(to: NSPoint(x: rect.minX + ah, y: rect.maxY - dd - aw / 2))
            path.line(to: NSPoint(x: rect.minX + ah, y: rect.minY + cr))
            path.appendArc(from: NSPoint(x: rect.minX + ah, y: rect.minY), to: NSPoint(x: rect.minX + ah + cr, y: rect.minY), radius: cr)
            path.line(to: NSPoint(x: rect.maxX - cr, y: rect.minY))
            path.appendArc(from: NSPoint(x: rect.maxX, y: rect.minY), to: NSPoint(x: rect.maxX, y: rect.minY + cr), radius: cr)
            path.line(to: NSPoint(x: rect.maxX, y: rect.maxY - cr))
            path.appendArc(from: NSPoint(x: rect.maxX, y: rect.maxY), to: NSPoint(x: rect.maxX - cr, y: rect.maxY), radius: cr)
            path.close()
        }

        var transform = AffineTransform.identity
        if topOrBottom {
            if direction.contains(.sideBottom) {
                transform.translate(x: 0, y: bounds.height)
                transform.scale(x: 1, y: -1)
            }
            if direction.contains(.right) {
                transform.translate(x: bounds.width, y: 0)
                transform.scale(x: -1, y: 1)
            }
        } else {
            if direction.contains(.sideRight) {
                transform.translate(x: bounds.width, y: 0)
                transform.scale(x: -1, y: 1)
            }
            if direction.contains(.bottom) {
                transform.translate(x: 0, y: bounds.height)
                transform.scale(x: 1, y: -1)
            }
        }
        path.transform(using: transform)
        path.lineJoinStyle = .round
        path.lineCapStyle = .round
        bezierPath = path
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        NSGraphicsContext.saveGraphicsState()
        resetBezierPath()
        (backgroudColor ?? .clear).set()
        bezierPath.fill()
        if let borderColor, borderWidth > 0 {
            borderColor.set()
            bezierPath.lineWidth = CGFloat(borderWidth)
            bezierPath.stroke()
        }
        NSGraphicsContext.restoreGraphicsState()

        if let window, window.hasShadow, shouldRefreshShadow {
            // 下一次 runloop 再更新阴影, 以这次画出来的形状为准
            DispatchQueue.main.async { window.invalidateShadow() }
        }
        shouldRefreshShadow = false
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        if draggable { dragStartPoint = event.locationInWindow }
    }

    override func mouseDragged(with event: NSEvent) {
        super.mouseDragged(with: event)
        guard draggable, let window else { return }
        var origin = window.frame.origin
        let current = event.locationInWindow
        let diff = NSPoint(x: current.x - dragStartPoint.x, y: current.y - dragStartPoint.y)
        if inRubberForce && Double(hypot(diff.x, diff.y)) < distance { return }
        origin.x += diff.x
        origin.y += diff.y
        inRubberForce = false
        window.setFrameOrigin(origin)
    }
}

/// Transparent borderless pop-up-menu-level window.
class KXPopupBubbleWindow: NSWindow {
    var keyWindowMode = false

    init(contentRect: NSRect) {
        super.init(contentRect: contentRect, styleMask: .borderless, backing: .buffered, defer: true)
        isOpaque = false
        hasShadow = true
        backgroundColor = .clear
        allowsToolTipsWhenApplicationIsInactive = true
        level = .popUpMenu
        isReleasedWhenClosed = false
    }

    override var canBecomeKey: Bool { keyWindowMode }
}

struct KXPopupBubbleAutoCloseType: OptionSet {
    let rawValue: Int
    static let none: KXPopupBubbleAutoCloseType = []
    /// Click inside the app outside the bubble.
    static let local = KXPopupBubbleAutoCloseType(rawValue: 1 << 0)
    /// Click in any other app.
    static let outside = KXPopupBubbleAutoCloseType(rawValue: 1 << 1)
    static let global: KXPopupBubbleAutoCloseType = [.local, .outside]
}

/// Shows `contentView` (or `viewController.view`) in a bubble window
/// attached to a parent window, pointing at a point, with fade in/out.
@MainActor
class KXPopupBubble: NSObject, NSAnimationDelegate {
    private let bubbleView = KXPopupBubbleView(frame: .zero)
    let bubbleWindow: NSWindow
    private var kxWindow: KXPopupBubbleWindow { bubbleWindow as! KXPopupBubbleWindow }

    private var positioningPoint = NSPoint.zero
    private var positioningWindow: NSWindow?
    private var localMonitor: Any?
    private var outsideMonitor: Any?
    private var showAnimation: NSViewAnimation?
    private var dismissAnimation: NSViewAnimation?
    private var animationCompletion: ((KXPopupBubble) -> Void)?

    /// Fade in / out (default true).
    var animation = true
    /// Offset of the arrow tip from the positioning point.
    var arrowOffset: Double = 0
    var autoCloseMask: KXPopupBubbleAutoCloseType = .none
    var edgeInsets = NSEdgeInsets()

    override init() {
        bubbleWindow = KXPopupBubbleWindow(contentRect: .zero)
        super.init()
        bubbleWindow.contentView = bubbleView
    }

    // MARK: forwarded to the bubble view

    var direction: KXArrowDirection { get { bubbleView.direction } set { bubbleView.direction = newValue } }
    var drawArrow: Bool { get { bubbleView.drawArrow } set { bubbleView.drawArrow = newValue } }
    var arrowHeight: Double { get { bubbleView.arrowHeight } set { bubbleView.arrowHeight = newValue } }
    var arrowWidth: Double { get { bubbleView.arrowWidth } set { bubbleView.arrowWidth = newValue } }
    var arrowDistance: Double { get { bubbleView.arrowDistance } set { bubbleView.arrowDistance = newValue } }
    var cornerRadius: Double { get { bubbleView.cornerRadius } set { bubbleView.cornerRadius = newValue } }
    var borderWidth: Double { get { bubbleView.borderWidth } set { bubbleView.borderWidth = newValue } }
    var borderColor: NSColor? { get { bubbleView.borderColor } set { bubbleView.borderColor = newValue } }
    var backgroudColor: NSColor? { get { bubbleView.backgroudColor } set { bubbleView.backgroudColor = newValue } }
    var distance: Double { get { bubbleView.distance } set { bubbleView.distance = newValue } }
    var draggable: Bool { get { bubbleView.draggable } set { bubbleView.draggable = newValue } }
    var titleMode: KXPopupBubbleTitleMode { get { bubbleView.titleMode } set { bubbleView.titleMode = newValue } }

    func resetDragStartToCurrentPosition() { bubbleView.resetDragStartToCurrentPosition() }

    var keyWindow: Bool {
        get { bubbleWindow.canBecomeKey }
        set { kxWindow.keyWindowMode = newValue }
    }

    func isVisible() -> Bool { bubbleWindow.isVisible }

    var contentView: NSView? {
        didSet {
            for sub in bubbleView.subviews { sub.removeFromSuperview() }
            guard let contentView else { return }
            contentView.removeFromSuperview()
            bubbleView.addSubview(contentView)
        }
    }

    var viewController: NSViewController? {
        didSet { contentView = viewController?.view }
    }

    var arrowPoint: NSPoint {
        let p = bubbleView.convert(bubbleView.arrowPoint(), to: nil)
        return bubbleWindow.convertToScreen(NSRect(origin: p, size: .zero)).origin
    }

    var attachedToParentWindow: Bool { bubbleWindow.parent != nil }

    func showToPoint(_ point: NSPoint, ofView view: NSView) {
        guard let window = view.window else { return }
        showToPoint(view.convert(point, to: nil), ofWindow: window)
    }

    func showToPoint(_ point: NSPoint, ofWindow window: NSWindow?) {
        dismissAnimation?.stop()
        dismissAnimation = nil

        positioningWindow = window
        if let window {
            positioningPoint = window.convertToScreen(NSRect(origin: point, size: .zero)).origin
        } else {
            positioningPoint = point
        }
        show()

        let needAnimation = animation && !bubbleWindow.isVisible
        if needAnimation { bubbleWindow.alphaValue = 0 }

        attachToParentWindow()
        titleMode = .arrow
        bubbleWindow.makeKeyAndOrderFront(nil)

        if needAnimation {
            if showAnimation == nil {
                let anim = NSViewAnimation(viewAnimations: [[.target: bubbleWindow, .effect: NSViewAnimation.EffectName.fadeIn]])
                anim.animationBlockingMode = .nonblocking
                anim.delegate = self
                anim.duration = 0.2
                showAnimation = anim
                anim.start()
            }
        } else {
            bubbleWindow.alphaValue = 1
        }

        if autoCloseMask.contains(.local), localMonitor == nil {
            localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                guard let self else { return event }
                if event.window !== self.bubbleWindow || !self.bubbleView.mouseInPath() { self.dismiss() }
                return event
            }
        }
        if autoCloseMask.contains(.outside), outsideMonitor == nil {
            outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                self?.dismiss()
            }
        }
    }

    func detatchFromParentWindow() {
        guard attachedToParentWindow else { return }
        titleMode = .titleBar
        positioningWindow?.removeChildWindow(bubbleWindow)
    }

    func attachToParentWindow() {
        guard !attachedToParentWindow else { return }
        titleMode = .arrow
        positioningWindow?.addChildWindow(bubbleWindow, ordered: .above)
    }

    // The animations run `.nonblocking`, so NSAnimation calls back on the main run loop.
    nonisolated func animationDidEnd(_ animation: NSAnimation) {
        let ended = ObjectIdentifier(animation)
        MainActor.assumeIsolated {
            if let dismissAnimation, ObjectIdentifier(dismissAnimation) == ended {
                finishDismiss()
                animationCompletion?(self)
            }
        }
    }

    private func finishDismiss() {
        bubbleWindow.orderOut(nil)
        positioningWindow?.removeChildWindow(bubbleWindow)
        positioningWindow = nil
        NotificationCenter.default.post(name: Notification.Name("KXMonitorDismiss"), object: nil)
    }

    func dismiss() {
        dismissWithCompletion(nil)
    }

    func dismissWithCompletion(_ completion: ((KXPopupBubble) -> Void)?) {
        animationCompletion = completion
        showAnimation?.stop()
        showAnimation = nil

        if animation {
            if dismissAnimation == nil {
                let anim = NSViewAnimation(viewAnimations: [[.target: bubbleWindow, .effect: NSViewAnimation.EffectName.fadeOut]])
                anim.animationBlockingMode = .nonblocking
                anim.delegate = self
                anim.duration = 0.2
                dismissAnimation = anim
                anim.start()
            }
        } else {
            finishDismiss()
        }

        if let localMonitor { NSEvent.removeMonitor(localMonitor); self.localMonitor = nil }
        if let outsideMonitor { NSEvent.removeMonitor(outsideMonitor); self.outsideMonitor = nil }
    }

    /// Moves a visible bubble so its arrow points at `point` (screen coordinates),
    /// without fading, re-attaching or taking key status again.
    func moveToPoint(_ point: NSPoint) {
        guard bubbleWindow.isVisible, let contentView else { return }
        positioningWindow = nil
        positioningPoint = point
        var contentFrame = NSRect.zero
        let frame = windowFrame(contentFrame: &contentFrame)
        bubbleView.refreshShadow()
        bubbleWindow.setFrame(frame, display: true)
        contentView.frame = contentFrame
        bubbleView.needsDisplay = true
    }

    private func windowFrame(contentFrame: inout NSRect) -> NSRect {
        let showPoint = positioningPoint
        let dir = bubbleView.direction
        let bw = CGFloat(borderWidth)
        let ah = CGFloat(arrowHeight)
        let offset = CGFloat(arrowOffset)
        let contentSize = contentView?.bounds.size ?? .zero
        contentFrame = NSRect(x: bw + edgeInsets.left, y: bw + edgeInsets.bottom, width: contentSize.width, height: contentSize.height)
        var frame = contentFrame.insetBy(dx: -bw, dy: -bw)
        frame.size.width += edgeInsets.right
        frame.size.height += edgeInsets.top

        let topOrBottom = dir.contains(.sideTop) || dir.contains(.sideBottom)
        if drawArrow || titleMode == .titleBar {
            if topOrBottom { frame.size.height += ah } else { frame.size.width += ah }
        }
        bubbleView.frame = NSRect(x: 0, y: 0, width: frame.width, height: frame.height)

        let halfHeight = frame.height / 2
        let halfWidth = frame.width / 2
        if dir.contains(.sideTop) {
            frame.origin.y = showPoint.y - frame.height - offset
            frame.origin.x = showPoint.x - halfWidth
        } else if dir.contains(.sideBottom) {
            frame.origin.y = showPoint.y + offset
            frame.origin.x = showPoint.x - halfWidth
        } else if dir.contains(.sideLeft) {
            frame.origin.x = showPoint.x + offset
            frame.origin.y = showPoint.y - halfHeight
        } else if dir.contains(.sideRight) {
            frame.origin.x = showPoint.x - frame.width - offset
            frame.origin.y = showPoint.y - halfHeight
        }

        let arrowOffsetInView = CGFloat(bubbleView.drawDistance + bubbleView.borderWidth / 2)
        if topOrBottom {
            if dir.contains(.left) {
                frame.origin.x += halfWidth - arrowOffsetInView
            } else if dir.contains(.right) {
                frame.origin.x -= halfWidth - arrowOffsetInView
            }
        } else {
            if dir.contains(.top) {
                frame.origin.y -= halfHeight - arrowOffsetInView
            } else if dir.contains(.bottom) {
                frame.origin.y += halfHeight - arrowOffsetInView
            }
        }

        if drawArrow || titleMode == .titleBar {
            if dir.contains(.sideBottom) { contentFrame.origin.y += ah }
            if dir.contains(.sideLeft) { contentFrame.origin.x += ah }
        }
        return frame
    }

    private func show() {
        guard let contentView else { return }
        var contentFrame = NSRect.zero
        let frame = windowFrame(contentFrame: &contentFrame)
        bubbleView.refreshShadow()
        if bubbleWindow.isVisible {
            bubbleWindow.setFrame(frame, display: true)
            let change = NSViewAnimation(viewAnimations: [[.target: contentView, .endFrame: NSValue(rect: contentFrame)]])
            change.animationBlockingMode = .nonblocking
            change.duration = 0.2
            change.start()
        } else {
            bubbleWindow.setFrame(frame, display: true)
            contentView.frame = contentFrame
        }
    }
}

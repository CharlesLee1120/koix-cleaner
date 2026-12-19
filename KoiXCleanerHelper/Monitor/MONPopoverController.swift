// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// The KXPopupBubble under the status item hosting the tabs.
@MainActor
final class MONPopoverController: NSObject {
    private(set) var bubble: KXPopupBubble!
    private(set) var tabViewController: MONTabController!
    private(set) var cleanViewController: MONCleanViewController!
    private(set) var systemFeatureViewController: MONSystemFeatureViewController!
    weak var statusItem: NSStatusItem?
    weak var statusView: NSView?
    var dismissCompletion: (() -> Void)?

    private var statusMonitorGlobal: Any?
    private var statusMonitorLocal: Any?
    private var currentShowPoint = NSPoint.zero
    private var observingBubbleWindow = false

    var bubbleWindow: NSWindow? { bubble?.bubbleWindow }

    override init() {
        super.init()
        setupBubble()
    }

    // deinit is nonisolated; dropping every observation of self is what stopObservingBubbleWindow() did.
    deinit { NotificationCenter.default.removeObserver(self) }

    @discardableResult
    private func setupBubble() -> KXPopupBubble {
        if let bubble { return bubble }
        let bubble = KXPopupBubble()
        bubble.distance = 30
        bubble.keyWindow = true
        bubble.draggable = false
        bubble.cornerRadius = KXCommonHelper.isMacOS11() ? 10 : 5
        bubble.arrowHeight = 6
        bubble.arrowWidth = 10
        bubble.borderColor = .clear
        bubble.backgroudColor = .kxSurface

        systemFeatureViewController = MONSystemFeatureViewController()
        cleanViewController = MONCleanViewController()
        tabViewController = MONTabController(controllers: [cleanViewController, systemFeatureViewController],
                                             titles: [MONL("清理释放"), MONL("系统功能")])
        cleanViewController.tabController = tabViewController
        bubble.contentView = tabViewController.view
        self.bubble = bubble
        return bubble
    }

    /// Arrow under the status item, kept on screen.
    @discardableResult
    func configBubbleWithCurrentState() -> NSPoint {
        let bubble = setupBubble()
        let screenFrame = NSScreen.monWorkScreen?.frame ?? .zero
        let bubbleSize = bubble.contentView?.frame.size ?? .zero
        var direction = KXArrowDirection.sideTop
        var arrowDistance: Double
        var showPoint = NSPoint.zero
        if let statusView, let window = statusView.window {
            let rect = window.convertToScreen(statusView.convert(statusView.bounds, to: nil))
            showPoint = NSPoint(x: rect.midX, y: rect.minY)
        }
        if screenFrame.size.width - showPoint.x < bubbleSize.width / 2 {
            direction = .topRight
            arrowDistance = Double(screenFrame.maxX - showPoint.x - 30)
        } else {
            arrowDistance = Double(bubbleSize.width / 2)
        }
        systemFeatureViewController.windowVisible = true
        bubble.direction = direction
        bubble.arrowDistance = arrowDistance
        return showPoint
    }

    private func showBubble() {
        let bubble = setupBubble()
        bubble.distance = 30
        if bubble.isVisible() && !bubble.attachedToParentWindow { return }
        let point = configBubbleWithCurrentState()
        currentShowPoint = point
        bubble.showToPoint(point, ofWindow: nil)
    }

    func showPopover() {
        if bubble.isVisible() && !bubble.attachedToParentWindow { return }
        showBubble()
        systemFeatureViewController.startMonitor()
        cleanViewController.startMonitor()

        let handler: (NSEvent) -> Void = { [weak self] event in
            guard let self, let window = self.tabViewController.view.window else { return }
            let bounds = NSRect(origin: .zero, size: window.frame.size)
            if event.window === window && bounds.insetBy(dx: -2, dy: -2).contains(event.locationInWindow) { return }
            if self.bubble.titleMode == .arrow { self.dismissBubble(completion: self.dismissCompletion) }
        }
        if statusMonitorGlobal == nil {
            statusMonitorGlobal = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: handler)
            statusMonitorLocal = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { event in
                handler(event)
                return event
            }
        }
        startObservingBubbleWindow()
    }

    func dismissPopover() {
        dismissBubble(completion: dismissCompletion)
    }

    private func dismissBubble(completion: (() -> Void)?) {
        guard let bubble else {
            completion?()
            return
        }
        STATMonitor.shared.isTrayPageOpen = false
        systemFeatureViewController.windowVisible = false
        systemFeatureViewController.stopMonitor()
        cleanViewController.stopMonitor()
        if let statusMonitorGlobal { NSEvent.removeMonitor(statusMonitorGlobal) }
        if let statusMonitorLocal { NSEvent.removeMonitor(statusMonitorLocal) }
        statusMonitorGlobal = nil
        statusMonitorLocal = nil
        stopObservingBubbleWindow()
        bubble.dismissWithCompletion { _ in completion?() }
    }

    // MARK: observing

    private func startObservingBubbleWindow() {
        guard !observingBubbleWindow else { return }
        observingBubbleWindow = true
        NotificationCenter.default.addObserver(self, selector: #selector(onPopoverPopup(_:)),
                                               name: HelperConst.popoverDismiss, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(statusBarWindowDidMove(_:)),
                                               name: NSWindow.didMoveNotification, object: statusView?.window)
    }

    private func stopObservingBubbleWindow() {
        guard observingBubbleWindow else { return }
        observingBubbleWindow = false
        NotificationCenter.default.removeObserver(self, name: HelperConst.popoverDismiss, object: nil)
        NotificationCenter.default.removeObserver(self, name: NSWindow.didMoveNotification, object: nil)
    }

    @objc private func onPopoverPopup(_ note: Notification) {
        dismissPopover()
    }

    /// The status item moved. Sideways moves happen whenever a menu bar item to its right changes
    /// width (live percentages, network speed...): slide the bubble along so the arrow keeps
    /// pointing at the icon. Vertical moves (menu bar auto-hide / full screen) leave it in place.
    /// Close it only when the status item went to another screen.
    @objc private func statusBarWindowDidMove(_ note: Notification) {
        guard let window = note.object as? NSWindow, let bubble else { return }
        if let screen = window.screen, let bubbleScreen = bubble.bubbleWindow.screen, screen != bubbleScreen {
            dismissBubble(completion: dismissCompletion)
            return
        }
        let centerX = window.frame.midX
        guard abs(centerX - currentShowPoint.x) > 0.5 else { return }
        // Recompute the arrow side / distance for the new x (the icon may now be near the screen edge).
        let point = configBubbleWithCurrentState()
        currentShowPoint = NSPoint(x: point.x, y: currentShowPoint.y)
        bubble.moveToPoint(currentShowPoint)
    }
}

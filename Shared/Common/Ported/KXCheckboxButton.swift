// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Shared engine of the two image-based tri-state checkboxes (`KXCheckboxButton`,
/// `KXSquareCheckboxButton`). The image for on/off/mixed × normal/disabled/pressed/hover is set as
/// both `image` and `alternateImage` whenever state, enabled or hover changes.
class KXImageCheckbox: NSButton {
    struct Images {
        var onNormal, onDisable, onHover, onPressed: NSImage?
        var offNormal, offDisable, offHover, offPressed: NSImage?
        var mixedNormal, mixedDisable, mixedHover, mixedPressed: NSImage?
    }

    /// Overridden by subclasses.
    class var images: Images { Images() }

    fileprivate var mouseEnter = false
    fileprivate var mouseDown = false
    // Also read by the nonisolated deinit, after the last reference is gone.
    private nonisolated(unsafe) var eventMonitor: Any?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setUp()
    }

    convenience init() {
        self.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setUp()
    }

    deinit {
        if let eventMonitor { NSEvent.removeMonitor(eventMonitor) }
    }

    func setUp() {
        // Callers configure title / button type themselves (usually `title = ""`, `.switch`).
        setButtonType(.switch)
        refreshImage()
    }

    func isMouseDown() -> Bool { mouseDown }

    func isMouseEnter() -> Bool { mouseEnter && NSEvent.mouseInView(self) }

    /// Original overridden `-setNeedsDisplay`.
    func refreshImage() {
        needsDisplay = true
        let imgs = type(of: self).images
        let drawImage: NSImage?
        switch state {
        case .on:
            if !isEnabled { drawImage = imgs.onDisable }
            else if isMouseDown() { drawImage = imgs.onPressed }
            else if isMouseEnter() { drawImage = imgs.onHover }
            else { drawImage = imgs.onNormal }
        case .off:
            if !isEnabled { drawImage = imgs.offDisable }
            else if isMouseDown() { drawImage = imgs.offPressed }
            else if isMouseEnter() { drawImage = imgs.offHover }
            else { drawImage = imgs.offNormal }
        default:
            if !isEnabled { drawImage = imgs.mixedDisable }
            else if isMouseDown() { drawImage = imgs.mixedPressed }
            else if isMouseEnter() { drawImage = imgs.mixedHover }
            else { drawImage = imgs.mixedNormal }
        }
        alternateImage = drawImage
        image = drawImage
    }

    override var isEnabled: Bool {
        didSet { refreshImage() }
    }

    override var state: NSControl.StateValue {
        didSet { refreshImage() }
    }

    override func viewDidMoveToSuperview() {
        if superview == nil && mouseEnter { handleMouseExited(nil) }
    }

    override func updateTrackingAreas() {
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways], owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) {
        guard isEnabled else { return }
        mouseEnter = true
        refreshImage()
        // 鼠标滚动时收不到 mouseExited，所以注册本地事件监控
        if eventMonitor == nil {
            eventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .mouseMoved]) { [weak self] event in
                if let self, !NSEvent.mouseInView(self) { self.handleMouseExited(nil) }
                return event
            }
        }
    }

    /// Original `-mouseExited:` (also called with nil internally).
    func handleMouseExited(_ event: NSEvent?) {
        guard isEnabled else { return }
        mouseEnter = false
        refreshImage()
        if let eventMonitor {
            NSEvent.removeMonitor(eventMonitor)
            self.eventMonitor = nil
        }
    }

    override func mouseExited(with event: NSEvent) {
        handleMouseExited(event)
    }

    /// New state after a click.
    func nextState() -> NSControl.StateValue {
        state == .off ? .on : .off
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        mouseDown = true
        refreshImage()
        while let next = window?.nextEvent(matching: [.leftMouseUp, .leftMouseDragged]), next.type != .leftMouseUp {}
        if NSEvent.mouseInView(self) {
            state = nextState()
            sendAction(action, to: target)
        }
        mouseDown = false
        refreshImage()
    }
}

/// Port of KXUICommon `KXCheckboxButton` (the green round checkbox used in result lists).
class KXCheckboxButton: KXImageCheckbox {
    private static let shared: Images = {
        let on = NSImage(named: "check_btn_on_normal")
        let off = NSImage(named: "check_btn_off_normal")
        let mix = NSImage(named: "check_btn_mix_normal")
        let disable = NSImage(named: "check_btn_off_disable")
        return Images(onNormal: on, onDisable: disable, onHover: on, onPressed: on,
                      offNormal: off, offDisable: disable, offHover: off, offPressed: off,
                      mixedNormal: mix, mixedDisable: disable, mixedHover: mix, mixedPressed: mix)
    }()

    override class var images: Images { shared }

    /// Click toggles off => mixed and mixed/on => off (smart-select module).
    var changeToMixStateNotOnStateWhenClick = false

    /// Hover state for bubbles; `hoverBubbleHandler` fires when it changes.
    private(set) var isHoveredBubble = false {
        didSet {
            guard oldValue != isHoveredBubble else { return }
            hoverBubbleHandler?(isHoveredBubble)
            if isHoveredBubble {
                NotificationCenter.default.addObserver(self, selector: #selector(scrollViewDidLiveScroll(_:)),
                                                       name: NSScrollView.didLiveScrollNotification, object: nil)
            } else {
                NotificationCenter.default.removeObserver(self, name: NSScrollView.didLiveScrollNotification, object: nil)
            }
        }
    }

    var hoverBubbleHandler: ((Bool) -> Void)?

    override func setUp() {
        super.setUp()
        imageScaling = .scaleProportionallyDown
    }

    @objc private func scrollViewDidLiveScroll(_ notification: Notification) {
        if !NSEvent.mouseInView(self) { handleMouseExited(nil) }
    }

    override func mouseEntered(with event: NSEvent) {
        isHoveredBubble = true
        super.mouseEntered(with: event)
    }

    override func handleMouseExited(_ event: NSEvent?) {
        isHoveredBubble = false
        super.handleMouseExited(event)
    }

    override func nextState() -> NSControl.StateValue {
        if changeToMixStateNotOnStateWhenClick {
            return state == .off ? .mixed : .off
        }
        return state == .off ? .on : .off
    }
}

/// Port of KXUICommon `KXSquareCheckboxButton` (square checkbox with distinct hover/press images).
class KXSquareCheckboxButton: KXImageCheckbox {
    private static let shared = Images(
        onNormal: NSImage(named: "selected_normal"), onDisable: NSImage(named: "selected_disable"),
        onHover: NSImage(named: "selected_hover"), onPressed: NSImage(named: "selected_press"),
        offNormal: NSImage(named: "unselected_normal"), offDisable: NSImage(named: "unselected_disable"),
        offHover: NSImage(named: "unselected_hover"), offPressed: NSImage(named: "unselected_press"),
        mixedNormal: NSImage(named: "mix_select_normal"), mixedDisable: NSImage(named: "mix_select_disable"),
        mixedHover: NSImage(named: "mix_select_hover"), mixedPressed: NSImage(named: "mix_select_press"))

    override class var images: Images { shared }
}

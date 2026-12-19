// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of KXUICommon `KXStateType` flags (check state | interaction state).
struct KXStateType: OptionSet, Hashable {
    let rawValue: Int
    static let on = KXStateType(rawValue: 1 << 0)
    static let off = KXStateType(rawValue: 1 << 1)
    static let mixed = KXStateType(rawValue: 1 << 2)

    static let normal = KXStateType(rawValue: 1 << 3)
    static let hover = KXStateType(rawValue: 1 << 4)
    static let pressed = KXStateType(rawValue: 1 << 5)
    static let disable = KXStateType(rawValue: 1 << 6)

    static let checkMask: KXStateType = [.on, .off, .mixed]
    static let interactionMask: KXStateType = [.normal, .hover, .pressed, .disable]
}

/// Port of `KXBaseButton`: tracks hover / pressed and redraws (`refreshDisplay()`) on change.
/// Subclasses override `setUp()` and `refreshDisplay()` (the original overrode -setNeedsDisplay).
class KXBaseButton: NSButton {
    var mouseEnter = false
    var mouseDown = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setUp()
        refreshDisplay()
    }

    convenience init() {
        self.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setUp()
        refreshDisplay()
    }

    func setUp() {}

    /// Original `-setNeedsDisplay`; subclasses update images / titles here (call super).
    func refreshDisplay() {
        needsDisplay = true
    }

    func buttonState() -> KXStateType {
        var st: KXStateType = []
        switch state {
        case .off: st.insert(.off)
        case .mixed: st.insert(.mixed)
        default: st.insert(.on)
        }
        if !isEnabled { st.insert(.disable) }
        else if mouseDown { st.insert(.pressed) }
        else if mouseEnter { st.insert(.hover) }
        else { st.insert(.normal) }
        return st
    }

    override var isEnabled: Bool {
        didSet { refreshDisplay() }
    }

    override var state: NSControl.StateValue {
        didSet { refreshDisplay() }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner as AnyObject? === self {
            removeTrackingArea(area)
        }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .assumeInside], owner: self, userInfo: nil)
        if NSEvent.mouseInView(self) { enter() } else { exit() }
        addTrackingArea(area)
    }

    override func viewDidHide() {
        super.viewDidHide()
        exit()
    }

    override func viewDidUnhide() {
        super.viewDidUnhide()
        if NSEvent.mouseInView(self) { enter() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            if NSEvent.mouseInView(self) { enter() }
        } else {
            exit()
        }
    }

    private func enter() {
        guard isEnabled, !mouseEnter else { return }
        mouseEnter = true
        refreshDisplay()
    }

    private func exit() {
        guard mouseEnter else { return }
        mouseEnter = false
        refreshDisplay()
    }

    override func mouseEntered(with event: NSEvent) { enter() }
    override func mouseExited(with event: NSEvent) { exit() }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        mouseDown = true
        refreshDisplay()
        super.mouseDown(with: event)
        // NSButton's tracking loop consumed the mouse up.
        mouseDown = false
        if !NSEvent.mouseInView(self) { mouseEnter = false }
        refreshDisplay()
    }

    override func mouseUp(with event: NSEvent) {
        guard isEnabled else { return }
        mouseDown = false
        refreshDisplay()
        super.mouseUp(with: event)
        if !NSEvent.mouseInView(self) {
            mouseEnter = false
        } else {
            sendAction(action, to: target)
        }
        refreshDisplay()
    }
}

/// Port of `KXStateButton`: images / attributed titles per `KXStateType` combination.
class KXStateButton: KXBaseButton {
    private var imageInfo: [Int: NSImage] = [:]
    private var titleInfo: [Int: NSAttributedString] = [:]

    func setImage(_ image: NSImage?, forState st: KXStateType) {
        imageInfo[st.rawValue] = image
        refreshDisplay()
    }

    func imageForState(_ st: KXStateType) -> NSImage? { imageInfo[st.rawValue] }

    func setAttributedTitle(_ attributedTitle: NSAttributedString?, forState st: KXStateType) {
        titleInfo[st.rawValue] = attributedTitle
        refreshDisplay()
    }

    func attributedTitleForState(_ st: KXStateType) -> NSAttributedString? { titleInfo[st.rawValue] }

    private func lookup<T>(_ info: [Int: T], _ cur: KXStateType) -> T? {
        info[cur.rawValue]
            ?? info[cur.intersection(.checkMask).rawValue]
            ?? info[cur.intersection(.interactionMask).rawValue]
            ?? info[KXStateType.on.rawValue]
            ?? info[KXStateType.normal.rawValue]
    }

    override func refreshDisplay() {
        super.refreshDisplay()
        let cur = buttonState()
        if let showImage = lookup(imageInfo, cur) {
            alternateImage = showImage
            image = showImage
        }
        if let showTitle = lookup(titleInfo, cur) {
            attributedAlternateTitle = showTitle
            attributedTitle = showTitle
        }
    }
}

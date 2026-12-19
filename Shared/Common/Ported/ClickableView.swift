// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of KXUICommon `ClickableView`: calls blocks on mouse down / up, accepts first mouse.
class ClickableView: NSView {
    var mouseUpBlock: (() -> Void)?
    var mouseDownBlock: (() -> Void)?

    override func updateTrackingAreas() {
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways], owner: self, userInfo: nil))
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func becomeFirstResponder() -> Bool { true }

    override func mouseUp(with event: NSEvent) { mouseUpBlock?() }
    override func mouseDown(with event: NSEvent) { mouseDownBlock?() }
}

/// Port of `ClickableImageView`.
class ClickableImageView: NSImageView {
    override func becomeFirstResponder() -> Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Port of `ClickableTextField`.
class ClickableTextField: NSTextField {
    override func becomeFirstResponder() -> Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Port of `AcceptsFirstMouseView`.
class AcceptsFirstMouseView: NSView {
    override func becomeFirstResponder() -> Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Port of `AcceptSubViewClickOutlineView`: lets subviews of the given classes take clicks
/// inside rows (e.g. checkboxes / buttons in cells).
class AcceptSubViewClickOutlineView: NSOutlineView {
    private var acceptSubviewType: [AnyClass] = []

    func addAcceptSubViewType(_ cls: AnyClass) {
        acceptSubviewType.append(cls)
    }

    override func validateProposedFirstResponder(_ responder: NSResponder, for event: NSEvent?) -> Bool {
        for cls in acceptSubviewType where responder.isKind(of: cls) {
            return true
        }
        return super.validateProposedFirstResponder(responder, for: event)
    }
}

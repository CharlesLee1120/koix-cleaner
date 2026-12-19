// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of LemonBigOldFile LMBaseViewController (+ BigFileWndEvent): white / 0x242633
/// background and a hook called when the window closes.
class BFBaseViewController: KXBaseViewController {
    /// Port of `-windowWillClose:`.
    func windowWillClose() {}

    func setTitleColorForTextField(_ textField: NSTextField) {
        textField.textColor = NSColor(named: "title_color") ?? NSColor(hex: 0x515151)
    }

    var bfWindowController: BFWindowController? { view.window?.windowController as? BFWindowController }
}

/// Label configured like the xib text fields (non editable, no border/background).
func BFMakeLabel(_ frame: NSRect, _ text: String, font: NSFont?, color: NSColor,
                 alignment: NSTextAlignment = .left, lineBreak: NSLineBreakMode = .byClipping) -> NSTextField {
    let label = NSTextField(frame: frame)
    label.isBordered = false
    label.isEditable = false
    label.isSelectable = false
    label.drawsBackground = false
    label.stringValue = text
    label.font = font
    label.textColor = color
    label.alignment = alignment
    label.lineBreakMode = lineBreak
    label.cell?.lineBreakMode = lineBreak
    label.autoresizingMask = [.maxXMargin, .minYMargin]
    return label
}

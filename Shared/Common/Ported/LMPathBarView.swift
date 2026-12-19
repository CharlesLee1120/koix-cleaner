// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of QMUICommon `LMPathBarView`: draws a path as "/a/b/c" components (12pt, 0x94979B),
/// highlights the hovered component (title_color), scrolls long paths with the mouse and
/// reveals the path up to the hovered component in Finder on double click.
class LMPathBarView: NSView {
    private var m_path: String?
    private var m_pathArray: [NSMutableAttributedString] = []
    private var m_attrs: [NSAttributedString.Key: Any] = [:]
    private var m_attrs_highlight: [NSAttributedString.Key: Any] = [:]
    private var m_curMousePoint = NSPoint.zero
    private var m_xOffset: CGFloat = 0
    private var m_strWidth: CGFloat = 0
    private var m_curIndex = 0
    private var trackingArea: NSTrackingArea?

    var rightAlignment = true

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        commonInit()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    private func commonInit() {
        rightAlignment = true
        m_attrs = [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor(hex: 0x94979B)]
        m_attrs_highlight = m_attrs
        m_attrs_highlight[.foregroundColor] = LMAppThemeHelper.getTitleColor()
    }

    func setNormalAttrs(_ attrs: [NSAttributedString.Key: Any], highlistAttrs highlightAttrs: [NSAttributedString.Key: Any]) {
        m_attrs = attrs
        m_attrs_highlight = highlightAttrs
    }

    private func refreshXoffsetValue() {
        m_xOffset = min(m_curMousePoint.x - (m_curMousePoint.x / (bounds.width - 1)) * m_strWidth, 0)
        m_xOffset = CGFloat(Int(m_xOffset))
        if rightAlignment { m_xOffset += max(0, bounds.width - m_strWidth) }
    }

    override var isHidden: Bool {
        didSet { if !isHidden { refreshXoffsetValue() } }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let first = m_pathArray.first else { return }
        if layer != nil { NSGraphicsContext.current?.cgContext.setShouldSmoothFonts(true) }
        NSBezierPath(rect: bounds).addClip()
        if bounds.width > m_strWidth && rightAlignment {
            m_xOffset = max(0, bounds.width - m_strWidth)
        }
        var point = NSPoint(x: m_xOffset, y: (bounds.height - first.size().height) / 2)
        for attrStr in m_pathArray {
            attrStr.draw(at: point)
            point.x += attrStr.size().width
        }
    }

    var path: String? {
        get { m_path }
        set {
            if m_path == newValue { return }
            m_path = newValue
            m_strWidth = 0
            m_xOffset = 0
            m_curIndex = 0
            m_pathArray.removeAll()
            for str in (newValue ?? "").components(separatedBy: "/") where !str.isEmpty && str != "/" {
                let attrStr = NSMutableAttributedString(string: "/" + str, attributes: m_attrs)
                m_pathArray.append(attrStr)
                m_strWidth += attrStr.size().width
            }
            needsDisplay = true
        }
    }

    private func refreshStrDisplay() {
        m_curIndex = 0
        refreshXoffsetValue()
        var point = NSPoint(x: m_xOffset, y: 0)
        for (i, attrStr) in m_pathArray.enumerated() {
            let rect = NSRect(origin: point, size: attrStr.size())
            let range = NSRange(location: 1, length: attrStr.length - 1)
            if NSPointInRect(m_curMousePoint, rect) {
                m_curIndex = i
                attrStr.setAttributes(m_attrs_highlight, range: range)
            } else {
                attrStr.setAttributes(m_attrs, range: range)
            }
            point.x += attrStr.size().width
        }
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if trackingArea == nil {
            trackingArea = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .mouseMoved, .activeAlways, .mouseEnteredAndExited], owner: self, userInfo: nil)
        }
        if let trackingArea, !trackingAreas.contains(trackingArea) {
            addTrackingArea(trackingArea)
        }
    }

    override func mouseMoved(with event: NSEvent) {
        m_curMousePoint = convert(event.locationInWindow, from: nil)
        refreshStrDisplay()
    }

    override func mouseEntered(with event: NSEvent) {
        m_curMousePoint = convert(event.locationInWindow, from: nil)
        refreshStrDisplay()
    }

    override func mouseExited(with event: NSEvent) {
        for attrStr in m_pathArray {
            attrStr.setAttributes(m_attrs, range: NSRange(location: 1, length: attrStr.length - 1))
        }
        m_xOffset = 0
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        guard event.clickCount == 2 else { return }
        if m_curIndex == 0 { m_curIndex = m_pathArray.count - 1 }
        guard !m_pathArray.isEmpty, m_curIndex < m_pathArray.count, m_curIndex >= 0 else { return }
        let selPath = m_pathArray[0...m_curIndex].map(\.string).joined()
        NSWorkspace.shared.selectFile(selPath, inFileViewerRootedAtPath: (selPath as NSString).deletingLastPathComponent)
    }
}
